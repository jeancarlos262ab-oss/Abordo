"""Límite de peticiones por ventana fija, guardado en DynamoDB (con TTL). En Lambda no
hay memoria compartida entre instancias, así que el contador tiene que vivir en la base."""
from . import clock
from .config import Config
from .db import Table
from .errors import AppError


def hit(db: Table, config: Config, bucket: str, key: str, limit: int, window_s: int) -> None:
    if not config.rate_limits:
        return
    window = int(clock.now().timestamp() // window_s)
    item = db.update(f"RL#{bucket}#{key}#{window}", "RL", "ADD n :one SET #t = :ttl",
                     names={"#t": "ttl"}, values={":one": 1, ":ttl": (window + 2) * window_s})
    if item["n"] > limit:
        retry = (window + 1) * window_s - int(clock.now().timestamp())
        raise AppError(429, "rate_limited", "Demasiados intentos. Espera un momento e intenta de nuevo.", headers={"retry-after": str(max(retry, 1))})


def _failure_key(bucket: str, key: str, window: int) -> str:
    return f"RL#{bucket}#{key}#{window}"


def check_failures(db: Table, config: Config, bucket: str, key: str, limit: int, window_s: int) -> None:
    """Rechaza la petición si `key` ya acumuló `limit` fallos en la ventana actual. No cuenta la petición misma: así un
    atacante no puede dejar fuera a alguien más que con intentos que de verdad fallan, y un acierto no gasta cupo."""
    if not config.rate_limits:
        return
    window = int(clock.now().timestamp() // window_s)
    item = db.get(_failure_key(bucket, key, window), "RL")
    if item and item["n"] >= limit:
        retry = (window + 1) * window_s - int(clock.now().timestamp())
        raise AppError(429, "rate_limited", "Demasiados intentos fallidos. Espera unos minutos e intenta de nuevo.",
                       headers={"retry-after": str(max(retry, 1))})


def record_failure(db: Table, config: Config, bucket: str, key: str, window_s: int) -> None:
    if not config.rate_limits:
        return
    window = int(clock.now().timestamp() // window_s)
    db.update(_failure_key(bucket, key, window), "RL", "ADD n :one SET #t = :ttl",
              names={"#t": "ttl"}, values={":one": 1, ":ttl": (window + 2) * window_s})
