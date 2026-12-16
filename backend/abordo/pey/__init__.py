from ..config import Config
from ..errors import AppError
from .http_client import HttpPeyClient
from .mock import MockPeyClient


class PeyHub:
    """Un cliente de pey por modo: "demo" (simulado, sin dinero) y "live" (API real de pey). Cada cobro recuerda su modo y
    se consulta SIEMPRE con el cliente que lo creó; el modo de la petición solo decide con cuál se crea uno nuevo."""

    def __init__(self, clients: dict):
        self.clients = {m: c for m, c in clients.items() if c is not None}

    def get(self, mode: str):
        c = self.clients.get(mode)
        if c is None:
            raise AppError(409, f"{mode}_unavailable", "Ese modo de pago no está habilitado en este servidor.")
        return c

    def has(self, mode: str) -> bool:
        return mode in self.clients

    def parse_webhook(self, raw_body: bytes, headers=None, extra_secrets=()):
        """Los avisos firmados solo existen en el API real; sin él (servidor solo demo) se usa el simulado."""
        return (self.clients.get("live") or self.clients["demo"]).parse_webhook(raw_body, headers, extra_secrets)

    @classmethod
    def wrap(cls, client, config: Config):
        """Pruebas: un cliente suelto atiende los modos que el servidor ofrece."""
        m = config.pey.mode
        return cls({"demo": client if m in ("mock", "both") else None, "live": client if m in ("live", "both") else None})


def create_pey_client(config: Config, webhook_secrets=()) -> PeyHub:
    m = config.pey.mode
    return PeyHub({
        "demo": MockPeyClient(pay_delay_s=config.pey.mock_pay_delay_s) if m in ("mock", "both") else None,
        "live": HttpPeyClient(base_url=config.pey.base_url, webhook_secrets=webhook_secrets) if m in ("live", "both") else None,
    })
