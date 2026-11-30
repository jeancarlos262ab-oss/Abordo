"""Verificación automática de dueños: la dispara EventBridge cada pocos minutos.
Reintenta a quienes quedaron pendientes (pey caído, cuentas anteriores a la verificación). Es idempotente."""
import logging

from ..context import get_ctx

log = logging.getLogger("abordo")
log.setLevel(logging.INFO)


def handler(event=None, _context=None):
    n = get_ctx().owners.verify_pending()
    log.info("Verificación automática de dueños: %s revisados", n)
    return {"verified": n}
