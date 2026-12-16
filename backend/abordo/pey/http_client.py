"""Cliente del API real de pey (CoDi): https://api.pey.mx · referencia: https://docs.pey.mx

  Cobro con QR    POST /codi/qr   → 201 { id, qrString }                  (sin celular del pagador)
  Cobro con push  POST /codi/pn   → 200 { transactionId, codiId }         (con celular de 10 dígitos)
  Estado QR       GET  /transaction/codi/qr/{id}  → { items: [{ status, amount, … }], nextToken }
  Estado push     GET  /transaction/{transactionId} → { status, amount, … }
  Llave válida    GET  /transaction/api-key

Reglas de pey que respeta (están en su documentación):
 - `amount` va en PESOS, no en centavos. `expiration` es 0 o ≥ 360 s.
 - No hay sandbox: todo cobro en `live` es dinero real.
 - No hay cancelación de QR/push ni idempotencia documentada → la creación NUNCA se reintenta sola.
 - Los estados son solo PENDING | PAID: el vencimiento es local.
Cada llamada usa las credenciales del dueño (llegan por parámetro; nunca son globales). `credentials["apiKey"]` es el Bearer;
`apiSecret` NO se envía a pey: es el secreto `whsec_…` del webhook del dueño.
El `pey_ref` guardado lleva el tipo de cobro: `qr:<id>` o `pn:<transactionId>`.
"""
import json
import logging
import math
import re
import urllib.error
import urllib.parse
import urllib.request

from .. import clock
from ..errors import AppError
from .standard_webhooks import verify_standard_webhook

log = logging.getLogger("abordo")

MIN_EXPIRATION_S = 360
MAX_CONCEPT = 40  # Banxico limita el concepto de CoDi a 40 caracteres


def cents_to_pesos(cents) -> float:
    return round(cents) / 100


def normalize_mx_phone(raw) -> str | None:
    d = re.sub(r"\D", "", str(raw or ""))
    if len(d) == 10:
        return d
    if len(d) == 12 and d.startswith("52"):
        return d[2:]
    if len(d) == 13 and d.startswith("521"):
        return d[3:]
    return None


def _clean_concept(s) -> str | None:
    return re.sub(r"\s+", " ", str(s or "")).strip()[:MAX_CONCEPT] or None


def _same_amount(item: dict, amount_cents) -> bool:
    if amount_cents is None:
        return True
    base = (item.get("amountBreakdown") or {}).get("base")
    pesos = base if base is not None else item.get("amount")
    try:
        x = float(pesos)
    except (TypeError, ValueError):
        return False
    return math.isfinite(x) and math.floor(x * 100 + 0.5) == amount_cents and (item.get("currency") or "MXN") == "MXN"


def _urllib_transport(method, url, headers, body, timeout):
    req = urllib.request.Request(url, data=body, method=method, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:  # noqa: S310 (URL fija de configuración)
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()


def _json(raw: bytes):
    try:
        return json.loads(raw.decode()) if raw else None
    except (ValueError, UnicodeDecodeError):
        return None


class HttpPeyClient:
    # pey sí dice la verdad sobre cuándo se pagó algo: un cobro vencido para nosotros puede seguir siendo pagable.
    reconciles_expired = True

    def __init__(self, base_url="https://api.pey.mx", webhook_secrets=(), transport=None, timeout_s=10):
        self.base_url, self.webhook_secrets = base_url, list(webhook_secrets)
        self.transport, self.timeout_s = transport or _urllib_transport, timeout_s

    def _send(self, method, path, credentials, body=None):
        if not (credentials or {}).get("apiKey"):
            raise AppError(409, "pey_credentials", "Falta la llave de pey de esta cuenta.")
        headers = {"accept": "application/json", "content-type": "application/json", "authorization": f"Bearer {credentials['apiKey']}"}
        try:
            status, raw = self.transport(method, f"{self.base_url}{path}", headers, json.dumps(body).encode() if body is not None else None, self.timeout_s)
        except (urllib.error.URLError, TimeoutError, OSError):
            raise AppError(502, "pey_unreachable", "No pudimos comunicarnos con CoDi. Intenta de nuevo en un momento.") from None
        return status, _json(raw)

    @staticmethod
    def _fail(status, body, fallback) -> AppError:
        """Traduce un error de pey a un AppError con mensaje para el usuario. Nunca filtra el cuerpo de pey."""
        typ = ((body or {}).get("error") or {}).get("type") if isinstance(body, dict) else None
        if status == 503 or typ in ("SERVICE_UNAVAILABLE", "FLAGS_UNAVAILABLE"):
            err = AppError(503, "pey_maintenance", "CoDi está en mantenimiento. Intenta de nuevo en unos minutos.")
        elif typ == "INVALID_STATE":
            err = AppError(409, "codi_not_enabled", "Esta unidad todavía no puede recibir pagos con CoDi.")
        elif typ == "PEY_CONSISTENCY_ERROR":
            err = AppError(409, "pey_no_account", "Esta unidad todavía no puede recibir pagos con CoDi.")
        elif status in (401, 403):
            err = AppError(409, "pey_credentials", "pey rechazó las llaves de esta cuenta.")
        else:
            err = AppError(502, "pey_error", fallback)
        err.pey_status, err.pey_type = status, typ  # para registros; no se serializa al cliente
        log.warning("pey rechazó la petición: http=%s type=%s → %s", status, typ, err.code)  # sin cuerpo ni llaves
        return err

    def verify_account(self, credentials, clabe=None):
        """¿La llave es válida? pey no expone el titular ni la CLABE ligada a una llave: solo se confirma que funciona.
        Si pey no responde LANZA (el servicio lo trata como "reintentar luego", no como rechazo)."""
        status, body = self._send("GET", "/transaction/api-key", credentials)
        if status in (400, 401, 403):
            return {"valid": False, "reason": "invalid_credentials"}
        if not 200 <= status < 300:
            raise self._fail(status, body, "CoDi no pudo validar la cuenta. Intenta de nuevo.")
        return {"valid": True, "holderName": None}

    def check_codi(self, credentials):
        """¿Esta llave ya puede crear cobros CoDi? pey NO tiene un endpoint de estado: `GET /bank-account/{id}` pide un id que no
        guardamos y `/transaction/api-key` solo lista transacciones. La única señal fiable es intentar crear un QR de $1: si la llave
        no tiene CoDi pey responde 400 (`INVALID_STATE` / `PEY_CONSISTENCY_ERROR`) y NO crea nada; si sí, queda un QR sin pagar que
        vence solo (inofensivo). Solo se llama cuando el dueño lo pide. Devuelve {"ready": bool, "reason"?}; si pey no responde LANZA."""
        status, body = self._send("POST", "/codi/qr", credentials, {"amount": 1.0, "expiration": MIN_EXPIRATION_S, "concept": "Prueba ABORDO",
                                                                    "metadata": {"probe": True}})
        if 200 <= status < 300:
            return {"ready": True}
        err = self._fail(status, body, "CoDi no pudo comprobar la cuenta.")
        reasons = {"codi_not_enabled": "codi_not_enabled", "pey_no_account": "no_bank_account", "pey_credentials": "invalid_credentials"}
        if err.code in reasons:
            return {"ready": False, "reason": reasons[err.code]}
        raise err

    def create_charge(self, credentials, amount_cents, concept, reference, payer_phone=None, expires_at=None, **_):
        expiration = max(MIN_EXPIRATION_S, math.ceil((clock.parse_iso(expires_at) - clock.now()).total_seconds()))
        common = {"amount": cents_to_pesos(amount_cents), "expiration": expiration, "metadata": {"chargeId": reference}}
        if (c := _clean_concept(concept)):
            common["concept"] = c
        phone = normalize_mx_phone(payer_phone)
        if phone:
            status, r = self._send("POST", "/codi/pn", credentials, {**common, "phoneNumber": phone})
            if not 200 <= status < 300:
                raise self._fail(status, r, "CoDi no pudo enviar el cobro a tu celular. Intenta de nuevo.")
            if not (r or {}).get("transactionId"):
                raise AppError(502, "pey_error", "CoDi respondió algo inesperado. Intenta de nuevo.")
            return {"peyRef": f"pn:{r['transactionId']}", "qrPayload": None, "payLink": None}
        status, r = self._send("POST", "/codi/qr", credentials, common)
        if not 200 <= status < 300:
            raise self._fail(status, r, "CoDi no pudo generar el cobro. Intenta de nuevo.")
        if not (r or {}).get("id") or not r.get("qrString"):
            raise AppError(502, "pey_error", "CoDi respondió algo inesperado. Intenta de nuevo.")
        return {"peyRef": f"qr:{r['id']}", "qrPayload": str(r["qrString"]), "payLink": None}

    def get_charge(self, credentials, pey_ref, amount_cents=None):
        """"Pagado" solo si pey lo confirma Y el monto coincide. Un 404 no prueba que no se pagó: se queda en pending."""
        kind, _, ident = str(pey_ref).partition(":")
        if kind == "qr":
            status, body = self._send("GET", f"/transaction/codi/qr/{urllib.parse.quote(ident, safe='')}", credentials)
            if status == 404:
                return {"status": "pending"}
            if not 200 <= status < 300:
                raise self._fail(status, body, "CoDi no pudo consultar el cobro.")
            items = (body or {}).get("items") or []
            return {"status": "paid" if any(i.get("status") == "PAID" and _same_amount(i, amount_cents) for i in items) else "pending"}
        if kind == "pn":
            status, body = self._send("GET", f"/transaction/{urllib.parse.quote(ident, safe='')}", credentials)
            if status == 404:
                return {"status": "pending"}
            if not 200 <= status < 300:
                raise self._fail(status, body, "CoDi no pudo consultar el cobro.")
            return {"status": "paid" if (body or {}).get("status") == "PAID" and _same_amount(body, amount_cents) else "pending"}
        raise AppError(502, "pey_error", "Referencia de cobro desconocida.")

    def parse_webhook(self, raw_body: bytes, headers: dict, extra_secrets=()):
        """Verifica la firma y devuelve un evento normalizado (401 si no es auténtico). La forma del cuerpo no está
        especificada por pey, así que se lee con tolerancia y NUNCA se confía en ella para dar algo por pagado."""
        info = verify_standard_webhook(raw_body, headers, [*extra_secrets, *self.webhook_secrets])
        try:
            evt = json.loads(raw_body.decode())
        except (ValueError, UnicodeDecodeError):
            raise AppError(400, "bad_request", "Cuerpo inválido.") from None
        evt = evt if isinstance(evt, dict) else {}
        typ = str(evt.get("type") or evt.get("event") or "")
        d = evt.get("data") or evt.get("payload") or evt
        d = d if isinstance(d, dict) else {}
        meta = d.get("metadata") or {}
        meta = (meta.get("externalMetadata") if isinstance(meta, dict) and meta.get("externalMetadata") else meta) or {}
        cid = meta.get("chargeId") if isinstance(meta, dict) else None
        refs = [f"qr:{d['codiQrId']}" if d.get("codiQrId") else None, f"qr:{d['qrId']}" if d.get("qrId") else None,
                f"pn:{d['transactionId']}" if d.get("transactionId") else None]
        return {"eventId": info["id"], "type": typ, "status": "paid" if typ.endswith("payment_received") else None,
                "chargeId": cid if isinstance(cid, str) else None, "refs": [r for r in refs if r]}
