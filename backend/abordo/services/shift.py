from .. import geo
from ..repos.shifts import totals_of
from ..errors import UniqueViolation, bad_request, conflict, forbidden, not_found

OFF_ROUTE_M = 150  # más lejos que esto del trazo de su ruta = la unidad va por otro camino


def _payment_view(p):
    return {"seq": p["seq"], "id": p["id"], "amountCents": p["amountCents"], "paidAt": p["paidAt"]}


def _unit_brief(u):
    return {"id": u["id"], "label": u["label"], "route": u["route"], "fareCents": u["fareCents"]}


class ShiftService:
    def __init__(self, shifts, units, charges, routes, positions, users, settings):
        self.shifts, self.units, self.charges, self.routes = shifts, units, charges, routes
        self.positions, self.users, self.settings = positions, users, settings

    def _snapshot(self, shift, mode="demo"):
        if not shift:
            return {"shift": None, "totals": {"count": 0, "amountCents": 0}, "recent": []}
        unit = self.units.find_by_id(shift["unitId"])
        return {"shift": {"id": shift["id"], "startedAt": shift["startedAt"], "unit": _unit_brief(unit)},
                "totals": totals_of(shift, mode),
                "recent": [_payment_view(p) for p in self.charges.recent_paid_in_shift(shift["id"], mode=mode)],
                "latestSeq": shift["paySeq"]}

    def _assignment_of(self, driver):
        """Cómo elige unidad este chofer: él mismo, o la que su dueño le asignó (None si todavía no tiene)."""
        mode = self.settings.get(driver["ownerId"])["assignmentMode"]
        if mode != "owner_assigns":
            return {"mode": mode, "unit": None}
        fresh = self.users.find_by_id(driver["id"])
        unit = self.units.find_owned(driver["ownerId"], fresh["assignedUnitId"]) if fresh and fresh["assignedUnitId"] else None
        return {"mode": mode, "unit": unit if unit and unit["active"] else None}

    def available_units(self, driver):
        """Unidades que el chofer puede escoger: todas las activas, o solo la suya si el dueño las asigna."""
        a = self._assignment_of(driver)
        if a["mode"] == "owner_assigns":
            return [_unit_brief(a["unit"])] if a["unit"] else []
        return [_unit_brief(u) for u in self.units.list(driver["ownerId"], only_active=True)]

    def assignment(self, driver):
        a = self._assignment_of(driver)
        return {"mode": a["mode"], "unit": _unit_brief(a["unit"]) if a["unit"] else None}

    def current(self, driver, mode="demo"):
        return self._snapshot(self.shifts.find_open_by_driver(driver["id"]), mode)

    def start(self, driver, requested_unit_id, mode="demo"):
        a = self._assignment_of(driver)
        unit_id = requested_unit_id
        if a["mode"] == "owner_assigns":  # el chofer solo puede abrir turno en la suya (y no hace falta que mande cuál)
            if not a["unit"]:
                raise conflict("Tu dueño todavía no te asigna una unidad. Avísale para que te asigne una.")
            if unit_id is not None and unit_id != a["unit"]["id"]:
                raise forbidden("Tu dueño te asignó otra unidad.")
            unit_id = a["unit"]["id"]
        elif unit_id is None:
            raise bad_request("Elige una unidad para empezar el turno.")
        unit = self.units.find_owned(driver["ownerId"], unit_id)
        if not unit or not unit["active"]:
            raise not_found("Esa unidad no está disponible.")
        if self.shifts.find_open_by_driver(driver["id"]):
            raise conflict("Ya tienes un turno abierto.")
        if self.shifts.find_open_by_unit(unit["id"]):
            raise conflict("Esa unidad ya tiene un turno abierto con otro chofer.")
        try:
            return self._snapshot(self.shifts.start(driver["ownerId"], driver["id"], unit["id"]), mode)
        except UniqueViolation as e:  # dos peticiones simultáneas: los candados deciden y aquí se traducen al mismo mensaje
            if e.constraint == "uq_open_shift_driver":
                raise conflict("Ya tienes un turno abierto.") from None
            if e.constraint == "uq_open_shift_unit":
                raise conflict("Esa unidad ya tiene un turno abierto con otro chofer.") from None
            raise

    def end(self, driver, mode="demo"):
        open_ = self.shifts.find_open_by_driver(driver["id"])
        if not open_:
            raise not_found("No tienes un turno abierto.")
        summary = self._snapshot(open_, mode)
        self.shifts.end(open_["id"])
        self.charges.end_trips_for_shift(open_["id"])  # los pasajeros ven "el chofer terminó su turno" y quedan libres para pagar otra vez
        self.charges.expire_pending_for_shift(open_["id"])  # cobros sin pagar de este turno: ya no hay chofer a quien pagarle
        self.positions.remove(open_["unitId"])  # al terminar el turno la unidad deja de verse en el mapa
        return summary

    def report_position(self, driver, lat, lng, heading=None, speed=None):
        """Guarda la última posición, calcula el rumbo y qué tan lejos está de su ruta."""
        open_ = self.shifts.find_open_by_driver(driver["id"])
        if not open_:
            raise not_found("No tienes un turno abierto.")
        prev = self.positions.find_by_unit(open_["unitId"])
        prev = prev if prev and prev["shiftId"] == open_["id"] else None
        hdg = heading
        if hdg is None and prev:  # sin rumbo del GPS: se deduce del movimiento; si no se movió, se conserva el anterior
            hdg = geo.bearing_deg(prev["lat"], prev["lng"], lat, lng) if geo.haversine_m(prev["lat"], prev["lng"], lat, lng) >= 6 else prev["heading"]
        unit = self.units.find_by_id(open_["unitId"])
        route = self.routes.find_by_id(unit["routeId"]) if unit and unit.get("routeId") else None
        off = geo.distance_to_path_m(lat, lng, route["routePath"]) if route and len(route["routePath"]) >= 2 else None
        self.positions.upsert(open_["ownerId"], open_["unitId"], open_["id"], lat, lng, hdg, speed, off)
        return {"ok": True, "offRoute": off is not None and off > OFF_ROUTE_M}

    def new_payments(self, driver, after_seq: int, mode="demo"):
        """Pagos nuevos desde el consecutivo `after_seq` (el teléfono los anuncia con voz)."""
        open_ = self.shifts.find_open_by_driver(driver["id"])
        if not open_:
            return {"payments": [], "latestSeq": after_seq}
        lst = self.charges.paid_in_shift_after(open_["id"], after_seq, mode=mode)
        return {"payments": [_payment_view(p) for p in lst], "latestSeq": lst[-1]["seq"] if lst else after_seq}
