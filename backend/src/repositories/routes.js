import { first } from "./_util.js";

/** Los puntos se guardan en orden: el primero es el inicio, el último el fin y el resto paradas. */
const kindOf = (i, n) => (i === 0 ? "start" : i === n - 1 ? "end" : "stop");

const toRoute = (r) =>
  r && {
    id: r.id,
    ownerId: r.owner_id,
    name: r.name,
    active: r.active,
    units: Number(r.units ?? 0),
    stops: r.points.map((p, i) => ({ name: p.name ?? "", lat: p.lat, lng: p.lng, kind: kindOf(i, r.points.length) })),
    routePath: r.points.map((p) => [p.lat, p.lng]), // el trazo que dibuja la app: [[lat, lng], ...]
  };

const UNITS = "(SELECT count(*) FROM units u WHERE u.route_id = r.id AND u.active) AS units";
const clean = (points) => points.map((p) => ({ lat: p.lat, lng: p.lng, ...(p.name ? { name: p.name } : {}) }));

export function routesRepo(db) {
  const one = async (sql, params) => toRoute(first(await db.query(sql, params)));
  return {
    findById: (id) => one(`SELECT r.*, ${UNITS} FROM routes r WHERE r.id = $1 AND r.active`, [id]),
    findOwned: (ownerId, id) => one(`SELECT r.*, ${UNITS} FROM routes r WHERE r.id = $1 AND r.owner_id = $2 AND r.active`, [id, ownerId]),
    async list(ownerId) {
      const { rows } = await db.query(`SELECT r.*, ${UNITS} FROM routes r WHERE r.owner_id = $1 AND r.active ORDER BY lower(r.name)`, [ownerId]);
      return rows.map(toRoute);
    },
    /** Rutas de todos los dueños, para el mapa público. Solo de dueños verificados y no suspendidos. */
    async listPublic() {
      const { rows } = await db.query(
        `SELECT r.*, ${UNITS}
           FROM routes r JOIN owner_settings s ON s.owner_id = r.owner_id
          WHERE r.active AND s.verified_at IS NOT NULL AND s.suspended_at IS NULL
          ORDER BY lower(r.name)`,
      );
      return rows.map(toRoute);
    },
    async count(ownerId) {
      return Number(first(await db.query("SELECT count(*) AS n FROM routes WHERE owner_id = $1 AND active", [ownerId])).n);
    },
    create: (ownerId, { name, points }) =>
      one("INSERT INTO routes (owner_id, name, points) VALUES ($1,$2,$3::jsonb) RETURNING *", [ownerId, name, JSON.stringify(clean(points))]),
    async update(id, { name, points }) {
      await db.query("UPDATE routes SET name = COALESCE($1, name), points = COALESCE($2::jsonb, points) WHERE id = $3", [name ?? null, points ? JSON.stringify(clean(points)) : null, id]);
      return this.findById(id);
    },
    /** Se "borra" apagándola; las unidades que la usaban conservan el nombre como texto. */
    async remove(id) {
      await db.query("UPDATE units SET route_id = NULL WHERE route_id = $1", [id]);
      await db.query("UPDATE routes SET active = FALSE WHERE id = $1", [id]);
    },
  };
}
