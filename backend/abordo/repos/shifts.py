from __future__ import annotations

from .. import clock, keys
from ..db import Table, TxCanceled
from ..errors import UniqueViolation


def to_shift(it: dict | None) -> dict | None:
    if it is None:
        return None
    return {"id": it["id"], "ownerId": it["ownerId"], "driverId": it["driverId"], "unitId": it["unitId"], "startedAt": it["startedAt"],
            "endedAt": it.get("endedAt"), "paySeq": it.get("paySeq", 0), "paidCount": it.get("paidCount", 0),
            "paidCents": it.get("paidCents", 0), "lastPaidAt": it.get("lastPaidAt"),
            "livePaidCount": it.get("livePaidCount", 0), "livePaidCents": it.get("livePaidCents", 0)}


def totals_of(shift: dict, mode: str) -> dict:
    """Lo cobrado en el turno en ese modo. `paidCount/paidCents` son los de demo (así eran antes de existir el modo real)."""
    return {"count": shift["paidCount"], "amountCents": shift["paidCents"]} if mode == "demo" else \
           {"count": shift["livePaidCount"], "amountCents": shift["livePaidCents"]}


class ShiftsRepo:
    """Un turno abierto por chofer y por unidad: dos "candados" (OPENSHIFT#D#<chofer> y OPENSHIFT#U#<unidad>) que se
    escriben/borran junto con el turno en una transacción (reemplazan a los índices únicos parciales)."""

    def __init__(self, db: Table):
        self.db = db

    def get(self, sid: int):
        return to_shift(self.db.get(*keys.shift(sid)))

    def find_open_by_driver(self, driver_id: int):
        lock = self.db.get(*keys.open_driver(driver_id))
        return self.get(lock["shiftId"]) if lock else None

    def find_open_by_unit(self, unit_id: int):
        lock = self.db.get(*keys.open_unit(unit_id))
        return self.get(lock["shiftId"]) if lock else None

    def start(self, owner_id: int, driver_id: int, unit_id: int):
        sid = self.db.next_id("shifts")
        item = {"pk": keys.shift(sid)[0], "sk": "META", "entity": "SHIFT", "id": sid, "ownerId": owner_id, "driverId": driver_id,
                "unitId": unit_id, "startedAt": clock.now_iso(), "paySeq": 0, "paidCount": 0, "paidCents": 0,
                **keys.own_gsi1(owner_id, "SHIFT", sid)}  # el índice por dueño solo existe mientras el turno está abierto
        try:
            self.db.transact([
                self.db.op_put(item, "attribute_not_exists(pk)"),
                self.db.op_put({"pk": keys.open_driver(driver_id)[0], "sk": "LOCK", "shiftId": sid}, "attribute_not_exists(pk)"),
                self.db.op_put({"pk": keys.open_unit(unit_id)[0], "sk": "LOCK", "shiftId": sid}, "attribute_not_exists(pk)"),
            ])
        except TxCanceled as e:
            if e.failed(1):
                raise UniqueViolation("uq_open_shift_driver") from None
            if e.failed(2):
                raise UniqueViolation("uq_open_shift_unit") from None
            raise
        return to_shift(item)

    def end(self, sid: int):
        """Cierra el turno y libera sus candados (idempotente: si ya estaba cerrado solo lo devuelve)."""
        cur = self.db.get(*keys.shift(sid))
        try:
            self.db.transact([
                self.db.op_update(*keys.shift(sid), "SET endedAt = :now REMOVE gsi1pk, gsi1sk", condition="attribute_not_exists(endedAt)",
                                  values={":now": clock.now_iso()}),
                self.db.op_delete(*keys.open_driver(cur["driverId"])),
                self.db.op_delete(*keys.open_unit(cur["unitId"])),
            ])
        except TxCanceled as e:
            if not e.failed(0):
                raise
        return self.get(sid)

    def list_open_by_owner(self, owner_id: int) -> list[dict]:
        rows = self.db.query(f"OWN#{owner_id}", index="gsi1", sk=("begins", "SHIFT#"))
        return sorted((to_shift(r) for r in rows if not r.get("endedAt")), key=lambda s: s["startedAt"])
