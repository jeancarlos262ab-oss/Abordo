import { first, iso } from "./_util.js";

const toSettings = (r) => ({
  ownerId: r.owner_id,
  businessName: r.business_name,
  clabe: r.clabe,
  peyKeyEnc: r.pey_api_key_enc,
  peySecretEnc: r.pey_secret_enc,
  peyKeyHint: r.pey_key_hint,
  credRev: r.cred_rev,
  verifiedAt: iso(r.verified_at),
  verifiedHolder: r.verified_holder,
  verificationReason: r.verification_reason,
  suspendedAt: iso(r.suspended_at),
  firstVerifiedAt: iso(r.first_verified_at),
  assignmentMode: r.assignment_mode ?? "driver_choice",
});
const empty = (ownerId) =>
  toSettings({ owner_id: ownerId, business_name: "", clabe: "", pey_api_key_enc: null, pey_secret_enc: null, pey_key_hint: "", cred_rev: 0, verified_at: null, verified_holder: null, verification_reason: null, suspended_at: null, first_verified_at: null, assignment_mode: "driver_choice" });

export function settingsRepo(db) {
  return {
    /** Solo lectura: un dueño sin configuración devuelve valores vacíos (ya no se escribe en cada consulta). */
    async get(ownerId) {
      const r = first(await db.query("SELECT * FROM owner_settings WHERE owner_id = $1", [ownerId]));
      return r ? toSettings(r) : empty(ownerId);
    },

    /**
     * Guarda los campos que lleguen. Si cambia la CLABE o las llaves, la verificación se pierde en la misma
     * operación (el dueño deja de poder cobrar hasta que pey valide los datos nuevos): así no se puede verificar
     * con unas llaves y luego redirigir el dinero a otra cuenta.
     */
    save: (ownerId, { businessName, clabe, peyKeyEnc, peySecretEnc, peyKeyHint }) =>
      db.tx(async (t) => {
        await t.query("INSERT INTO owner_settings (owner_id) VALUES ($1) ON CONFLICT (owner_id) DO NOTHING", [ownerId]);
        const current = toSettings(first(await t.query("SELECT * FROM owner_settings WHERE owner_id = $1 FOR UPDATE", [ownerId])));
        const changed = (clabe != null && clabe !== current.clabe) || peyKeyEnc != null || peySecretEnc != null;
        const { rows } = await t.query(
          `UPDATE owner_settings SET
             business_name       = COALESCE($1, business_name),
             clabe               = COALESCE($2, clabe),
             pey_api_key_enc     = COALESCE($3, pey_api_key_enc),
             pey_secret_enc      = COALESCE($4, pey_secret_enc),
             pey_key_hint        = COALESCE($5, pey_key_hint),
             cred_rev            = cred_rev + CASE WHEN $7::boolean THEN 1 ELSE 0 END,
             verified_at         = CASE WHEN $7::boolean THEN NULL ELSE verified_at END,
             verified_holder     = CASE WHEN $7::boolean THEN NULL ELSE verified_holder END,
             verification_reason = CASE WHEN $7::boolean THEN NULL ELSE verification_reason END
           WHERE owner_id = $6
           RETURNING *`,
          [businessName ?? null, clabe ?? null, peyKeyEnc ?? null, peySecretEnc ?? null, peyKeyHint ?? null, ownerId, changed],
        );
        return toSettings(rows[0]);
      }),

    /**
     * Anota el resultado de una verificación, pero solo si los datos siguen siendo los que se revisaron
     * (`credRev`): si el dueño los cambió mientras pey respondía, el resultado ya no vale y se descarta.
     * Puede lanzar la violación de `uq_verified_clabe` (otra cuenta ya verificó esa CLABE).
     */
    async recordVerification(ownerId, credRev, { ok, holder = null, reason = null }) {
      const r = first(
        await db.query(
          `UPDATE owner_settings SET
             verified_at             = CASE WHEN $3::boolean THEN now() ELSE NULL END,
             first_verified_at       = CASE WHEN $3::boolean THEN COALESCE(first_verified_at, now()) ELSE first_verified_at END,
             verified_holder         = $4,
             verification_reason     = $5,
             verification_checked_at = now()
           WHERE owner_id = $1 AND cred_rev = $2
           RETURNING *`,
          [ownerId, credRev, ok, ok ? holder : null, ok ? null : reason],
        ),
      );
      return r && toSettings(r);
    },

    /** Quién escoge la unidad del turno: 'driver_choice' o 'owner_assigns'. No toca la verificación de cobro. */
    async setAssignmentMode(ownerId, mode) {
      const { rows } = await db.query(
        `INSERT INTO owner_settings (owner_id, assignment_mode) VALUES ($1, $2)
         ON CONFLICT (owner_id) DO UPDATE SET assignment_mode = EXCLUDED.assignment_mode RETURNING *`,
        [ownerId, mode],
      );
      return toSettings(rows[0]);
    },

    isClabeBlocked: async (clabe) => !!first(await db.query("SELECT 1 FROM blocked_clabes WHERE clabe = $1", [clabe])),

    /** Suspende al dueño: pierde la verificación y su CLABE queda bloqueada para cualquier otra cuenta. */
    suspend: (ownerId, reason) =>
      db.tx(async (t) => {
        const r = first(
          await t.query(
            `UPDATE owner_settings SET suspended_at = COALESCE(suspended_at, now()), suspended_reason = $2, verified_at = NULL, verified_holder = NULL
             WHERE owner_id = $1 RETURNING clabe`,
            [ownerId, reason],
          ),
        );
        if (r?.clabe) await t.query("INSERT INTO blocked_clabes (clabe, reason) VALUES ($1, $2) ON CONFLICT (clabe) DO NOTHING", [r.clabe, reason]);
      }),

    /**
     * Dueños con datos completos que aún no se verifican: los que nunca se revisaron (p. ej. cuentas anteriores a
     * la verificación) y los que fallaron porque pey no respondió. Los rechazados de verdad NO se reintentan solos:
     * esperan a que el dueño corrija algo, para no golpear a pey con credenciales malas.
     */
    async listPendingVerification(limit) {
      const { rows } = await db.query(
        `SELECT owner_id FROM owner_settings
         WHERE verified_at IS NULL AND suspended_at IS NULL AND clabe <> '' AND pey_api_key_enc IS NOT NULL
           AND (verification_reason IS NULL OR verification_reason = 'pey_unavailable')
         ORDER BY verification_checked_at NULLS FIRST, owner_id
         LIMIT $1`,
        [limit],
      );
      return rows.map((r) => r.owner_id);
    },
  };
}
