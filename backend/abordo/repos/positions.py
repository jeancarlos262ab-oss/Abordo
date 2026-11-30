from __future__ import annotations

from .. import clock, keys
from ..db import Table


def to_pos(it: dict | None) -> dict | None:
    if it is None:
        return None
    return {"unitId": it["unitId"], "shiftId": it["shiftId"], "lat": it["lat"], "lng": it["lng"], "heading": it.get("heading"),
            "speed": it.get("speed"), "offRouteM": it.get("offRouteM"), "updatedAt": it["updatedAt"]}


class PositionsRepo:
    """Última posición GPS de cada unidad con turno abierto (un ítem por unidad). El índice gsi3/LIVE las ordena por hora
    de actualización: las "frescas" son un rango de esa partición. El TTL limpia las que quedaron huérfanas."""

    def __init__(self, db: Table, units, shifts, settings):
        self.db, self.units, self.shifts, self.settings = db, units, shifts, settings

    def find_by_unit(self, unit_id: int):
        return to_pos(self.db.get(*keys.position(unit_id)))

    def upsert(self, owner_id, unit_id, shift_id, lat, lng, heading=None, speed=None, off_route_m=None):
        now = clock.now_iso()
        self.db.put({"pk": keys.position(unit_id)[0], "sk": "POS", "entity": "POS", "ownerId": owner_id, "unitId": unit_id, "shiftId": shift_id,
                     "lat": lat, "lng": lng, "heading": heading, "speed": speed, "offRouteM": off_route_m, "updatedAt": now,
                     **keys.own_gsi1(owner_id, "POS", unit_id), "gsi3pk": "LIVE", "gsi3sk": f"{now}#{keys.i10(unit_id)}",
                     "ttl": clock.epoch_ms() // 1000 + 86400})

    def remove(self, unit_id: int):
        self.db.delete(*keys.position(unit_id))

    def list_for_owner(self, owner_id: int) -> dict[int, dict]:
        """Posiciones de las unidades de un dueño (para el panel en vivo), por id de unidad."""
        rows = self.db.query(f"OWN#{owner_id}", index="gsi1", sk=("begins", "POS#"))
        return {r["unitId"]: to_pos(r) for r in rows}

    def list_public_fresh(self, max_age_s: int) -> list[dict]:
        """Unidades en servicio con señal reciente, para el mapa de los pasajeros: solo de dueños verificados y no
        suspendidos, con turno abierto y unidad activa. No incluye nada del chofer."""
        rows = self.db.query("LIVE", index="gsi3", sk=("gte", clock.plus(-max_age_s)))
        if not rows:
            return []
        units = self.db.batch_get([keys.unit(r["unitId"]) for r in rows], consistent=False)
        locks = self.db.batch_get([keys.open_unit(r["unitId"]) for r in rows])
        public = self.settings.public_owner_ids({r["ownerId"] for r in rows})
        out = []
        for r in rows:
            u = units.get(keys.unit(r["unitId"]))
            lock = locks.get(keys.open_unit(r["unitId"]))
            if not u or not u["active"] or not lock or lock["shiftId"] != r["shiftId"] or u["ownerId"] not in public:
                continue
            out.append({**to_pos(r), "unitLabel": u["label"], "routeId": u.get("routeId")})
        return out
