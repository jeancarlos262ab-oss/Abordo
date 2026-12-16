"""Validación de entradas. Cada validador es una función `valor -> valor limpio` que lanza `Invalid`.
`validate()` junta todos los errores y responde 400 con el mismo formato que la API original:
{ error: { code: 'bad_request', message: 'Revisa los datos enviados.', details: [{ campo, mensaje }] } }"""
import math
import re
import uuid as _uuid

from . import policy
from .errors import AppError
from .timeutil import is_real_date

INT4_MAX = 2_147_483_647
_MISSING = object()


class Invalid(Exception):
    pass


def string(min=None, max=None, trim=False, pattern=None, msg=None):
    def v(x):
        if not isinstance(x, str):
            raise Invalid("Debe ser texto")
        if trim:
            x = x.strip()
        if min is not None and len(x) < min:
            raise Invalid(msg or (f"Mínimo {min} caracteres" if min > 1 else "No puede ir vacío"))
        if max is not None and len(x) > max:
            raise Invalid(msg or f"Máximo {max} caracteres")
        if pattern is not None and not re.fullmatch(pattern, x):
            raise Invalid(msg or "Formato inválido")
        return x
    return v


def uuid_str():
    def v(x):
        try:
            if not isinstance(x, str) or _uuid.UUID(x).version is None:
                raise ValueError
        except ValueError:
            raise Invalid("Debe ser un UUID válido") from None
        return x
    return v


def integer(min=None, max=None, coerce=False):
    def v(x):
        if coerce and isinstance(x, str):
            if not re.fullmatch(r"-?\d+", x.strip() or "x"):
                raise Invalid("Debe ser un número entero")
            x = int(x)
        if isinstance(x, bool) or not isinstance(x, (int, float)) or (isinstance(x, float) and not x.is_integer()):
            raise Invalid("Debe ser un número entero")
        x = int(x)
        if min is not None and x < min:
            raise Invalid(f"Debe ser mayor o igual a {min}")
        if max is not None and x > max:
            raise Invalid(f"Debe ser menor o igual a {max}")
        return x
    return v


def number(min=None, max=None):
    def v(x):
        if isinstance(x, bool) or not isinstance(x, (int, float)) or not math.isfinite(x):
            raise Invalid("Debe ser un número")
        if min is not None and x < min:
            raise Invalid(f"Debe ser mayor o igual a {min}")
        if max is not None and x > max:
            raise Invalid(f"Debe ser menor o igual a {max}")
        return x
    return v


def boolean():
    def v(x):
        if not isinstance(x, bool):
            raise Invalid("Debe ser verdadero o falso")
        return x
    return v


def enum(*values):
    def v(x):
        if x not in values:
            raise Invalid("Valor no permitido")
        return x
    return v


def array(item, min=None, max=None, min_msg=None, max_msg=None):
    def v(x):
        if not isinstance(x, list):
            raise Invalid("Debe ser una lista")
        if min is not None and len(x) < min:
            raise Invalid(min_msg or f"Mínimo {min} elementos")
        if max is not None and len(x) > max:
            raise Invalid(max_msg or f"Máximo {max} elementos")
        out = []
        for i, el in enumerate(x):
            try:
                out.append(item(el))
            except Invalid as e:
                raise Invalid(f"[{i}] {e}") from None
        return out
    return v


def pair(a, b):
    def v(x):
        if not isinstance(x, list) or len(x) != 2:
            raise Invalid("Debe ser un par [lat, lng]")
        return [a(x[0]), b(x[1])]
    return v


class Optional:
    """Campo que puede faltar (pero no ser null)."""

    def __init__(self, inner, default=_MISSING):
        self.inner, self.default = inner, default


class Nullable:
    def __init__(self, inner):
        self.inner = inner


def optional(inner):
    return Optional(inner)


def default(inner, value):
    return Optional(inner, value)


def nullable(inner):
    return Nullable(inner)


def obj(shape: dict, partial=False, refine=None, refine_msg="Datos inválidos"):
    """Objeto: ignora llaves desconocidas; las ausentes quedan ausentes (así se distingue 'no vino' de 'vino null')."""
    def v(data, _path=""):
        if not isinstance(data, dict):
            raise Invalid("Debe ser un objeto")
        out, issues = {}, []
        for key, spec in shape.items():
            opt = partial or isinstance(spec, Optional)
            dflt = spec.default if isinstance(spec, Optional) else _MISSING
            inner = spec.inner if isinstance(spec, (Optional, Nullable)) else spec
            if key not in data:
                if dflt is not _MISSING:
                    out[key] = dflt() if callable(dflt) else dflt
                elif not opt:
                    issues.append((key, "Es obligatorio"))
                continue
            val = data[key]
            if val is None and isinstance(spec, Nullable):
                out[key] = None
                continue
            try:
                out[key] = inner(val)
            except Invalid as e:
                issues.append((key, str(e)))
        if issues:
            raise _Many(issues)
        if refine and not refine(out):
            raise _Many([("", refine_msg)])
        return out
    return v


class _Many(Invalid):
    def __init__(self, issues):
        super().__init__("varios")
        self.issues = issues


def validate(schema, data, what="cuerpo"):
    try:
        return schema(data if data is not None else {})
    except _Many as e:
        raise AppError(400, "bad_request", "Revisa los datos enviados.", [{"campo": c, "mensaje": m} for c, m in e.issues]) from None
    except Invalid as e:
        raise AppError(400, "bad_request", "Revisa los datos enviados.", [{"campo": what, "mensaje": str(e)}]) from None


# --- validadores compartidos ---------------------------------------------------------------------------------------
def date_str():
    def v(x):
        if not isinstance(x, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", x):
            raise Invalid("Fecha con formato AAAA-MM-DD")
        if not is_real_date(x):
            raise Invalid("Esa fecha no existe")
        return x
    return v


def pesos_cents():
    return integer(min=100, max=100_000)


def phone_mx():
    return string(pattern=r"\d{10}", msg="Teléfono de 10 dígitos")


def pin():
    """PIN de chofer: exactamente 6 números y nada trivial (000000, 123456, 121212…)."""
    base = string(pattern=r"\d{6}", msg="El PIN debe tener 6 números")

    def v(x):
        x = base(x)
        if policy.weak_pin(x):
            raise Invalid("Ese PIN es muy fácil de adivinar. Evita repetidos y secuencias como 123456.")
        return x
    return v
