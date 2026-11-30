from __future__ import annotations

import json
import time
from concurrent.futures import ThreadPoolExecutor

from .. import clock, keys
from ..db import Table, TxCanceled, build_update
from ..errors import UniqueViolation
from .units import UnitsRepo


def _kind(i: int, n: int) -> str:
    return "start" if i == 0 else "end" if i == n - 1 else "stop"


def to_route(it: dict | None, units: int = 0) -> dict | None:
    """`points` y `routePath` se guardan como JSON en texto: son listas largas de coordenadas, y así no hay
    conversión de decimales ni límite de profundidad que cuidar."""
    if it is None:
        return None
    points = json.loads(it["pointsJson"])
    path = json.loads(it["pathJson"]) if it.get("pathJson") else None
    return {"id": it["id"], "ownerId": it["ownerId"], "name": it["name"], "active": it["active"], "units": units,
            "stops": [{"name": p.get("name", ""), "lat": p["lat"], "lng": p["lng"], "kind": _kind(i, len(points))} for i, p in enumerate(points)],
            # El camino por calles que calculó la app; en rutas viejas (sin trazo) son los puntos unidos en línea recta.
            "routePath": path if path is not None else [[p["lat"], p["lng"]] for p in points]}


def _clean(points):
    return [{"lat": p["lat"], "lng": p["lng"], **({"name": p["name"]} if p.get("name") else {})} for p in points]


class RoutesRepo:
    def __init__(self, db: Table, units: UnitsRepo, settings, public_cache_s: float = 0):
        self.db, self.units, self.settings = db, units, settings
        self.cache_s, self._cache = public_cache_s, None

    def _public_attrs(self, rid: int) -> dict:
        return {"gsi3pk": "ROUTES", "gsi3sk": keys.i10(rid)}

    def find_by_id(self, rid: int, with_units: bool = False):
        it = self.db.get(*keys.route(rid))
        if not it or not it["active"]:
            return None
        return to_route(it, self.units.active_count_by_route(it["ownerId"]).get(rid, 0) if with_units else 0)

    def find_owned(self, owner_id: int, rid: int, with_units: bool = False):
        r = self.find_by_id(rid, with_units)
        return r if r and r["ownerId"] == owner_id else None

    def list(self, owner_id: int) -> list[dict]:
        counts = self.units.active_count_by_route(owner_id)
        rows = [r for r in self.db.query(f"OWN#{owner_id}", index="gsi1", sk=("begins", "ROUTE#")) if r["active"]]
        return sorted((to_route(r, counts.get(r["id"], 0)) for r in rows), key=lambda r: r["name"].lower())

    def list_public(self) -> list[dict]:
        """Rutas de todos los dueños, para el mapa público. Solo de dueños verificados y no suspendidos."""
        if self.cache_s and self._cache and self._cache[0] > time.monotonic():
            return self._cache[1]
        rows = [r for r in self.db.query("ROUTES", index="gsi3") if r["active"]]
        owners = sorted({r["ownerId"] for r in rows})
        ok = self.settings.public_owner_ids(owners)
        with ThreadPoolExecutor(max_workers=8) as pool:
            counts = dict(zip(sorted(ok), pool.map(self.units.active_count_by_route, sorted(ok))))
        out = sorted((to_route(r, counts[r["ownerId"]].get(r["id"], 0)) for r in rows if r["ownerId"] in ok), key=lambda r: r["name"].lower())
        if self.cache_s:
            self._cache = (time.monotonic() + self.cache_s, out)
        return out

    def invalidate(self):
        self._cache = None

    def count(self, owner_id: int) -> int:
        return len(self.list(owner_id))

    def create(self, owner_id: int, name: str, points: list, route_path: list | None):
        rid = self.db.next_id("routes")
        item = {"pk": keys.route(rid)[0], "sk": "META", "entity": "ROUTE", "id": rid, "ownerId": owner_id, "name": name,
                "pointsJson": json.dumps(_clean(points), separators=(",", ":")),
                "pathJson": json.dumps(route_path, separators=(",", ":")) if route_path else None,
                "active": True, "createdAt": clock.now_iso(), **keys.own_gsi1(owner_id, "ROUTE", rid), **self._public_attrs(rid)}
        lock = {"pk": keys.route_name(owner_id, name.lower())[0], "sk": "LOCK", "routeId": rid}
        try:
            self.db.transact([self.db.op_put(item, "attribute_not_exists(pk)"), self.db.op_put(lock, "attribute_not_exists(pk)")])
        except TxCanceled as e:
            if e.failed(1):
                raise UniqueViolation("uq_routes_owner_name") from None
            raise
        self.invalidate()
        return to_route(item)

    def update(self, rid: int, name=None, points=None, route_path=None):
        """Si cambian los puntos pero no llega un trazo nuevo, el trazo viejo ya no corresponde: se borra (y se usan los
        puntos). Si solo se renombra, el trazo se conserva. `name` único (sin distinguir mayúsculas) entre las rutas activas."""
        cur = self.db.get(*keys.route(rid))
        fields = {}
        if name is not None:
            fields["name"] = name
        if points is not None:
            fields["pointsJson"] = json.dumps(_clean(points), separators=(",", ":"))
        remove = []
        if points is not None or route_path is not None:
            if route_path:
                fields["pathJson"] = json.dumps(route_path, separators=(",", ":"))
            else:
                remove.append("pathJson")
        ops = []
        if name is not None and name.lower() != cur["name"].lower():
            ops.append(self.db.op_put({"pk": keys.route_name(cur["ownerId"], name.lower())[0], "sk": "LOCK", "routeId": rid}, "attribute_not_exists(pk)"))
            ops.append(self.db.op_delete(*keys.route_name(cur["ownerId"], cur["name"].lower())))
        expr, names, values = build_update(set_=fields, remove=remove)
        ops.append(self.db.op_update(*keys.route(rid), expr, names=names, values=values or None, condition="attribute_exists(pk)"))
        try:
            self.db.transact(ops)
        except TxCanceled as e:
            if e.failed(0) and len(ops) > 1:
                raise UniqueViolation("uq_routes_owner_name") from None
            raise
        self.invalidate()
        return self.find_by_id(rid, with_units=True)

    def remove(self, owner_id: int, rid: int):
        """Se "borra" apagándola (sale del mapa y libera su nombre); las unidades que la usaban conservan el nombre como texto."""
        cur = self.db.get(*keys.route(rid))
        self.units.clear_route(owner_id, rid)
        self.db.transact([
            self.db.op_update(*keys.route(rid), "SET active = :f REMOVE gsi3pk, gsi3sk", values={":f": False}),
            self.db.op_delete(*keys.route_name(owner_id, cur["name"].lower())),
        ])
        self.invalidate()
