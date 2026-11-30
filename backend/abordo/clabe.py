"""Validación local de una CLABE (18 dígitos): el último es un dígito de control (pesos 3-7-1, módulo 10).
Detecta errores de captura; no prueba que la cuenta exista ni de quién es."""
import re

_WEIGHTS = (3, 7, 1)


def control_digit(first17: str) -> int:
    s = sum((int(first17[i]) * _WEIGHTS[i % 3]) % 10 for i in range(17))
    return (10 - (s % 10)) % 10


def is_valid_clabe(clabe) -> bool:
    return isinstance(clabe, str) and re.fullmatch(r"\d{18}", clabe) is not None and control_digit(clabe) == int(clabe[17])
