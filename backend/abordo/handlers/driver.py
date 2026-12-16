from .. import validation as v
from ..context import get_ctx
from ..http import Router, created, make_handler, ok

router = Router(role="driver")
_start = v.obj({"unitId": v.optional(v.integer(max=v.INT4_MAX))})
_pos = v.obj({"lat": v.number(min=14, max=33.5), "lng": v.number(min=-119, max=-86),
              "heading": v.optional(v.number(min=0, max=360)), "speed": v.optional(v.number(min=0, max=80))})
_after = v.obj({"afterSeq": v.default(v.integer(min=0, max=v.INT4_MAX, coerce=True), 0)})


@router.route("GET", "/api/driver/units")
def units(req, ctx):
    return ok({"units": ctx.shifts.available_units(req.user)})


@router.route("GET", "/api/driver/assignment")
def assignment(req, ctx):
    return ok(ctx.shifts.assignment(req.user), no_store=True)


@router.route("GET", "/api/driver/shift")
def shift(req, ctx):
    return ok(ctx.shifts.current(req.user, req.mode(ctx.config)))


@router.route("POST", "/api/driver/shift")
def start(req, ctx):
    return created(ctx.shifts.start(req.user, v.validate(_start, req.json()).get("unitId"), req.mode(ctx.config)))


@router.route("DELETE", "/api/driver/shift")
def end(req, ctx):
    return ok(ctx.shifts.end(req.user, req.mode(ctx.config)))


@router.route("POST", "/api/driver/shift/position")
def position(req, ctx):
    b = v.validate(_pos, req.json())
    return ok(ctx.shifts.report_position(req.user, b["lat"], b["lng"], b.get("heading"), b.get("speed")))


@router.route("GET", "/api/driver/shift/payments")
def payments(req, ctx):
    return ok(ctx.shifts.new_payments(req.user, v.validate(_after, req.query, "query")["afterSeq"], req.mode(ctx.config)))


handler = make_handler(router, get_ctx)
