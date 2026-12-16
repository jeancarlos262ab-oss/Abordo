"""Reglas para que nadie elija un PIN o una contraseña trivial de adivinar."""
import re

# Contraseñas muy comunes (en minúsculas, sin los números del final: "password99" cae por "password").
_COMMON_BASES = {
    "password", "passw0rd", "contrasena", "contraseña", "qwerty", "qwertyui", "qwertyuiop", "asdfgh", "asdfghjk", "zxcvbn",
    "abc", "abcd", "abcdefgh", "admin", "administrador", "abordo", "iloveyou", "teamo", "tequiero", "bienvenido", "bienvenida",
    "welcome", "letmein", "monkey", "dragon", "futbol", "mexico", "chivas", "america", "pumas", "cruzazul", "miclave",
    "clave", "usuario", "chofer", "dueno", "dueño", "pasajero", "1q2w3e4r", "1qaz2wsx",
}


def _sequential(s: str) -> bool:
    """123456 / 654321 (cada dígito es el anterior ±1, sin dar la vuelta)."""
    steps = {int(b) - int(a) for a, b in zip(s, s[1:])}
    return steps in ({1}, {-1})


def weak_pin(pin: str) -> bool:
    if len(set(pin)) == 1 or _sequential(pin):  # 000000, 111111, 123456, 987654
        return True
    half = len(pin) // 2
    return len(pin) % 2 == 0 and pin[:half] == pin[half:] or re.fullmatch(r"(\d\d)\1\1", pin) is not None  # 123123, 121212


def weak_password(secret: str, login: str = "") -> bool:
    s, lg = secret.lower().strip(), (login or "").lower().strip()
    if len(set(s)) <= 2 and len(s) >= 1 or s.isdigit() and (_sequential(s) or len(set(s)) == 1):
        return True
    if len(lg) >= 3 and lg in s:  # su propio usuario dentro de la contraseña ("juan1234")
        return True
    base = s.rstrip("0123456789")
    return s in _COMMON_BASES or base in _COMMON_BASES or s in {"12345678", "123456789", "1234567890", "87654321", "11111111", "00000000"}
