"""Secretos y cifrado.

  - La clave maestra vive en Secrets Manager (la genera CDK). De ella se DERIVAN las claves de JWT y de la huella de
    las llaves de pey, así que hay un solo secreto que proteger y rotar.
  - Las credenciales de pey de cada dueño se cifran con una clave de KMS (no con una clave estática en el código),
    atando el cifrado al dueño con `EncryptionContext`: un texto cifrado copiado a otra cuenta no se puede descifrar.
"""
import base64
import hashlib
import hmac
import json
import time
from dataclasses import dataclass, field

import boto3

from .config import Config


@dataclass(frozen=True)
class PlatformSecrets:
    master_key: str
    pey_webhook_secrets: list[str] = field(default_factory=list)

    def derive(self, label: str) -> bytes:
        return hmac.new(self.master_key.encode(), label.encode(), hashlib.sha256).digest()

    @property
    def jwt_key(self) -> bytes:
        return self.derive("jwt-v1")

    @property
    def fingerprint_key(self) -> bytes:
        return self.derive("pey-key-fingerprint-v1")


def load_platform_secrets(config: Config, client=None) -> PlatformSecrets:
    if not config.secret_arn:
        if config.is_prod:
            raise RuntimeError("Falta SECRET_ARN.")
        return PlatformSecrets(config.dev_master_key)
    sm = client or boto3.client("secretsmanager")
    data = json.loads(sm.get_secret_value(SecretId=config.secret_arn)["SecretString"])
    hooks = [x.strip() for x in str(data.get("peyWebhookSecret", "")).split(",") if x.strip()]
    return PlatformSecrets(data["masterKey"], hooks)


def hmac_hex(key: bytes, payload: str) -> str:
    return hmac.new(key, payload.encode(), hashlib.sha256).hexdigest()


class Vault:
    """Cifra/descifra con KMS. Los descifrados se guardan en memoria unos minutos (por contenedor Lambda) para no
    llamar a KMS en cada consulta de estado de un cobro (la app consulta cada 2 s)."""

    def __init__(self, kms, key_id: str, cache_s: float = 300):
        self.kms, self.key_id, self.cache_s = kms, key_id, cache_s
        self._cache: dict[tuple[str, int], tuple[float, str]] = {}

    @staticmethod
    def _ctx(owner_id: int) -> dict:
        return {"purpose": "pey-credentials", "ownerId": str(owner_id)}

    def encrypt(self, plain: str, owner_id: int) -> str:
        r = self.kms.encrypt(KeyId=self.key_id, Plaintext=plain.encode(), EncryptionContext=self._ctx(owner_id))
        return base64.b64encode(r["CiphertextBlob"]).decode()

    def decrypt(self, token: str, owner_id: int) -> str:
        hit = self._cache.get((token, owner_id))
        if hit and hit[0] > time.monotonic():
            return hit[1]
        r = self.kms.decrypt(CiphertextBlob=base64.b64decode(token), KeyId=self.key_id, EncryptionContext=self._ctx(owner_id))
        plain = r["Plaintext"].decode()
        if self.cache_s > 0:
            self._cache[(token, owner_id)] = (time.monotonic() + self.cache_s, plain)
        return plain
