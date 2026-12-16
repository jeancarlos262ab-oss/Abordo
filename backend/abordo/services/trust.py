import math

from ..errors import AppError, not_found


class TrustService:
    """Anti-suplantación de ruta. No existe una fuente pública que diga "esta persona es la concesionaria de la Ruta 52", así
    que el control es el que SÍ se puede automatizar: quien pagó en la unidad (y por eso la tiene enfrente) puede reportarla;
    suficientes reportes la suspenden sola; si se repite, se suspende al dueño y se bloquea su llave de pey."""

    def __init__(self, charges, units, settings, trust, config):
        self.charges, self.units, self.settings, self.trust, self.t = charges, units, settings, trust, config.trust

    def needed(self, paid: int) -> int:
        """Reportes distintos necesarios: un mínimo fijo y, si la unidad tiene mucho movimiento, una fracción de sus pagos."""
        return max(self.t.min_reports, math.ceil(self.t.report_ratio * paid))

    def report(self, charge_id: str, reason: str):
        c = self.charges.find_by_id(charge_id)
        if not c:
            raise not_found("No encontramos ese cobro.")
        if c["status"] != "paid":
            raise AppError(409, "not_paid", "Solo puedes reportar una unidad en la que ya pagaste.")
        if c["mode"] == "demo" and not self.charges.demo_in_trust:
            return  # un pago de demo no prueba que el pasajero estuvo en la unidad: no suspende unidades reales
        reporter = f"p:{c['passengerId']}" if c["passengerId"] else f"c:{c['id']}"
        if not self.trust.add_report(c["unitId"], c["id"], reporter, reason):
            return  # mismo cobro reportado dos veces: cuenta una sola
        flagged = self.trust.evaluate(c["unitId"], self.t.window_days,
                                      lambda s: self.t.suspend_hours if s["reporters"] >= self.needed(s["paid"]) else 0)
        if not flagged:
            return
        unit = self.units.find_by_id(c["unitId"])
        if self.trust.flagged_units_of_owner(unit["ownerId"], self.t.owner_window_days) >= self.t.owner_unit_limit:
            self.settings.suspend(unit["ownerId"], "reports")  # reincidencia: la cuenta deja de cobrar y su llave se bloquea
