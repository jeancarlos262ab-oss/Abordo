from .. import validation as v
from ..context import get_ctx
from ..http import Router, make_handler, no_content, ok
from ..pagination import page_query

router = Router(role="passenger")
_account = v.obj({"holder": v.string(min=2, max=80, trim=True), "phone": v.phone_mx(), "bank": v.string(min=2, max=40, trim=True)})
_page = v.obj(page_query(default_limit=30, max_limit=100))


@router.route("GET", "/api/passenger/me")
def me(req, ctx):
    return ok(ctx.passengers.profile(req.user))


@router.route("PUT", "/api/passenger/account")
def link(req, ctx):
    return ok({"account": ctx.passengers.link_account(req.user, v.validate(_account, req.json()))})


@router.route("DELETE", "/api/passenger/account")
def unlink(req, ctx):
    ctx.passengers.unlink_account(req.user)
    return no_content()


@router.route("GET", "/api/passenger/payments")
def payments(req, ctx):
    q = v.validate(_page, req.query, "query")
    return ok(ctx.passengers.payments(req.user, q["limit"], req.mode(ctx.config), q["offset"]))


@router.route("GET", "/api/passenger/trip")
def trip(req, ctx):
    """Viaje en curso: tras pagar, el pasajero lo ve desde su cuenta hasta marcarlo como finalizado."""
    return ok({"trip": ctx.charges.active_trip(req.user["id"], req.mode(ctx.config))}, no_store=True)


handler = make_handler(router, get_ctx)
