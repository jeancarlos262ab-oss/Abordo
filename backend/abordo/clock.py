"""Reloj único de la aplicación (se puede fijar en pruebas). Las fechas viajan como ISO-8601 UTC con milisegundos
y 'Z', así ordenan bien como texto (útil para las claves de DynamoDB)."""
from datetime import datetime, timedelta, timezone

_fixed: datetime | None = None


def now() -> datetime:
    return _fixed or datetime.now(timezone.utc)


def set_now(dt: datetime | None) -> None:  # solo para pruebas
    global _fixed
    _fixed = dt


def advance(**kw) -> None:  # solo para pruebas
    global _fixed
    _fixed = (_fixed or datetime.now(timezone.utc)) + timedelta(**kw)


def to_iso(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def now_iso() -> str:
    return to_iso(now())


def parse_iso(s: str) -> datetime:
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def epoch_ms(s: str | None = None) -> int:
    return int((parse_iso(s) if s else now()).timestamp() * 1000)


def plus(seconds: float = 0, **kw) -> str:
    return to_iso(now() + timedelta(seconds=seconds, **kw))
