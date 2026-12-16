"""Paginación por `limit` + `offset` para las listas. `limit` es opcional: sin él se devuelve todo (compatible con quien
ya consumía la lista completa). Toda respuesta paginada incluye `total` (cuántos hay en total) y `hasMore`."""
from . import validation as v

MAX_LIMIT = 100


def page_query(default_limit: int | None = None, max_limit: int = MAX_LIMIT) -> dict:
    """Campos de validación para el query string: `limit` (1..max_limit) y `offset` (>= 0)."""
    limit = v.integer(min=1, max=max_limit, coerce=True)
    return {"limit": v.default(limit, default_limit) if default_limit is not None else v.optional(limit),
            "offset": v.default(v.integer(min=0, max=v.INT4_MAX, coerce=True), 0)}


def paginate(rows: list, limit: int | None, offset: int = 0) -> tuple[list, dict]:
    """Recorta `rows` a la página pedida. Devuelve (página, {"total", "hasMore"})."""
    total = len(rows)
    page = rows[offset:] if limit is None else rows[offset:offset + limit]
    return page, {"total": total, "hasMore": offset + len(page) < total}
