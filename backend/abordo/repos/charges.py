from __future__ import annotations

import random
import time

from .. import clock, keys, timeutil
from ..db import ConditionFailed, Table, TxCanceled


def to_charge(it: dict | None) -> dict | None:
    if it is None:
        return None
    g = it.get
    return {"id": it["id"], "ownerId": it["ownerId"], "unitId": it["unitId"], "shiftId": g("shiftId"), "driverId": g("driverId"),
            "passengerId": g("passengerId"), "amountCents": it["amountCents"], "status": it["status"], "peyRef": g("peyRef"),
            "qrPayload": g("qrPayload"), "payLink": g("payLink"), "createdAt": it["createdAt"], "expiresAt": it["expiresAt"],
            "paidAt": g("paidAt"), "paidSeq": g("paidSeq"), "tripFinishedAt": g("tripFinishedAt"), "tripEndReason": g("tripEndReason"),
            "mode": g("mode", "demo")}  # los cobros anteriores a los dos modos eran todos de demo


def trip_status(status: str, paid_at: str | None, finished_at: str | None) -> str | None:
    """'active' = pagado y sin finalizar; 'finished' = el pasajero lo cerró (o pasaron 12 h); None = no hubo viaje."""
    if status != "paid":
        return None
    return "finished" if finished_at or (paid_at and paid_at < clock.plus(hours=-12)) else "active"


_ST = {"#st": "status"}


def _is_mode(row: dict, mode: str | None) -> bool:
    """Demo y dinero real viven en la misma tabla pero NUNCA se mezclan en listas ni totales. `mode=None` = todos."""
    return mode is None or row.get("mode", "demo") == mode


class ChargesRepo:
    def __init__(self, db: Table, trust_window_days: int = 14, demo_in_trust: bool = True):
        # Con los dos modos activos, los cobros de demo no cuentan para suspender unidades (ni como pagos ni como reportes).
        self.db, self.window_days, self.demo_in_trust = db, trust_window_days, demo_in_trust

    def find_by_id(self, cid: str):
        return to_charge(self.db.get(*keys.charge(cid)))

    def find_by_pey_ref(self, ref: str):
        lock = self.db.get(*keys.pey_ref(ref))
        return self.find_by_id(lock["chargeId"]) if lock else None

    def insert(self, c: dict):
        now = clock.now_iso()
        item = {"pk": keys.charge(c["id"])[0], "sk": "META", "entity": "CHARGE", "id": c["id"], "ownerId": c["ownerId"], "unitId": c["unitId"],
                "shiftId": c.get("shiftId"), "driverId": c.get("driverId"), "passengerId": c.get("passengerId"), "amountCents": c["amountCents"],
                "status": "pending", "peyRef": c.get("peyRef"), "qrPayload": c.get("qrPayload"), "payLink": c.get("payLink"),
                "createdAt": now, "expiresAt": c["expiresAt"], "mode": c.get("mode", "demo")}
        if c.get("passengerId") is not None:  # historial del pasajero (gsi2)
            item.update(gsi2pk=f"PAX#{c['passengerId']}", gsi2sk=f"{now}#{c['id']}")
        ops = [self.db.op_put(item, "attribute_not_exists(pk)")]
        if c.get("peyRef"):
            ops.append(self.db.op_put({"pk": keys.pey_ref(c["peyRef"])[0], "sk": "REF", "chargeId": c["id"]}, "attribute_not_exists(pk)"))
        if c.get("shiftId") is not None:  # marcador "pendiente del turno": sirve para vencerlos al cerrar el turno
            m = keys.shift_pending(c["shiftId"], c["id"])
            ops.append(self.db.op_put({"pk": m[0], "sk": m[1], "ttl": clock.epoch_ms(c["expiresAt"]) // 1000 + 3600}))
        self.db.transact(ops)
        return to_charge(item)

    def pay(self, cid: str):
        """Idempotente: solo la primera llamada cambia el estado y asigna el consecutivo de pago.

        El consecutivo es POR TURNO y vive en el ítem del turno (`paySeq`). Se asigna con concurrencia optimista: en UNA
        transacción se (1) marca pagado el cobro, (2) sube `paySeq` exigiendo que siga valiendo lo leído y suma los totales
        del turno, y (3) escribe el aviso `PAY#<seq>` del turno, el renglón del cuadre del día y la marca de pago de la
        unidad. Si dos pagos coinciden, uno falla la condición y reintenta con el siguiente número. Así los consecutivos
        salen sin repetidos ni huecos y en el orden en que se confirman, y el chofer (que lee con consistencia fuerte)
        nunca ve el 6 sin haber visto el 5."""
        for attempt in range(12):
            raw = self.db.get(*keys.charge(cid))
            if raw is None or raw["status"] not in ("pending", "expired"):
                return to_charge(raw)  # ya pagado (o desconocido): no se paga dos veces
            now = clock.now_iso()
            sid = raw.get("shiftId")
            sh = self.db.get(*keys.shift(sid)) if sid is not None else None
            seq = sh.get("paySeq", 0) + 1 if sh else None
            mode = raw.get("mode", "demo")
            # Totales del turno por modo: demo conserva los campos de siempre; dinero real tiene los suyos.
            count_f, cents_f = ("paidCount", "paidCents") if mode == "demo" else ("livePaidCount", "livePaidCents")
            vals = {":paid": "paid", ":now": now, ":pending": "pending", ":expired": "expired"}
            expr = "SET #st = :paid, paidAt = :now"
            if seq:
                expr += ", paidSeq = :seq"
                vals[":seq"] = seq
            ops = [self.db.op_update(*keys.charge(cid), expr, condition="#st IN (:pending, :expired)", names=_ST, values=vals)]
            if sh:
                cond, cv = ("paySeq = :n", {":n": sh["paySeq"]}) if "paySeq" in sh else ("attribute_not_exists(paySeq)", {})
                ops.append(self.db.op_update(*keys.shift(sid), f"SET paySeq = :seq, lastPaidAt = :now ADD {count_f} :one, {cents_f} :amt",
                                             condition=cond, values={":seq": seq, ":now": now, ":one": 1, ":amt": raw["amountCents"], **cv}))
                f = keys.shift_pay(sid, seq)
                ops.append(self.db.op_put({"pk": f[0], "sk": f[1], "id": cid, "seq": seq, "amountCents": raw["amountCents"], "paidAt": now, "mode": mode}))
                ops.append(self.db.op_delete(*keys.shift_pending(sid, cid)))
            d = keys.owner_day(raw["ownerId"], timeutil.day_of(now), now, cid)
            ops.append(self.db.op_put({"pk": d[0], "sk": d[1], "id": cid, "amountCents": raw["amountCents"], "paidAt": now, "unitId": raw["unitId"],
                                       "driverId": raw.get("driverId"), "seq": seq, "mode": mode}))
            if mode == "live" or self.demo_in_trust:  # marca de pago de la unidad: base de la regla de reportes
                u = keys.unit_paid(raw["unitId"], now, cid)
                ops.append(self.db.op_put({"pk": u[0], "sk": u[1], "ttl": clock.epoch_ms(now) // 1000 + (self.window_days + 2) * 86400}))
            try:
                self.db.transact(ops)
                return self.find_by_id(cid)
            except TxCanceled as e:
                if e.failed(0):
                    return self.find_by_id(cid)  # otro la pagó primero
                time.sleep(random.uniform(0, 0.015 * (attempt + 1)))  # el consecutivo cambió: se reintenta
        raise RuntimeError("No se pudo registrar el pago (demasiada concurrencia en el turno).")

    def finish_trip(self, cid: str):
        """Marca el viaje como finalizado. Idempotente; solo aplica a cobros ya pagados."""
        try:
            self.db.update(*keys.charge(cid), "SET tripFinishedAt = :now", condition="#st = :paid AND attribute_not_exists(tripFinishedAt)",
                           names=_ST, values={":now": clock.now_iso(), ":paid": "paid"})
        except ConditionFailed:
            pass
        return self.find_by_id(cid)

    def end_trips_for_shift(self, shift_id: int) -> int:
        """El chofer cerró su turno: los viajes pagados de ese turno que seguían en curso se dan por terminados."""
        n = 0
        for f in self.db.query(f"SHIFT#{shift_id}", sk=("begins", "PAY#"), consistent=True):
            try:
                self.db.update(*keys.charge(f["id"]), "SET tripFinishedAt = :now, tripEndReason = :r",
                               condition="#st = :paid AND attribute_not_exists(tripFinishedAt)", names=_ST,
                               values={":now": clock.now_iso(), ":r": "driver_shift_ended", ":paid": "paid"})
                n += 1
            except ConditionFailed:
                pass
        return n

    def expire_pending_for_shift(self, shift_id: int) -> int:
        """El chofer cerró su turno: los cobros sin pagar ya no tienen a quién pagarle, así que vencen al instante. Si el
        pasajero ya había autorizado en su banco, el webhook de pey todavía puede marcarlo pagado (`pay` acepta 'expired')."""
        n = 0
        for m in self.db.query(f"SHIFT#{shift_id}", sk=("begins", "PEND#"), consistent=True):
            cid = m["sk"][len("PEND#"):]
            ch = self.db.get(*keys.charge(cid))
            if ch and ch["status"] == "pending":
                now = clock.now_iso()
                try:
                    self.db.update(*keys.charge(cid), "SET #st = :e, expiresAt = :x", condition="#st = :p", names=_ST,
                                   values={":e": "expired", ":x": min(ch["expiresAt"], now), ":p": "pending"})
                    n += 1
                except ConditionFailed:
                    pass
            self.db.delete(m["pk"], m["sk"])
        return n

    def active_trip_for_passenger(self, passenger_id: int, max_hours: int = 12, mode: str | None = "demo"):
        """Viaje en curso: su último cobro pagado sin finalizar (pasadas `max_hours` h se da por terminado)."""
        cutoff = clock.plus(hours=-max_hours)
        # un cobro se paga como mucho ~2 vigencias después de crearse: 1 h de holgura sobra
        rows = self.db.query(f"PAX#{passenger_id}", index="gsi2", forward=False, sk=("gte", clock.plus(hours=-(max_hours + 1))))
        cands = sorted((r for r in rows if r["status"] == "paid" and not r.get("tripFinishedAt") and (r.get("paidAt") or "") > cutoff and _is_mode(r, mode)),
                       key=lambda r: r["paidAt"], reverse=True)
        for r in cands:
            fresh = self.find_by_id(r["id"])  # el índice puede ir unos ms atrás: se confirma en la tabla
            if fresh and fresh["status"] == "paid" and not fresh["tripFinishedAt"]:
                return fresh
        return None

    def set_status(self, cid: str, status: str):
        try:
            self.db.update(*keys.charge(cid), "SET #st = :s", condition="#st = :p", names=_ST, values={":s": status, ":p": "pending"})
        except ConditionFailed:
            pass
        ch = self.db.get(*keys.charge(cid))
        if ch and ch["status"] != "pending" and ch.get("shiftId") is not None:
            self.db.delete(*keys.shift_pending(ch["shiftId"], cid))
        return to_charge(ch)

    # --- avisos y totales del turno (todo sale del ítem del turno y de sus avisos PAY#) -------------------------
    def paid_in_shift_after(self, shift_id: int, after_seq: int, limit: int = 50, mode: str | None = "demo") -> list[dict]:
        rows = self.db.query(f"SHIFT#{shift_id}", sk=("between", f"PAY#{keys.i10(after_seq + 1)}", "PAY#9999999999"), consistent=True, limit=limit)
        rows = [r for r in rows if _is_mode(r, mode)]
        return [{"seq": r["seq"], "id": r["id"], "amountCents": r["amountCents"], "paidAt": r["paidAt"]} for r in rows]

    def recent_paid_in_shift(self, shift_id: int, limit: int = 8, mode: str | None = "demo") -> list[dict]:
        rows = self.db.query(f"SHIFT#{shift_id}", sk=("begins", "PAY#"), forward=False, consistent=True, limit=limit * 4)
        rows = [r for r in rows if _is_mode(r, mode)][:limit]
        return [{"seq": r["seq"], "id": r["id"], "amountCents": r["amountCents"], "paidAt": r["paidAt"]} for r in rows]

    # --- pasajero ---------------------------------------------------------------------------------------------
    def for_passenger(self, passenger_id: int, limit: int, mode: str | None = "demo", offset: int = 0) -> tuple[list[dict], bool]:
        """Historial, del más reciente al más antiguo, en páginas. Devuelve (página, hay_más). Un cobro pendiente cuyo plazo
        ya venció se muestra como `expired`. Se pide uno de más para saber si hay otra página sin contar todo el historial."""
        rows = self.db.query(f"PAX#{passenger_id}", index="gsi2", forward=False, limit=(offset + limit + 1) * 3)
        rows = [r for r in rows if _is_mode(r, mode)][offset:offset + limit + 1]
        has_more, rows = len(rows) > limit, rows[:limit]
        units = self.db.batch_get([keys.unit(r["unitId"]) for r in rows], consistent=False)
        now = clock.now_iso()
        out = []
        for r in rows:
            u = units.get(keys.unit(r["unitId"])) or {}
            st = "expired" if r["status"] == "pending" and r["expiresAt"] < now else r["status"]
            out.append({"id": r["id"], "status": st, "amountCents": r["amountCents"], "unitLabel": u.get("label"), "route": u.get("route"),
                        "createdAt": r["createdAt"], "tripStatus": trip_status(r["status"], r.get("paidAt"), r.get("tripFinishedAt")),
                        "tripEndReason": r.get("tripEndReason")})
        return out, has_more

    def passenger_paid_total(self, passenger_id: int, frm: str, to: str, mode: str | None = "demo") -> tuple[int, int]:
        """(centavos, cantidad de pasajes) pagados en el rango: no dependen de qué página del historial se esté viendo."""
        rows = self.db.query(f"PAX#{passenger_id}", index="gsi2", sk=("gte", clock.to_iso(clock.parse_iso(frm) - __import__("datetime").timedelta(days=1))))
        paid = [r for r in rows if r["status"] == "paid" and frm <= r["paidAt"] < to and _is_mode(r, mode)]
        return sum(r["amountCents"] for r in paid), len(paid)

    # --- dueño ------------------------------------------------------------------------------------------------
    def paid_in_day(self, owner_id: int, date: str, mode: str | None = "demo") -> list[dict]:
        """Cobros pagados del día (hora de México) de un dueño, del más reciente al más antiguo."""
        rows = [r for r in self.db.query(f"OWNERDAY#{owner_id}#{date}", consistent=True) if _is_mode(r, mode)]
        return sorted(rows, key=lambda r: (r["paidAt"], r.get("seq") or 0), reverse=True)
