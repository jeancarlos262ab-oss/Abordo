import secrets

from .. import clock


class MockPeyClient:
    """Simula el API de pey para desarrollo y demos: sin red y sin dinero real. El cobro se "paga" solo pasados
    `pay_delay_s` segundos. No guarda estado: la referencia lleva su fecha."""

    # El demo "paga" por tiempo transcurrido (no sabe cuándo pagó el pasajero), así que no reconcilia cobros ya vencidos.
    reconciles_expired = False

    def __init__(self, pay_delay_s: float, holder_name=None):
        self.pay_delay_ms = pay_delay_s * 1000
        self.holder_name = holder_name

    def verify_account(self, credentials, clabe=None):
        """Acepta cualquier llave salvo las que empiezan con `pey_bad` (sirven para probar el rechazo)."""
        if str(credentials.get("apiKey") or "").startswith("pey_bad"):
            return {"valid": False, "reason": "invalid_credentials"}
        return {"valid": True, "holderName": self.holder_name}

    def check_codi(self, credentials):
        """El demo no necesita CoDi: siempre listo."""
        return {"ready": True}

    def create_charge(self, credentials=None, amount_cents=0, concept="", **_):
        ref = f"mock_{clock.epoch_ms()}_{secrets.token_hex(4)}"
        from urllib.parse import quote
        return {"peyRef": ref, "qrPayload": f"codi-mock://cobro/{ref}?monto={amount_cents}&concepto={quote(concept)}", "payLink": None}

    def get_charge(self, credentials=None, pey_ref="", amount_cents=None):
        created = int(pey_ref.split("_")[1])
        return {"status": "paid" if clock.epoch_ms() - created >= self.pay_delay_ms else "pending"}

    def parse_webhook(self, raw_body: bytes, headers=None, extra_secrets=()):
        import json
        d = json.loads(raw_body.decode())
        return {"eventId": None, "type": "mock.payment", "status": d.get("status"), "chargeId": None,
                "refs": [d["peyRef"]] if d.get("peyRef") else []}
