import logging
import uuid
from datetime import timedelta

from .. import clock
from ..errors import AppError, not_found

log = logging.getLogger("abordo")


def charge_view(c, unit, route):
    """Vista pública de un cobro: nada del dueño ni del chofer."""
    return {"id": c["id"], "status": c["status"], "amountCents": c["amountCents"],
            "unitLabel": unit["label"] if unit else None,
            "unitCode": unit["code"] if unit else None,  # para ver la unidad en el mapa en vivo (el mismo código del QR)
            "route": unit["route"] if unit else None,
            "routePath": route["routePath"] if route else None,  # el recorrido que dibuja la app tras pagar
            "stops": route["stops"] if route else None,
            "qrPayload": c["qrPayload"], "paymentLink": c["payLink"], "expiresAt": c["expiresAt"], "paidAt": c["paidAt"],
            "tripFinishedAt": c["tripFinishedAt"],  # None + status 'paid' = viaje en curso
            "tripEndReason": c["tripEndReason"],   # 'driver_shift_ended' = el chofer terminó su turno
            "mode": c["mode"]}                      # 'demo' = simulado, sin dinero · 'live' = dinero real por CoDi


def _is_uuid(x) -> bool:
    try:
        return isinstance(x, str) and str(uuid.UUID(x)) == x.lower()
    except ValueError:
        return False


class ChargeService:
    def __init__(self, charges, units, routes, shifts, owners, passengers, pey, config):
        self.charges, self.units, self.routes, self.shifts = charges, units, routes, shifts
        self.owners, self.passengers, self.pey, self.config = owners, passengers, pey, config
        # pey no cancela QR ni push: un cobro vencido para nosotros puede seguir siendo pagable en el banco del pasajero.
        self.late_grace_s = config.charge_ttl_s + 60

    def _route_of(self, unit):
        return self.routes.find_by_id(unit["routeId"]) if unit and unit.get("routeId") else None

    def _refresh(self, c):
        """Sincroniza el estado con pey (plan B del webhook) y vence cobros viejos. "Pagado" solo si pey lo confirma."""
        is_open = c["status"] == "pending"
        try:
            client = self.pey.get(c["mode"])  # el cobro se consulta con el mismo modo con que se creó
        except AppError:
            client = None  # el servidor ya no ofrece ese modo: se queda con el último estado conocido
        late = (client is not None and client.reconciles_expired and c["status"] == "expired"
                and clock.now() < clock.parse_iso(c["expiresAt"]) + timedelta(seconds=self.late_grace_s))
        if not is_open and not late:
            return c
        try:
            if client is None:
                raise AppError(409, "mode_unavailable", "Modo no disponible.")
            creds = self.owners.get_pey_credentials(c["ownerId"])
            status = client.get_charge(creds, c["peyRef"], c["amountCents"])["status"]
            if status == "paid":
                return self.charges.pay(c["id"])
            if is_open and status in ("failed", "expired"):
                return self.charges.set_status(c["id"], status)
        except AppError:
            pass  # si pey no responde, seguimos con el último estado conocido
        if not is_open:
            return c
        return self.charges.set_status(c["id"], "expired") if c["expiresAt"] < clock.now_iso() else c

    def create(self, unit_code: str, payer_phone=None, passenger_id=None, mode: str = "demo"):
        unit = self.units.find_by_code(unit_code)
        if not unit or not unit["active"]:
            raise not_found("Esa unidad no existe o no está disponible.")
        if unit["suspended"]:
            raise AppError(409, "unit_suspended", "Esta unidad está en revisión por reportes de pasajeros. Paga en efectivo con el chofer.")
        settings = self.owners.get_settings(unit["ownerId"])
        if not self.owners.can_charge_with(settings, mode):
            log.warning("unit_not_ready: unidad=%s modo=%s clabe=%s llave=%s verificada=%s verifiedMode=%s suspendida=%s", unit["id"], mode,
                        bool(settings["clabe"]), bool(settings["peyKeyEnc"]), bool(settings["verifiedAt"]), settings["verifiedMode"], bool(settings["suspendedAt"]))
            raise AppError(409, "unit_not_ready", "Esta unidad todavía no puede recibir pagos con CoDi.")
        # Sin chofer en ruta no hay a quién pagarle: solo se paga con un turno abierto en la unidad.
        shift = self.shifts.find_open_by_unit(unit["id"])
        if not shift:
            raise AppError(409, "unit_not_in_service", "Esta unidad no tiene chofer en ruta en este momento, así que todavía no puedes pagar el pasaje.")
        # Un pasajero con cuenta vinculada recibe el aviso en su banco aunque no escriba el celular.
        if payer_phone is None and passenger_id:
            payer_phone = self.passengers.linked_phone(passenger_id)
        cid = str(uuid.uuid4())
        expires_at = clock.plus(self.config.charge_ttl_s)
        r = self.pey.get(mode).create_charge(credentials=self.owners.credentials_of(settings), clabe=settings["clabe"], amount_cents=unit["fareCents"],
                                   concept=f"Pasaje {unit['label']} {unit['route']}", reference=cid, payer_phone=payer_phone, expires_at=expires_at)
        saved = self.charges.insert({"id": cid, "ownerId": unit["ownerId"], "unitId": unit["id"], "shiftId": shift["id"], "driverId": shift["driverId"],
                                     "amountCents": unit["fareCents"], "peyRef": r["peyRef"], "qrPayload": r["qrPayload"], "payLink": r["payLink"],
                                     "expiresAt": expires_at, "passengerId": passenger_id, "mode": mode})
        return charge_view(saved, unit, self._route_of(unit))

    def get_public(self, cid: str):
        c = self.charges.find_by_id(cid)
        if not c:
            raise not_found("No encontramos ese cobro.")
        unit = self.units.find_by_id(c["unitId"])
        return charge_view(self._refresh(c), unit, self._route_of(unit))

    def active_trip(self, passenger_id: int, mode: str = "demo"):
        """Pasajero con cuenta: el viaje que sigue en curso (pagado y sin finalizar), o None."""
        c = self.charges.active_trip_for_passenger(passenger_id, mode=mode)
        if not c:
            return None
        unit = self.units.find_by_id(c["unitId"])
        return charge_view(c, unit, self._route_of(unit))

    def finish_trip(self, cid: str):
        """Solo con el pago confirmado; el id del cobro es el comprobante."""
        c = self.charges.find_by_id(cid)
        if not c:
            raise not_found("No encontramos ese viaje.")
        if c["status"] != "paid":
            raise AppError(409, "trip_not_paid", "Solo puedes finalizar un viaje que ya pagaste.")
        unit = self.units.find_by_id(c["unitId"])
        return charge_view(self.charges.finish_trip(cid), unit, self._route_of(unit))

    def apply_webhook(self, evt: dict):
        """Webhook de pey: idempotente; ignora lo que no reconoce. El evento solo sirve para ubicar el cobro; el pago se da
        por bueno únicamente si pey lo confirma al consultarlo con las credenciales del dueño."""
        c = self.charges.find_by_id(evt["chargeId"]) if _is_uuid(evt.get("chargeId")) else None
        for ref in evt.get("refs") or []:
            c = c or self.charges.find_by_pey_ref(ref)
        if not c:
            return
        if evt.get("status") == "paid":
            self._refresh(c)
        elif evt.get("status") in ("failed", "expired"):  # solo existen en demo
            self.charges.set_status(c["id"], evt["status"])
