from ..config import Config
from .http_client import HttpPeyClient
from .mock import MockPeyClient


def create_pey_client(config: Config, webhook_secrets=()):
    if config.pey.mode == "live":
        return HttpPeyClient(base_url=config.pey.base_url, webhook_secrets=webhook_secrets)
    return MockPeyClient(pay_delay_s=config.pey.mock_pay_delay_s)
