import { first, iso } from "./_util.js";

const toPos = (r) =>
  r && {
    unitId: r.unit_id, shiftId: r.shift_id, lat: r.lat, lng: r.lng, heading: r.heading, speed: r.speed,
    offRouteM: r.off_route_m, updatedAt: iso(r.updated_at),
  };

/** Última posición conocida de cada unidad con turno abierto (una fila por unidad). */
export function positionsRepo(db) {
  return {
    async findByUnit(unitId) {
      return toPos(first(await db.query("SELECT * FROM unit_positions WHERE unit_id = $1", [unitId])));
    },
    async upsert({ unitId, shiftId, lat, lng, heading, speed, offRouteM }) {
      await db.query(
        `INSERT INTO unit_positions (unit_id, shift_id, lat, lng, heading, speed, off_route_m, updated_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7, now())
         ON CONFLICT (unit_id) DO UPDATE SET shift_id = EXCLUDED.shift_id, lat = EXCLUDED.lat, lng = EXCLUDED.lng,
           heading = EXCLUDED.heading, speed = EXCLUDED.speed, off_route_m = EXCLUDED.off_route_m, updated_at = now()`,
        [unitId, shiftId, lat, lng, heading ?? null, speed ?? null, offRouteM ?? null],
      );
    },
    async remove(unitId) {
      await db.query("DELETE FROM unit_positions WHERE unit_id = $1", [unitId]);
    },
    /** Posiciones de las unidades de un dueño (para el panel en vivo), por id de unidad. */
    async listForOwner(ownerId) {
      const { rows } = await db.query(
        "SELECT p.* FROM unit_positions p JOIN units u ON u.id = p.unit_id WHERE u.owner_id = $1",
        [ownerId],
      );
      return new Map(rows.map((r) => [r.unit_id, toPos(r)]));
    },
    /**
     * Unidades en servicio con señal reciente, para el mapa de los pasajeros. Solo de dueños verificados
     * y no suspendidos, y solo con turno abierto. No incluye nada del chofer.
     */
    async listPublicFresh(maxAgeSec) {
      const { rows } = await db.query(
        `SELECT p.*, u.label AS unit_label, u.route_id
           FROM unit_positions p
           JOIN units u ON u.id = p.unit_id
           JOIN shifts s ON s.id = p.shift_id AND s.ended_at IS NULL
           JOIN owner_settings o ON o.owner_id = u.owner_id AND o.verified_at IS NOT NULL AND o.suspended_at IS NULL
          WHERE u.active AND p.updated_at > now() - make_interval(secs => $1)`,
        [maxAgeSec],
      );
      return rows.map((r) => ({ ...toPos(r), unitLabel: r.unit_label, routeId: r.route_id ?? null }));
    },
  };
}
