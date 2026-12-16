from .. import clock, timeutil
from ..pagination import paginate
from ..repos.shifts import totals_of
from .shift import OFF_ROUTE_M

NO_DRIVER = "Sin chofer"
STALE_SEC = 45  # sin reporte de GPS por más de esto: "sin señal"


def _group_by(rows, key_fn, name_fn):
    groups: dict = {}
    for r in rows:
        k = key_fn(r)
        g = groups.setdefault(k, {"id": k, "name": name_fn(r), "totalCents": 0, "count": 0})
        g["totalCents"] += r["amountCents"]
        g["count"] += 1
    return sorted(groups.values(), key=lambda g: -g["totalCents"])


class ReportService:
    def __init__(self, charges, shifts, positions, units, users):
        self.charges, self.shifts, self.positions, self.units, self.users = charges, shifts, positions, units, users

    def live(self, owner_id: int, mode: str = "demo"):
        """Panel en vivo: los choferes que ya están manejando (turno abierto) y lo que llevan cobrado en él."""
        open_ = self.shifts.list_open_by_owner(owner_id)
        pos = self.positions.list_for_owner(owner_id)
        units = {u["id"]: u for u in self.units.list(owner_id)}
        drivers = {d["id"]: d for d in self.users.list_drivers(owner_id)}
        now = clock.now()

        def position_of(s):
            p = pos.get(s["unitId"])
            if not p or p["shiftId"] != s["id"]:
                return None  # posición de un turno anterior
            off = p["offRouteM"]
            return {"lat": p["lat"], "lng": p["lng"], "heading": p["heading"], "speed": p["speed"], "updatedAt": p["updatedAt"],
                    "offRouteM": None if off is None else round(off), "offRoute": off is not None and off > OFF_ROUTE_M,
                    "stale": (now - clock.parse_iso(p["updatedAt"])).total_seconds() > STALE_SEC}

        shifts = []
        for s in open_:
            u, d = units.get(s["unitId"]), drivers.get(s["driverId"])
            if not u or not d:
                continue
            shifts.append({"shiftId": s["id"], "startedAt": s["startedAt"], "position": position_of(s),
                           "unit": {"id": u["id"], "label": u["label"], "route": u["route"], "routeId": u["routeId"], "fareCents": u["fareCents"]},
                           "driver": {"id": d["id"], "name": d["name"]}, **totals_of(s, mode),
                           "lastPaidAt": s["lastPaidAt"]})
        return {"now": clock.to_iso(now), "shifts": shifts}

    def summary(self, owner_id: int, date: str, mode: str = "demo"):
        rows = self.charges.paid_in_day(owner_id, date, mode)
        units = {u["id"]: u["label"] for u in self.units.list(owner_id)}
        drivers = {d["id"]: d["name"] for d in self.users.list_drivers(owner_id)}
        hourly = [{"hour": h, "totalCents": 0} for h in range(24)]
        for r in rows:
            hourly[timeutil.hour_mx(r["paidAt"])]["totalCents"] += r["amountCents"]
        return {"date": date, "totalCents": sum(r["amountCents"] for r in rows), "count": len(rows), "hourly": hourly,
                "byDriver": _group_by(rows, lambda r: r.get("driverId") or 0, lambda r: drivers.get(r.get("driverId"), NO_DRIVER)),
                "byUnit": _group_by(rows, lambda r: r["unitId"], lambda r: units.get(r["unitId"], "—"))}

    def history(self, owner_id: int, date: str, unit_id=None, driver_id=None, limit=50, offset=0, mode: str = "demo"):
        rows = self.charges.paid_in_day(owner_id, date, mode)
        if unit_id:
            rows = [r for r in rows if r["unitId"] == unit_id]
        if driver_id:
            rows = [r for r in rows if r.get("driverId") == driver_id]
        units = {u["id"]: u["label"] for u in self.units.list(owner_id)}
        drivers = {d["id"]: d["name"] for d in self.users.list_drivers(owner_id)}
        page, meta = paginate(rows, limit, offset)
        return {**meta, "items": [{"id": r["id"], "amountCents": r["amountCents"], "paidAt": r["paidAt"], "unitLabel": units.get(r["unitId"], "—"),
                                   "driverName": drivers.get(r.get("driverId"), NO_DRIVER)} for r in page]}
