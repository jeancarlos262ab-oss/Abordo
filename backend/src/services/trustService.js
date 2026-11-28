import { AppError, notFound } from "../lib/errors.js";

/**
 * Anti-suplantación de ruta. No existe una fuente pública que diga "esta persona es la concesionaria de la Ruta 52",
 * así que el control es el que SÍ se puede automatizar: quien pagó en la unidad (y por eso la tiene enfrente) puede
 * reportarla; suficientes reportes la suspenden sola; si se repite, se suspende al dueño y se bloquea su CLABE.
 */
export function trustService({ charges, units, settings, trust, config }) {
  const t = config.trust;

  /** Cuántos reportes distintos hacen falta: un mínimo fijo y, si la unidad tiene mucho movimiento, una fracción de sus pagos. */
  const needed = (paid) => Math.max(t.minReports, Math.ceil(t.reportRatio * paid));

  return {
    needed,

    async report(chargeId, { reason }) {
      const c = await charges.findById(chargeId);
      if (!c) throw notFound("No encontramos ese cobro.");
      if (c.status !== "paid") throw new AppError(409, "not_paid", "Solo puedes reportar una unidad en la que ya pagaste.");

      const reporter = c.passengerId ? `p:${c.passengerId}` : `c:${c.id}`;
      const added = await trust.addReport({ unitId: c.unitId, chargeId: c.id, reporter, reason });
      if (!added) return; // mismo cobro reportado dos veces: se cuenta una sola

      const flagged = await trust.lockedEvaluate(c.unitId, t.windowDays, ({ reporters, paid }) => (reporters >= needed(paid) ? t.suspendHours : 0));
      if (!flagged) return;

      const unit = await units.findById(c.unitId);
      if ((await trust.flaggedUnitsOfOwner(unit.ownerId, t.ownerWindowDays)) >= t.ownerUnitLimit) {
        await settings.suspend(unit.ownerId, "reports"); // reincidencia: la cuenta deja de cobrar y la CLABE se bloquea
      }
    },
  };
}
