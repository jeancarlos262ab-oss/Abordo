import { randomUUID } from "node:crypto";
import { AppError, notFound } from "../lib/errors.js";

/** Vista pública de un cobro: nada del dueño ni del chofer. */
export const chargeView = (c, unit, route) => ({
  id: c.id,
  status: c.status,
  amountCents: c.amountCents,
  unitLabel: unit?.label,
  unitCode: unit?.code, // para ver la unidad en el mapa en vivo (es el mismo código que ya está en el QR)
  route: unit?.route,
  routePath: route?.routePath, // el recorrido que dibuja la app tras pagar (si la unidad está ligada a una ruta del mapa)
  stops: route?.stops,
  qrPayload: c.qrPayload,
  paymentLink: c.payLink,
  expiresAt: c.expiresAt,
  paidAt: c.paidAt,
  tripFinishedAt: c.tripFinishedAt, // NULL + status 'paid' = viaje en curso
  tripEndReason: c.tripEndReason ?? null, // 'driver_shift_ended' = el chofer terminó su turno; NULL = lo finalizó el pasajero
});

export function chargeService({ charges, units, routes, shifts, ownerService, passengerService, pey, config }) {
  /** Sincroniza el estado con pey (plan B del webhook) y vence cobros viejos. */
  async function refresh(charge) {
    if (charge.status !== "pending") return charge;
    try {
      const credentials = await ownerService.getPeyCredentials(charge.ownerId);
      const { status } = await pey.getCharge({ credentials, peyRef: charge.peyRef });
      if (status === "paid") return await charges.pay(charge.id);
      if (status === "failed" || status === "expired") return await charges.setStatus(charge.id, status);
    } catch (e) {
      if (!(e instanceof AppError)) throw e; // si pey no responde, seguimos con el último estado conocido
    }
    return Date.parse(charge.expiresAt) < Date.now() ? charges.setStatus(charge.id, "expired") : charge;
  }

  return {
    async create(unitCode, { payerPhone, passengerId }) {
      const unit = await units.findByCode(unitCode);
      if (!unit?.active) throw notFound("Esa unidad no existe o no está disponible.");
      if (unit.suspended) {
        throw new AppError(409, "unit_suspended", "Esta unidad está en revisión por reportes de pasajeros. Paga en efectivo con el chofer.");
      }
      const settings = await ownerService.getSettings(unit.ownerId);
      if (!ownerService.canChargeWith(settings)) {
        throw new AppError(409, "unit_not_ready", "Esta unidad todavía no puede recibir pagos con CoDi.");
      }
      // Sin chofer en ruta no hay a quién pagarle: el pasaje solo se puede pagar con un turno abierto en la unidad.
      const shift = await shifts.findOpenByUnit(unit.id);
      if (!shift) {
        throw new AppError(409, "unit_not_in_service", "Esta unidad no tiene chofer en ruta en este momento, así que todavía no puedes pagar el pasaje.");
      }
      // Un pasajero con cuenta vinculada recibe el aviso en su banco aunque no escriba el celular.
      payerPhone ??= passengerId ? await passengerService.linkedPhone(passengerId) : undefined;
      const id = randomUUID();
      const expiresAt = new Date(Date.now() + config.chargeTtlMs).toISOString();
      const r = await pey.createCharge({
        credentials: ownerService.credentialsOf(settings),
        clabe: settings.clabe,
        amountCents: unit.fareCents,
        concept: `Pasaje ${unit.label} ${unit.route}`,
        reference: id,
        payerPhone,
        expiresAt,
      });
      const saved = await charges.insert({
        id, ownerId: unit.ownerId, unitId: unit.id, shiftId: shift.id, driverId: shift.driverId,
        amountCents: unit.fareCents, peyRef: r.peyRef, qrPayload: r.qrPayload, payLink: r.payLink, expiresAt, passengerId,
      });
      return chargeView(saved, unit, unit.routeId ? await routes.findById(unit.routeId) : null);
    },

    async getPublic(id) {
      const c = await charges.findById(id);
      if (!c) throw notFound("No encontramos ese cobro.");
      const unit = await units.findById(c.unitId);
      return chargeView(await refresh(c), unit, unit?.routeId ? await routes.findById(unit.routeId) : null);
    },

    /** Pasajero con cuenta: el viaje que sigue en curso (pagado y sin finalizar), o null. */
    async activeTrip(passengerId) {
      const c = await charges.activeTripForPassenger(passengerId);
      if (!c) return null;
      const unit = await units.findById(c.unitId);
      return chargeView(c, unit, unit?.routeId ? await routes.findById(unit.routeId) : null);
    },

    /** Marcar el viaje como finalizado. Solo con el pago confirmado; el id del cobro es el comprobante. */
    async finishTrip(id) {
      const c = await charges.findById(id);
      if (!c) throw notFound("No encontramos ese viaje.");
      if (c.status !== "paid") throw new AppError(409, "trip_not_paid", "Solo puedes finalizar un viaje que ya pagaste.");
      const unit = await units.findById(c.unitId);
      return chargeView(await charges.finishTrip(id), unit, unit?.routeId ? await routes.findById(unit.routeId) : null);
    },

    /** Webhook de pey: idempotente; ignora referencias desconocidas. */
    async applyWebhook({ peyRef, status }) {
      const c = await charges.findByPeyRef(peyRef);
      if (!c) return;
      if (status === "paid") await charges.pay(c.id);
      else if (status === "failed" || status === "expired") await charges.setStatus(c.id, status);
    },
  };
}
