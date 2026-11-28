import { iso, first } from "./_util.js";

const toShift = (r) => r && { id: r.id, driverId: r.driver_id, unitId: r.unit_id, startedAt: iso(r.started_at), endedAt: iso(r.ended_at) };

export function shiftsRepo(db) {
  const one = async (sql, params) => toShift(first(await db.query(sql, params)));
  return {
    findOpenByDriver: (driverId) => one("SELECT * FROM shifts WHERE driver_id = $1 AND ended_at IS NULL", [driverId]),
    findOpenByUnit: (unitId) => one("SELECT * FROM shifts WHERE unit_id = $1 AND ended_at IS NULL", [unitId]),
    start: (driverId, unitId) => one("INSERT INTO shifts (driver_id, unit_id) VALUES ($1, $2) RETURNING *", [driverId, unitId]),
    end: (id) => one("UPDATE shifts SET ended_at = now() WHERE id = $1 RETURNING *", [id]),
    /**
     * Turnos abiertos de un dueño ("en vivo"): quién maneja qué unidad y cuánto lleva cobrado en ese turno.
     * Una sola consulta; los totales salen de los cobros pagados del propio turno.
     */
    async listOpenByOwner(ownerId) {
      const { rows } = await db.query(
        `SELECT s.id, s.started_at, s.unit_id, u.label AS unit_label, u.route, u.route_id, u.fare_cents,
                s.driver_id, d.name AS driver_name,
                COALESCE(t.count, 0)::int AS count, COALESCE(t.total, 0)::int AS total, t.last_paid_at
           FROM shifts s
           JOIN units u ON u.id = s.unit_id
           JOIN users d ON d.id = s.driver_id
           LEFT JOIN LATERAL (
                SELECT COUNT(*) AS count, SUM(c.amount_cents) AS total, MAX(c.paid_at) AS last_paid_at
                  FROM charges c WHERE c.shift_id = s.id AND c.status = 'paid'
           ) t ON TRUE
          WHERE u.owner_id = $1 AND s.ended_at IS NULL
          ORDER BY s.started_at`,
        [ownerId],
      );
      return rows.map((r) => ({
        id: r.id, startedAt: iso(r.started_at), unitId: r.unit_id, unitLabel: r.unit_label, route: r.route, routeId: r.route_id ?? null, fareCents: r.fare_cents,
        driverId: r.driver_id, driverName: r.driver_name, count: r.count, amountCents: r.total, lastPaidAt: iso(r.last_paid_at),
      }));
    },
  };
}
