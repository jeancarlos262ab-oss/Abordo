import { uniqueViolationOf } from "../db/errors.js";
import { badRequest, conflict, forbidden, notFound } from "../lib/errors.js";
import { bearingDeg, distanceToPathM, haversineM } from "../lib/geo.js";

const paymentView = (c) => ({ seq: c.paidSeq, id: c.id, amountCents: c.amountCents, paidAt: c.paidAt });

/** Más lejos que esto del trazo de su ruta = la unidad va por otro camino. */
export const OFF_ROUTE_M = 150;

export function shiftService({ shifts, units, charges, routes, positions, users, settings }) {
  const snapshot = async (shift) => {
    if (!shift) return { shift: null, totals: { count: 0, amountCents: 0 }, recent: [] };
    const [t, unit, recent, latestSeq] = await Promise.all([
      charges.shiftTotals(shift.id),
      units.findById(shift.unitId),
      charges.recentPaidInShift(shift.id),
      charges.latestSeq(shift.id),
    ]);
    return {
      shift: { id: shift.id, startedAt: shift.startedAt, unit: { id: unit.id, label: unit.label, route: unit.route, fareCents: unit.fareCents } },
      totals: { count: t.count, amountCents: t.total },
      recent: recent.map(paymentView),
      latestSeq,
    };
  };

  const unitBrief = (u) => ({ id: u.id, label: u.label, route: u.route, fareCents: u.fareCents });

  /** Cómo elige unidad este chofer: él mismo, o la que su dueño le asignó (null si todavía no tiene). */
  async function assignmentOf(driver) {
    const [s, fresh] = await Promise.all([settings.get(driver.ownerId), users.findById(driver.id)]);
    const mode = s.assignmentMode;
    if (mode !== "owner_assigns") return { mode, unit: null };
    const unit = fresh?.assignedUnitId ? await units.findOwned(driver.ownerId, fresh.assignedUnitId) : null;
    return { mode, unit: unit?.active ? unit : null };
  }

  return {
    /** Unidades que el chofer puede escoger: todas las activas, o solo la suya si el dueño las asigna. */
    async availableUnits(driver) {
      const a = await assignmentOf(driver);
      if (a.mode === "owner_assigns") return a.unit ? [unitBrief(a.unit)] : [];
      return (await units.list(driver.ownerId, { onlyActive: true })).map(unitBrief);
    },

    /** Para la pantalla de inicio del chofer: el modo y, si el dueño asigna, su unidad con ruta y pasaje. */
    async assignment(driver) {
      const a = await assignmentOf(driver);
      return { mode: a.mode, unit: a.unit ? unitBrief(a.unit) : null };
    },

    async current(driver) {
      return snapshot(await shifts.findOpenByDriver(driver.id));
    },

    async start(driver, requestedUnitId) {
      // Si el dueño asigna las unidades, el chofer solo puede abrir turno en la suya (y no hace falta que mande cuál).
      const a = await assignmentOf(driver);
      let unitId = requestedUnitId;
      if (a.mode === "owner_assigns") {
        if (!a.unit) throw conflict("Tu dueño todavía no te asigna una unidad. Avísale para que te asigne una.");
        if (unitId != null && unitId !== a.unit.id) throw forbidden("Tu dueño te asignó otra unidad.");
        unitId = a.unit.id;
      } else if (unitId == null) {
        throw badRequest("Elige una unidad para empezar el turno.");
      }
      const unit = await units.findOwned(driver.ownerId, unitId);
      if (!unit?.active) throw notFound("Esa unidad no está disponible.");
      if (await shifts.findOpenByDriver(driver.id)) throw conflict("Ya tienes un turno abierto.");
      if (await shifts.findOpenByUnit(unit.id)) throw conflict("Esa unidad ya tiene un turno abierto con otro chofer.");
      try {
        return await snapshot(await shifts.start(driver.id, unit.id));
      } catch (err) {
        // Dos peticiones simultáneas: los índices únicos parciales deciden y aquí se traducen al mismo mensaje.
        const c = uniqueViolationOf(err);
        if (c === "uq_open_shift_driver") throw conflict("Ya tienes un turno abierto.");
        if (c === "uq_open_shift_unit") throw conflict("Esa unidad ya tiene un turno abierto con otro chofer.");
        throw err;
      }
    },

    async end(driver) {
      const open = await shifts.findOpenByDriver(driver.id);
      if (!open) throw notFound("No tienes un turno abierto.");
      const summary = await snapshot(open);
      await shifts.end(open.id);
      await charges.endTripsForShift(open.id); // los pasajeros de este turno ven "el chofer terminó su turno" y quedan libres para pagar otra vez
      await charges.expirePendingForShift(open.id); // cobros sin pagar de este turno: ya no hay chofer a quien pagarle
      await positions.remove(open.unitId); // al terminar el turno la unidad deja de verse en el mapa
      return summary;
    },

    /** El teléfono del chofer reporta dónde va. Guarda la última posición, calcula el rumbo y qué tan lejos está de su ruta. */
    async reportPosition(driver, { lat, lng, heading, speed }) {
      const open = await shifts.findOpenByDriver(driver.id);
      if (!open) throw notFound("No tienes un turno abierto.");
      const prev = await positions.findByUnit(open.unitId);
      const sameShift = prev && prev.shiftId === open.id ? prev : null;
      // Sin rumbo del GPS (parado o sin brújula): se deduce del movimiento; si no se movió, se conserva el anterior.
      let hdg = heading ?? null;
      if (hdg == null && sameShift) {
        hdg = haversineM(sameShift.lat, sameShift.lng, lat, lng) >= 6 ? bearingDeg(sameShift.lat, sameShift.lng, lat, lng) : sameShift.heading;
      }
      const unit = await units.findById(open.unitId);
      const route = unit?.routeId ? await routes.findById(unit.routeId) : null;
      const offRouteM = route?.routePath?.length >= 2 ? distanceToPathM(lat, lng, route.routePath) : null;
      await positions.upsert({ unitId: open.unitId, shiftId: open.id, lat, lng, heading: hdg, speed, offRouteM });
      return { ok: true, offRoute: offRouteM != null && offRouteM > OFF_ROUTE_M };
    },

    /** Pagos nuevos desde el consecutivo `afterSeq` (el teléfono los anuncia con voz). */
    async newPayments(driver, afterSeq) {
      const open = await shifts.findOpenByDriver(driver.id);
      if (!open) return { payments: [], latestSeq: afterSeq };
      const list = await charges.paidInShiftAfter(open.id, afterSeq);
      return { payments: list.map(paymentView), latestSeq: list.at(-1)?.paidSeq ?? afterSeq };
    },
  };
}
