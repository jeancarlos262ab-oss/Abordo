from __future__ import annotations

from .. import clock, keys
from ..db import Table, TxCanceled


class TrustRepo:
    """Reportes de pasajeros que pagaron y suspensiones automáticas de unidades (anti-suplantación de ruta)."""

    def __init__(self, db: Table):
        self.db = db

    def add_report(self, unit_id: int, charge_id: str, reporter: str, reason: str) -> bool:
        """Registra el reporte; devuelve False si ese cobro ya había reportado (idempotente: un reporte por cobro)."""
        now = clock.now_iso()
        try:
            self.db.transact([
                self.db.op_put({"pk": keys.report_lock(charge_id)[0], "sk": "LOCK"}, "attribute_not_exists(pk)"),
                self.db.op_put({"pk": keys.report(unit_id, now, charge_id)[0], "sk": keys.report(unit_id, now, charge_id)[1], "unitId": unit_id,
                                "chargeId": charge_id, "reporter": reporter, "reason": reason, "createdAt": now}),
            ])
            return True
        except TxCanceled as e:
            if e.failed(0):
                return False
            raise

    def evaluate(self, unit_id: int, window_days: int, decide) -> bool:
        """Evalúa la unidad; `decide({reporters, paid})` es la regla de negocio (vive en el servicio) y devuelve las horas
        de suspensión (> 0 = suspender). Solo cuentan reportes posteriores a la última suspensión. Dos reportes
        simultáneos no la suspenden dos veces: el ítem de la unidad lleva `lastFlagAt` y la escritura lo exige igual
        a lo leído (concurrencia optimista)."""
        for _ in range(5):
            unit = self.db.get(*keys.unit(unit_id))
            last = unit.get("lastFlagAt")
            window_start = clock.plus(days=-window_days)
            since = max(last, window_start) if last else window_start
            reports = self.db.query(f"REPORTS#{unit_id}", sk=("gt", since + "~"), consistent=True)  # created_at > since
            paid = self.db.query(f"UNITPAID#{unit_id}", sk=("gt", window_start), count_only=True)
            hours = decide({"reporters": len({r["reporter"] for r in reports}), "paid": paid})
            if not hours > 0:
                return False
            now = clock.now_iso()
            ends = clock.plus(hours=hours)
            cond, vals = ("attribute_not_exists(lastFlagAt)", {}) if last is None else ("lastFlagAt = :prev", {":prev": last})
            try:
                self.db.transact([
                    self.db.op_put({"pk": f"OWNERFLAGS#{unit['ownerId']}", "sk": f"{now}#{unit_id}", "unitId": unit_id, "createdAt": now, "endsAt": ends}),
                    self.db.op_update(*keys.unit(unit_id), "SET suspendedUntil = :e, lastFlagAt = :n", condition=cond, values={":e": ends, ":n": now, **vals}),
                ])
                return True
            except TxCanceled:
                continue  # otro reporte la suspendió primero: se vuelve a evaluar contra lo nuevo
        return False

    def flagged_units_of_owner(self, owner_id: int, days: int) -> int:
        """Unidades DISTINTAS de ese dueño con alguna suspensión automática en los últimos `days` días."""
        rows = self.db.query(f"OWNERFLAGS#{owner_id}", sk=("gt", clock.plus(days=-days)), consistent=True)
        return len({r["unitId"] for r in rows})
