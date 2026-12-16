"""Adaptador entre API Gateway (HTTP API, payload v2) y los handlers. Se encarga de enrutar, límite de
cuerpo, JSON, autenticación por rol, cabeceras de seguridad y respuesta de errores con un formato único."""
import base64
import json
import logging
import re
from dataclasses import dataclass, field

from .config import MODE_HEADER, resolve_mode
from .errors import AppError, forbidden, unauthorized

log = logging.getLogger("abordo")
log.setLevel(logging.INFO)

SECURITY_HEADERS = {"x-content-type-options": "nosniff", "strict-transport-security": "max-age=15552000; includeSubDomains",
                    "cross-origin-resource-policy": "same-origin"}


@dataclass
class Request:
    method: str
    path: str
    headers: dict
    raw_body: bytes = b""
    query: dict = field(default_factory=dict)
    params: dict = field(default_factory=dict)
    source_ip: str = "unknown"
    user: dict | None = None

    def json(self):
        if not self.raw_body:
            return {}
        try:
            return json.loads(self.raw_body.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            raise AppError(400, "bad_json", "El cuerpo de la petición no es JSON válido.") from None

    def mode(self, config) -> str:
        """"demo" o "live" para esta petición (ver `config.resolve_mode`)."""
        return resolve_mode(config, self.headers.get(MODE_HEADER))

    @property
    def bearer(self) -> str | None:
        m = re.fullmatch(r"Bearer (.+)", self.headers.get("authorization", ""))
        return m[1] if m else None


@dataclass
class Response:
    status: int = 200
    body: object = None
    headers: dict = field(default_factory=dict)


def ok(body, no_store=False):
    return Response(200, body, {"cache-control": "no-store"} if no_store else {})


def created(body):
    return Response(201, body)


def no_content():
    return Response(204)


def authenticate(req: Request, ctx, role: str | None = None) -> dict:
    """Exige un token válido (y, si se pide, un rol) y deja el usuario en req.user."""
    user = ctx.auth.verify_token(req.bearer) if req.bearer else None
    if not user:
        raise unauthorized("Tu sesión terminó. Inicia sesión otra vez.")
    if role and user["role"] != role:
        raise forbidden()
    req.user = user
    return user


def optional_authenticate(req: Request, ctx) -> dict | None:
    """Con token válido la petición sigue como ese usuario; sin token, o con uno vencido, como anónima."""
    user = ctx.auth.verify_token(req.bearer) if req.bearer else None
    req.user = user
    return user


class Router:
    def __init__(self, role: str | None = None):
        self.role, self.routes = role, []

    def route(self, method: str, pattern: str, body_limit: int = 50_000, auth: str | None = "default"):
        """`auth`: 'default' = exige el rol del router; None = pública; otro texto = ese rol."""
        rx = re.compile("^" + re.sub(r"\{(\w+)\}", r"(?P<\1>[^/]+)", pattern) + "$")

        def deco(fn):
            self.routes.append((method, rx, fn, body_limit, self.role if auth == "default" else auth))
            return fn
        return deco

    def dispatch(self, req: Request, ctx) -> Response:
        for method, rx, fn, limit, role in self.routes:
            m = rx.match(req.path)
            if m and method == req.method:
                if len(req.raw_body) > limit:
                    raise AppError(413, "payload_too_large", "La petición es demasiado grande.")
                req.params = m.groupdict()
                if role:
                    authenticate(req, ctx, None if role == "any" else role)
                return fn(req, ctx)
        raise AppError(404, "not_found", "Ruta no encontrada.")


def _parse_event(event: dict) -> Request:
    body = event.get("body") or ""
    raw = base64.b64decode(body) if event.get("isBase64Encoded") else body.encode("utf-8")
    http = event.get("requestContext", {}).get("http", {})
    return Request(method=http.get("method", event.get("httpMethod", "GET")).upper(), path=event.get("rawPath", event.get("path", "/")),
                   headers={k.lower(): v for k, v in (event.get("headers") or {}).items()}, raw_body=raw,
                   query=event.get("queryStringParameters") or {}, source_ip=http.get("sourceIp", "unknown"))


def _render(res: Response) -> dict:
    headers = {**SECURITY_HEADERS, **res.headers}
    out = {"statusCode": res.status, "headers": headers}
    if res.body is not None and res.status != 204:
        headers["content-type"] = "application/json; charset=utf-8"
        out["body"] = json.dumps(res.body, ensure_ascii=False, separators=(",", ":"))
    return out


def make_handler(router: Router, ctx_factory):
    def handler(event, _context=None):
        try:
            return _render(router.dispatch(_parse_event(event), ctx_factory()))
        except AppError as e:
            body = {"error": {"code": e.code, "message": e.message, **({"details": e.details} if e.details else {})}}
            return _render(Response(e.status, body, e.headers))
        except Exception:  # noqa: BLE001
            log.exception("Error no controlado")
            return _render(Response(500, {"error": {"code": "internal", "message": "Algo salió mal de nuestro lado. Intenta de nuevo."}}))
    return handler
