"""Verificación de webhooks según Standard Webhooks (https://www.standardwebhooks.com), el esquema con el que firma pey.

  encabezados: webhook-id · webhook-timestamp (segundos Unix) · webhook-signature ("v1,<base64> v1,<base64>…")
  firmado:     `{id}.{timestamp}.{cuerpo CRUDO}` con HMAC-SHA256
  secreto:     "whsec_<base64>"; la llave HMAC son los bytes de ese base64
Se aceptan varios secretos (rotación) y varias firmas en el encabezado."""
import base64
import hashlib
import hmac
import time

from ..errors import AppError

WEBHOOK_TOLERANCE_SECONDS = 300


def _bad(msg="Firma inválida."):
    return AppError(401, "bad_signature", msg)


def _key_of(secret: str) -> bytes:
    s = str(secret)
    s = s[6:] if s.startswith("whsec_") else s
    return base64.b64decode(s + "=" * (-len(s) % 4))


def verify_standard_webhook(raw_body: bytes, headers: dict, secrets, tolerance_s=WEBHOOK_TOLERANCE_SECONDS, now_s=None) -> dict:
    """Devuelve {id, timestamp} si el evento es auténtico y reciente; si no, lanza AppError 401. `headers` en minúsculas."""
    wid, ts_raw, sig_header = headers.get("webhook-id"), headers.get("webhook-timestamp"), headers.get("webhook-signature")
    keys = [s for s in (secrets or []) if s]
    if not keys or not wid or not ts_raw or not sig_header:
        raise _bad()
    try:
        ts = int(ts_raw)
    except ValueError:
        raise _bad() from None
    if abs((now_s if now_s is not None else time.time()) - ts) > tolerance_s:  # anti-replay
        raise _bad("Evento fuera de tiempo.")
    signed = f"{wid}.{ts_raw}.".encode() + raw_body
    candidates = []
    for part in str(sig_header).split(" "):
        version, _, sig = part.partition(",")
        if version == "v1" and sig:
            try:
                candidates.append(base64.b64decode(sig + "=" * (-len(sig) % 4)))
            except ValueError:
                continue
    for secret in keys:
        try:
            expected = hmac.new(_key_of(secret), signed, hashlib.sha256).digest()
        except ValueError:
            continue
        if any(hmac.compare_digest(got, expected) for got in candidates):
            return {"id": wid, "timestamp": ts}
    raise _bad()


def sign_standard_webhook(secret: str, wid: str, body: str, timestamp: int | None = None) -> dict:
    """Firma un cuerpo como lo haría pey (para pruebas)."""
    ts = int(time.time()) if timestamp is None else timestamp
    sig = base64.b64encode(hmac.new(_key_of(secret), f"{wid}.{ts}.{body}".encode(), hashlib.sha256).digest()).decode()
    return {"webhook-id": wid, "webhook-timestamp": str(ts), "webhook-signature": f"v1,{sig}"}
