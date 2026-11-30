"""Comparación de nombres de personas/negocios, sin importar orden, acentos ni tipo de sociedad."""
import re
import unicodedata

_NOISE = {"DE", "DEL", "LA", "LAS", "LOS", "EL", "Y", "E", "SA", "CV", "SAPI", "SAS", "RL", "SC", "AC", "SPR", "SOFOM", "ENR"}


def name_tokens(name) -> set[str]:
    s = unicodedata.normalize("NFD", str(name or ""))
    s = "".join(c for c in s if not unicodedata.category(c).startswith("M")).upper()
    return {t for t in re.sub(r"[^A-Z0-9]+", " ", s).split(" ") if len(t) >= 2 and t not in _NOISE}


def names_match(a, b) -> bool:
    """Todas las palabras del nombre más corto deben estar en el más largo; exige 2+ palabras."""
    x, y = name_tokens(a), name_tokens(b)
    small, large = (x, y) if len(x) <= len(y) else (y, x)
    return len(small) >= 2 and small <= large
