from __future__ import annotations

import secrets

from .. import clock, keys
from ..db import Table, TxCanceled, build_update

UNSET = object()  # "no vino en la petición" (distinto de None = quitar la ruta)


def to_unit(it: dict | None) -> dict | None:
    if it is None:
        return None
    return {"id": it["id"], "ownerId": it["ownerId"], "code": it["code"], "label": it["label"], "route": it["route"],
            "routeId": it.get("routeId"), "fareCents": it["fareCents"], "active": it["active"],
            # `suspended`: la unidad tiene una suspensión automática vigente (ver TrustRepo)
            "suspended": (it.get("suspendedUntil") or "") > clock.now_iso()}


class UnitsRepo:
    def __init__(self, db: Table):
        self.db = db

    def find_by_id(self, uid: int):
        return to_unit(self.db.get(*keys.unit(uid)))

    def find_by_code(self, code: str):
        lock = self.db.get(*keys.unit_code(code))
        return self.find_by_id(lock["unitId"]) if lock else None

    def find_owned(self, owner_id: int, uid: int):
        u = self.find_by_id(uid)
        return u if u and u["ownerId"] == owner_id else None

    def list(self, owner_id: int, only_active: bool = False) -> list[dict]:
        rows = [to_unit(r) for r in self.db.query(f"OWN#{owner_id}", index="gsi1", sk=("begins", "UNIT#"))]
        if only_active:
            rows = [u for u in rows if u["active"]]
        return sorted(rows, key=lambda u: (not u["active"], u["label"].lower()))

    def create(self, owner_id: int, label: str, route: str, route_id: int | None, fare_cents: int):
        """El código (6 dígitos, fácil de teclear) se elige al azar y su candado decide: si choca, se reintenta."""
        uid = self.db.next_id("units")
        for _ in range(10):
            code = str(100_000 + secrets.randbelow(900_000))
            item = {"pk": keys.unit(uid)[0], "sk": "META", "entity": "UNIT", "id": uid, "ownerId": owner_id, "code": code,
                    "label": label, "route": route, "routeId": route_id, "fareCents": fare_cents, "active": True,
                    "createdAt": clock.now_iso(), **keys.own_gsi1(owner_id, "UNIT", uid)}
            try:
                self.db.transact([self.db.op_put(item, "attribute_not_exists(pk)"),
                                  self.db.op_put({"pk": keys.unit_code(code)[0], "sk": "CODE", "unitId": uid}, "attribute_not_exists(pk)")])
                return to_unit(item)
            except TxCanceled as e:
                if e.failed(1):
                    continue
                raise
        raise RuntimeError("No se pudo generar un código de unidad único.")

    def update(self, uid: int, label=None, route=None, route_id=UNSET, fare_cents=None, active=None):
        fields = {"label": label, "route": route, "fareCents": fare_cents, "active": active}
        fields = {k: v for k, v in fields.items() if v is not None}
        remove = []
        if route_id is not UNSET:
            if route_id is None:
                remove.append("routeId")
            else:
                fields["routeId"] = route_id
        if fields or remove:
            expr, names, values = build_update(set_=fields, remove=remove)
            self.db.update(*keys.unit(uid), expr, names=names, values=values or None, condition="attribute_exists(pk)")
        return self.find_by_id(uid)

    def rename_route(self, owner_id: int, route_id: int, name: str):
        for u in self.list(owner_id):
            if u["routeId"] == route_id:
                self.update(u["id"], route=name)

    def clear_route(self, owner_id: int, route_id: int):
        for u in self.list(owner_id):
            if u["routeId"] == route_id:
                self.update(u["id"], route_id=None)

    def active_count_by_route(self, owner_id: int) -> dict[int, int]:
        out: dict[int, int] = {}
        for u in self.list(owner_id, only_active=True):
            if u["routeId"] is not None:
                out[u["routeId"]] = out.get(u["routeId"], 0) + 1
        return out
