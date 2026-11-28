import { dayRangeUtc, hourMx } from "../lib/time.js";
import { OFF_ROUTE_M } from "./shiftService.js";

const NO_DRIVER = "Sin chofer";

function groupBy(rows, keyFn, nameFn) {
  const map = new Map();
  for (const r of rows) {
    const k = keyFn(r);
    const g = map.get(k) ?? { id: k, name: nameFn(r), totalCents: 0, count: 0 };
    g.totalCents += r.amount_cents;
    g.count += 1;
    map.set(k, g);
  }
  return [...map.values()].sort((a, b) => b.totalCents - a.totalCents);
}

const STALE_SEC = 45; // sin reporte de GPS por más de esto: "sin señal"

export function reportService({ charges, shifts, positions }) {
  return {
    /** Panel en vivo: los choferes que ya están manejando (turno abierto) y lo que llevan cobrado en él. */
    async live(ownerId) {
      const [open, pos] = await Promise.all([shifts.listOpenByOwner(ownerId), positions.listForOwner(ownerId)]);
      const now = Date.now();
      const positionOf = (s) => {
        const p = pos.get(s.unitId);
        if (!p || p.shiftId !== s.id) return null; // posición de un turno anterior
        return {
          lat: p.lat, lng: p.lng, heading: p.heading, speed: p.speed, updatedAt: p.updatedAt,
          offRouteM: p.offRouteM == null ? null : Math.round(p.offRouteM),
          offRoute: p.offRouteM != null && p.offRouteM > OFF_ROUTE_M,
          stale: now - Date.parse(p.updatedAt) > STALE_SEC * 1000,
        };
      };
      return {
        now: new Date(now).toISOString(),
        shifts: open.map((s) => ({
          shiftId: s.id, startedAt: s.startedAt, position: positionOf(s),
          unit: { id: s.unitId, label: s.unitLabel, route: s.route, routeId: s.routeId, fareCents: s.fareCents },
          driver: { id: s.driverId, name: s.driverName },
          count: s.count, amountCents: s.amountCents, lastPaidAt: s.lastPaidAt,
        })),
      };
    },
    async summary(ownerId, date) {
      const { from, to } = dayRangeUtc(date);
      const rows = await charges.paidInRange(ownerId, from, to);
      const hourly = Array.from({ length: 24 }, (_, hour) => ({ hour, totalCents: 0 }));
      for (const r of rows) hourly[hourMx(r.paid_at)].totalCents += r.amount_cents;
      return {
        date,
        totalCents: rows.reduce((s, r) => s + r.amount_cents, 0),
        count: rows.length,
        hourly,
        byDriver: groupBy(rows, (r) => r.driver_id ?? 0, (r) => r.driver_name ?? NO_DRIVER),
        byUnit: groupBy(rows, (r) => r.unit_id, (r) => r.unit_label),
      };
    },
    async history(ownerId, date, { unitId, driverId, limit, offset }) {
      const { from, to } = dayRangeUtc(date);
      const { total, rows } = await charges.historyInRange(ownerId, from, to, { unitId, driverId, limit, offset });
      return {
        total,
        items: rows.map((r) => ({
          id: r.id, amountCents: r.amount_cents, paidAt: r.paid_at, unitLabel: r.unit_label, driverName: r.driver_name ?? NO_DRIVER,
        })),
      };
    },
  };
}
