from .. import validation as v
from ..context import get_ctx
from ..http import Router, created, make_handler, no_content, ok
from ..ratelimit import hit

router = Router()

_cred = {"login": v.string(min=3, max=60, trim=True), "secret": v.string(min=4, max=100)}
_login = v.obj({**_cred, "role": v.enum("owner", "driver", "passenger")})
_register = v.obj({**_cred, "name": v.string(min=2, max=80, trim=True), "secret": v.string(min=8, max=100)})
_avatar = v.obj({"image": v.string(max=700_000)})


@router.route("POST", "/api/auth/login", auth=None)
def login(req, ctx):
    hit(ctx.db, ctx.config, "login", req.source_ip, 30, 15 * 60)
    return ok(ctx.auth.login(v.validate(_login, req.json())))


@router.route("POST", "/api/auth/register-owner", auth=None)
def register_owner(req, ctx):
    # Crear cuentas de dueño en masa no debe ser barato: tope por IP más estricto que el del login.
    hit(ctx.db, ctx.config, "owner-signup", req.source_ip, 10, 3600)
    return created(ctx.auth.register_owner(v.validate(_register, req.json())))


@router.route("POST", "/api/auth/register-passenger", auth=None)
def register_passenger(req, ctx):
    hit(ctx.db, ctx.config, "login", req.source_ip, 30, 15 * 60)
    return created(ctx.auth.register_passenger(v.validate(_register, req.json())))


@router.route("GET", "/api/auth/avatar", auth="any")
def get_avatar(req, ctx):
    return ok({"avatar": ctx.auth.get_avatar(req.user["id"])})


@router.route("PUT", "/api/auth/avatar", body_limit=1_000_000, auth="any")
def put_avatar(req, ctx):
    ctx.auth.set_avatar(req.user["id"], v.validate(_avatar, req.json())["image"])
    return ok({"avatar": ctx.auth.get_avatar(req.user["id"])})


@router.route("DELETE", "/api/auth/avatar", auth="any")
def delete_avatar(req, ctx):
    ctx.auth.clear_avatar(req.user["id"])
    return no_content()


@router.route("GET", "/api/auth/me", auth="any")
def me(req, ctx):
    return ok({"user": ctx.auth.me(req.user)})


handler = make_handler(router, get_ctx)
