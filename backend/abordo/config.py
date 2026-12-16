"""Configuración validada desde variables de entorno (las define el stack de CDK en cada Lambda)."""
import os
import re
from dataclasses import dataclass, field


@dataclass(frozen=True)
class PeyConfig:
    mode: str = "mock"  # mock (solo demo) | live (solo dinero real) | both (la app elige por petición; sin elegir = demo)
    base_url: str = "https://api.pey.mx"
    holder_check: str = "required"  # required | skip
    mock_pay_delay_s: float = 6


@dataclass(frozen=True)
class TrustConfig:
    min_reports: int = 3
    report_ratio: float = 0.1
    window_days: int = 14
    suspend_hours: int = 48
    owner_unit_limit: int = 2
    owner_window_days: int = 30
    new_owner_max_units: int = 3
    new_owner_days: int = 14


@dataclass(frozen=True)
class Config:
    table_name: str = "abordo-test"
    is_prod: bool = False
    public_base_url: str = "https://abordo.example.mx"
    jwt_expires_s: int = 7 * 86400
    secret_arn: str = ""  # Secrets Manager: { masterKey, peyWebhookSecret }
    dev_master_key: str = "dev-master-key-solo-para-desarrollo-y-pruebas-0123456789"
    kms_key_id: str = ""
    pey: PeyConfig = field(default_factory=PeyConfig)
    trust: TrustConfig = field(default_factory=TrustConfig)
    charge_ttl_s: int = 360
    default_fare_cents: int = 1200
    bcrypt_rounds: int = 4
    rate_limits: bool = False
    public_routes_cache_s: float = 0


_DUR = {"s": 1, "m": 60, "h": 3600, "d": 86400}


def _duration_s(text: str) -> int:
    m = re.fullmatch(r"(\d+)([smhd])", text.strip())
    if not m:
        raise ValueError(f"JWT_EXPIRES_IN inválido: {text!r} (usa p. ej. 7d, 12h)")
    return int(m[1]) * _DUR[m[2]]


def load_config(env=os.environ) -> Config:
    g = env.get
    prod = g("STAGE", "dev") == "prod"
    pey = PeyConfig(
        mode=g("PEY_MODE", "mock"),
        base_url=g("PEY_API_BASE_URL", "https://api.pey.mx").rstrip("/"),
        holder_check=g("PEY_HOLDER_CHECK", "required"),
        mock_pay_delay_s=float(g("PEY_MOCK_PAY_DELAY_SECONDS", "6")),
    )
    if pey.mode not in ("mock", "live", "both"):
        raise ValueError("PEY_MODE debe ser mock, live o both.")
    if pey.holder_check not in ("required", "skip"):
        raise ValueError("PEY_HOLDER_CHECK debe ser required o skip.")
    ttl = int(g("CHARGE_TTL_SECONDS", "360"))
    if pey.mode in ("live", "both") and ttl < 360:
        raise ValueError("Con PEY_MODE=live o both, CHARGE_TTL_SECONDS debe ser al menos 360: es la vigencia mínima que acepta pey.")
    trust = TrustConfig(
        min_reports=int(g("TRUST_MIN_REPORTS", "3")),
        report_ratio=float(g("TRUST_REPORT_RATIO", "0.1")),
        window_days=int(g("TRUST_WINDOW_DAYS", "14")),
        suspend_hours=int(g("TRUST_SUSPEND_HOURS", "48")),
        owner_unit_limit=int(g("TRUST_OWNER_UNIT_LIMIT", "2")),
        owner_window_days=int(g("TRUST_OWNER_WINDOW_DAYS", "30")),
        new_owner_max_units=int(g("NEW_OWNER_MAX_UNITS", "3")),
        new_owner_days=int(g("NEW_OWNER_DAYS", "14")),
    )
    cfg = Config(
        table_name=g("TABLE_NAME", "abordo-test"),
        is_prod=prod,
        public_base_url=g("PUBLIC_BASE_URL", "https://abordo.example.mx").rstrip("/"),
        jwt_expires_s=_duration_s(g("JWT_EXPIRES_IN", "7d")),
        secret_arn=g("SECRET_ARN", ""),
        kms_key_id=g("KMS_KEY_ID", ""),
        pey=pey,
        trust=trust,
        charge_ttl_s=ttl,
        default_fare_cents=int(g("DEFAULT_FARE_CENTS", "1200")),
        bcrypt_rounds=int(g("BCRYPT_ROUNDS", "12" if prod else "4")),
        rate_limits=g("RATE_LIMITS", "on" if prod else "off") == "on",
        public_routes_cache_s=float(g("PUBLIC_ROUTES_CACHE_SECONDS", "30" if prod else "0")),
    )
    if prod and not (cfg.secret_arn and cfg.kms_key_id):
        raise ValueError("En producción SECRET_ARN y KMS_KEY_ID son obligatorios.")
    return cfg


MODES = ("demo", "live")
MODE_HEADER = "x-abordo-mode"


def resolve_mode(config: Config, requested) -> str:
    """Modo de ESTA petición: "demo" (sin dinero) o "live" (dinero real con pey).

    El servidor manda: con PEY_MODE=mock todo es demo y con PEY_MODE=live todo es real. Solo con PEY_MODE=both elige la app
    (cabecera `x-abordo-mode`) y, sin cabecera, es demo: jamás se mueve dinero real sin pedirlo. Si la app pide un modo
    que el servidor no ofrece se rechaza, para que nunca crea estar en demo mientras se cobra de verdad."""
    from .errors import AppError, bad_request  # import tardío: errors no depende de config
    req = str(requested or "").strip().lower() or None
    if req not in (None, *MODES):
        raise bad_request("Modo inválido. Usa demo o live.")
    m = config.pey.mode
    if m == "mock":
        if req == "live":
            raise AppError(409, "live_unavailable", "El modo de dinero real no está habilitado en este servidor.")
        return "demo"
    if m == "live":
        if req == "demo":
            raise AppError(409, "demo_unavailable", "Este servidor solo opera con dinero real.")
        return "live"
    return req or "demo"
