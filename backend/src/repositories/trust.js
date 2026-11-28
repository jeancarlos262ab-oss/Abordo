import { first } from "./_util.js";

const LOCK_BASE = 800_000_000; // + id de la unidad: serializa las evaluaciones de reportes de UNA unidad

export function trustRepo(db) {
  return {
    /** Registra el reporte; devuelve false si ese cobro ya había reportado (idempotente). */
    async addReport({ unitId, chargeId, reporter, reason }) {
      const r = first(
        await db.query(
          "INSERT INTO unit_reports (unit_id, charge_id, reporter, reason) VALUES ($1,$2,$3,$4) ON CONFLICT ON CONSTRAINT uq_report_charge DO NOTHING RETURNING id",
          [unitId, chargeId, reporter, reason],
        ),
      );
      return !!r;
    },

    /**
     * Evalúa la unidad dentro de una transacción con candado (dos reportes simultáneos no la suspenden dos veces).
     * `decide({ reporters, paid })` es la regla de negocio (vive en el servicio); si devuelve horas > 0 se suspende.
     * Solo cuentan reportes posteriores a la última suspensión: reabrir la unidad no la condena por lo ya sancionado.
     */
    lockedEvaluate: (unitId, windowDays, decide) =>
      db.tx(async (t) => {
        await t.query("SELECT pg_advisory_xact_lock($1::bigint)", [LOCK_BASE + unitId]);
        const s = first(
          await t.query(
            `WITH since AS (
               SELECT GREATEST(COALESCE((SELECT MAX(created_at) FROM unit_flags WHERE unit_id = $1), '-infinity'::timestamptz),
                               now() - make_interval(days => $2::int)) AS at
             )
             SELECT
               (SELECT COUNT(DISTINCT reporter) FROM unit_reports WHERE unit_id = $1 AND created_at > (SELECT at FROM since))::int AS reporters,
               (SELECT COUNT(*) FROM charges WHERE unit_id = $1 AND status = 'paid' AND paid_at > now() - make_interval(days => $2::int))::int AS paid`,
            [unitId, windowDays],
          ),
        );
        const hours = decide(s);
        if (!(hours > 0)) return false;
        await t.query("INSERT INTO unit_flags (unit_id, ends_at) VALUES ($1, now() + make_interval(hours => $2::int))", [unitId, hours]);
        return true;
      }),

    /** Unidades DISTINTAS de ese dueño con alguna suspensión automática en los últimos `days` días. */
    async flaggedUnitsOfOwner(ownerId, days) {
      const r = first(
        await db.query(
          `SELECT COUNT(DISTINCT f.unit_id)::int AS n FROM unit_flags f JOIN units u ON u.id = f.unit_id
            WHERE u.owner_id = $1 AND f.created_at > now() - make_interval(days => $2::int)`,
          [ownerId, days],
        ),
      );
      return r.n;
    },
  };
}
