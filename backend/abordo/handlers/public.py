from .. import validation as v
from ..config import MODES
from ..context import get_ctx
from ..errors import not_found
from ..http import Router, created, make_handler, no_content, ok, optional_authenticate
from ..ratelimit import hit

router = Router()
_code = v.obj({"code": v.string(pattern=r"\d{4,8}", msg="Código de la unidad inválido")})
_uuid = v.obj({"id": v.uuid_str()})
_charge_body = v.obj({"payerPhone": v.optional(v.phone_mx())})
_report_body = v.obj({"reason": v.enum("not_this_route", "wrong_owner", "other")})
LIVE_MAX_AGE_S = 60


def _bus_view(p):
    return {"unitId": p["unitId"], "unitLabel": p["unitLabel"], "routeId": p["routeId"], "lat": p["lat"], "lng": p["lng"],
            "heading": p["heading"], "speed": p["speed"], "updatedAt": p["updatedAt"]}


@router.route("GET", "/health", auth=None)
def health(req, ctx):
    # `modes`: los modos de pago que este servidor ofrece (la app solo deja elegir los que están aquí).
    return ok({"ok": True, "peyMode": ctx.config.pey.mode, "modes": [m for m in MODES if ctx.pey.has(m)]})


@router.route("GET", "/api/public/routes", auth=None)
def routes(req, ctx):
    """Todas las rutas que los dueños verificados han trazado, para el mapa de la app."""
    return ok({"routes": ctx.owners.public_routes()})


@router.route("GET", "/api/public/routes/live", auth=None)
def routes_live(req, ctx):
    """Mapa en vivo: solo unidades con turno abierto y señal de los últimos 60 s; nunca incluye nada del chofer."""
    hit(ctx.db, ctx.config, "live", req.source_ip, 60, 60)
    return ok({"buses": [_bus_view(p) for p in ctx.repos["positions"].list_public_fresh(LIVE_MAX_AGE_S)]}, no_store=True)


@router.route("GET", "/api/public/units/{code}/live", auth=None)
def unit_live(req, ctx):
    hit(ctx.db, ctx.config, "live", req.source_ip, 60, 60)
    code = v.validate(_code, req.params, "params")["code"]
    u = ctx.repos["units"].find_by_code(code)
    if not u or not u["active"]:
        raise not_found("No encontramos esa unidad. Revisa el número.")
    bus = next((p for p in ctx.repos["positions"].list_public_fresh(LIVE_MAX_AGE_S) if p["unitId"] == u["id"]), None)
    return ok({"bus": _bus_view(bus) if bus else None}, no_store=True)


@router.route("GET", "/api/public/units/{code}", auth=None)
def unit_info(req, ctx):
    code = v.validate(_code, req.params, "params")["code"]
    mode = req.mode(ctx.config)
    r = ctx.repos
    u = r["units"].find_by_code(code)
    if not u or not u["active"]:
        raise not_found("No encontramos esa unidad. Revisa el número.")
    payee = ctx.owners.payee(u["ownerId"], mode)
    in_service = r["shifts"].find_open_by_unit(u["id"]) is not None  # sin chofer con turno abierto no se puede pagar
    accepts = payee["canCharge"] and not u["suspended"] and in_service
    route = r["routes"].find_by_id(u["routeId"]) if u["routeId"] else None
    return ok({"code": u["code"], "label": u["label"], "route": u["route"], "routePath": route["routePath"] if route else None,
               "stops": route["stops"] if route else None, "fareCents": u["fareCents"], "acceptsPayments": accepts, "inService": in_service,
               # `payeeName`: el titular que confirmó pey (NO el nombre que el dueño escribió): así el pasajero nota a tiempo
               # que la unidad cobra a nombre de alguien que no es de la ruta.
               "payeeName": payee["holder"] if accepts else None})


@router.route("POST", "/api/public/units/{code}/charges", auth=None)
def create_charge(req, ctx):
    hit(ctx.db, ctx.config, "public", req.source_ip, 20, 60)
    user = optional_authenticate(req, ctx)
    code = v.validate(_code, req.params, "params")["code"]
    body = v.validate(_charge_body, req.json())
    # Con sesión de pasajero el cobro queda en su historial; cualquier otro rol (o nadie) paga como anónimo.
    pid = user["id"] if user and user["role"] == "passenger" else None
    return created(ctx.charges.create(code, payer_phone=body.get("payerPhone"), passenger_id=pid, mode=req.mode(ctx.config)))


@router.route("POST", "/api/public/charges/{id}/report", auth=None)
def report(req, ctx):
    hit(ctx.db, ctx.config, "public", req.source_ip, 20, 60)
    cid = v.validate(_uuid, req.params, "params")["id"]
    ctx.trusts.report(cid, v.validate(_report_body, req.json())["reason"])
    return no_content()


@router.route("POST", "/api/public/charges/{id}/finish", auth=None)
def finish(req, ctx):
    hit(ctx.db, ctx.config, "public", req.source_ip, 20, 60)
    return ok(ctx.charges.finish_trip(v.validate(_uuid, req.params, "params")["id"]))


@router.route("GET", "/api/public/charges/{id}", auth=None)
def get_charge(req, ctx):
    return ok(ctx.charges.get_public(v.validate(_uuid, req.params, "params")["id"]))


handler = make_handler(router, get_ctx)
