from ..context import get_ctx
from ..http import Response, Router, make_handler, no_content
from ..validation import INT4_MAX

router = Router()


@router.route("POST", "/api/webhooks/pey", body_limit=100_000, auth=None)
def platform(req, ctx):
    """Firmado con PEY_WEBHOOK_SECRET (si se configuró)."""
    ctx.charges.apply_webhook(ctx.pey.parse_webhook(req.raw_body, req.headers))
    return no_content()


@router.route("POST", "/api/webhooks/pey/{ownerId}", body_limit=100_000, auth=None)
def per_owner(req, ctx):
    """Firmado con el secreto `whsec_…` que ese dueño guardó en sus ajustes. pey permite un solo webhook por llave y cada dueño
    usa su propia llave, así que cada uno registra en su panel de pey la URL con su número. Es opcional: sin webhook el estado
    se consulta a pey cada vez que la app pregunta."""
    raw = req.params["ownerId"]
    if not raw.isdigit() or not 0 < int(raw) <= INT4_MAX:
        return Response(404)
    secret = ctx.owners.get_pey_credentials(int(raw))["apiSecret"]
    ctx.charges.apply_webhook(ctx.pey.parse_webhook(req.raw_body, req.headers, extra_secrets=[secret] if secret else []))
    return no_content()


handler = make_handler(router, get_ctx)
