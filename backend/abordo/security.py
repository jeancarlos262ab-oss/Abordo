"""Contraseñas (bcrypt) y sesiones (JWT HS256).

bcrypt solo mira los primeros 72 bytes y la librería de Python 5.x lanza error si se pasa de ahí, así que se truncan
aquí (el límite de la API son 100 caracteres)."""
import functools

import bcrypt
import jwt

from . import clock


def _pw(secret: str) -> bytes:
    return secret.encode("utf-8")[:72]


def hash_secret(secret: str, rounds: int) -> str:
    return bcrypt.hashpw(_pw(secret), bcrypt.gensalt(rounds)).decode()


@functools.lru_cache(maxsize=4)
def _dummy_hash(rounds: int) -> str:
    return hash_secret("dummy-para-igualar-tiempos", rounds)


def check_secret(secret: str, hashed: str | None, rounds: int) -> bool:
    """Compara SIEMPRE contra un hash (aunque el usuario no exista) para no revelarlo por el tiempo de respuesta."""
    try:
        ok = bcrypt.checkpw(_pw(secret), (hashed or _dummy_hash(rounds)).encode())
    except ValueError:  # hash con formato inválido
        return False
    return ok and hashed is not None


def sign_token(user_id: int, role: str, key: bytes, expires_s: int) -> str:
    iat = int(clock.now().timestamp())
    return jwt.encode({"sub": str(user_id), "role": role, "iat": iat, "exp": iat + expires_s}, key, algorithm="HS256")


def read_token(token: str, key: bytes) -> dict | None:
    """Devuelve {sub:int, role} o None. La vigencia se compara con el reloj de la app (fijable en pruebas)."""
    try:
        p = jwt.decode(token, key, algorithms=["HS256"], options={"verify_exp": False, "verify_iat": False})
        if p["exp"] <= clock.now().timestamp():
            return None
        return {"sub": int(p["sub"]), "role": p["role"]}
    except (jwt.PyJWTError, KeyError, ValueError, TypeError):
        return None
