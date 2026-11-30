"""Errores de la aplicación. `AppError` es un error esperado de negocio: se serializa tal cual al cliente."""


class AppError(Exception):
    def __init__(self, status: int, code: str, message: str, details=None, headers: dict | None = None):
        super().__init__(message)
        self.status = status
        self.code = code
        self.message = message
        self.details = details
        self.headers = headers or {}


def bad_request(msg, details=None):
    return AppError(400, "bad_request", msg, details)


def unauthorized(msg="Inicia sesión para continuar."):
    return AppError(401, "unauthorized", msg)


def forbidden(msg="No tienes permiso para esto."):
    return AppError(403, "forbidden", msg)


def not_found(msg="No encontramos lo que buscas."):
    return AppError(404, "not_found", msg)


def conflict(msg):
    return AppError(409, "conflict", msg)


class UniqueViolation(Exception):
    """Se rompió una restricción de unicidad (candado ya tomado): `constraint` dice cuál."""

    def __init__(self, constraint: str):
        super().__init__(constraint)
        self.constraint = constraint
