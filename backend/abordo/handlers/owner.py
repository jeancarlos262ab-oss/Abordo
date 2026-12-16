from .. import timeutil
from .. import validation as v
from ..clabe import is_valid_clabe
from ..context import get_ctx
from ..errors import AppError
from ..http import Router, created, make_handler, no_content, ok
from ..pagination import page_query
from ..ratelimit import hit

router = Router(role="owner")

_id = v.obj({"id": v.integer(min=1, max=v.INT4_MAX, coerce=True)})
_route_id = v.integer(min=1, max=v.INT4_MAX)


def _clabe():
    base = v.string(pattern=r"\d{18}", msg="La CLABE tiene 18 dígitos")

    def f(x):
        x = base(x)
        if not is_valid_clabe(x):
            raise v.Invalid("La CLABE no es válida. Revisa los 18 dígitos.")
        return x
    return f


_settings = v.obj({"businessName": v.optional(v.string(max=120, trim=True)), "clabe": v.optional(_clabe()),
                   "peyApiKey": v.optional(v.string(min=8, max=200, trim=True)), "peyApiSecret": v.optional(v.string(min=8, max=200, trim=True))})
_mode = v.obj({"mode": v.enum("driver_choice", "owner_assigns")})

_unit_fields = {"label": v.string(min=1, max=40, trim=True), "route": v.string(min=1, max=40, trim=True), "fareCents": v.pesos_cents()}

# Un punto del mapa (dentro de México, con holgura). Orden: primero = inicio, último = fin, el resto = paradas.
_lat, _lng = v.number(min=14, max=33.5), v.number(min=-119, max=-86)
_point = v.obj({"lat": _lat, "lng": _lng, "name": v.optional(v.string(max=60, trim=True))})
_route_fields = {
    "name": v.string(min=1, max=40, trim=True),
    "points": v.array(_point, min=2, max=60, min_msg="Marca al menos el inicio y el fin.", max_msg="Máximo 60 puntos por ruta."),
    "routePath": v.optional(v.array(v.pair(_lat, _lng), min=2, max=5000, max_msg="El trazo de la ruta es demasiado largo.")),
}
_driver_fields = {"name": v.string(min=2, max=80, trim=True), "pin": v.pin()}


def _unit_create(cfg):
    return v.obj({**_unit_fields, "route": v.optional(_unit_fields["route"]), "routeId": v.optional(_route_id),
                  "fareCents": v.default(_unit_fields["fareCents"], cfg.default_fare_cents)},
                 refine=lambda b: bool(b.get("route") or b.get("routeId")), refine_msg="Elige una ruta.")


_unit_patch = v.obj({**_unit_fields, "routeId": v.nullable(_route_id), "active": v.boolean()}, partial=True)
_route_create = v.obj(_route_fields)
_route_patch = v.obj(_route_fields, partial=True)
_driver_create = v.obj({**_driver_fields, "login": v.string(min=3, max=40, trim=True, pattern=r"[\w.@-]+", msg="Usa letras, números, punto o guion")})
_driver_patch = v.obj({**_driver_fields, "active": v.boolean()}, partial=True)
_assign = v.obj({"unitId": v.nullable(v.integer(min=1, max=v.INT4_MAX))})
_list_q = v.obj(page_query())
_summary_q = v.obj({"date": v.default(v.date_str(), timeutil.today_mx)})
_charges_q = v.obj({"date": v.default(v.date_str(), timeutil.today_mx),
                    "unitId": v.optional(v.integer(min=-v.INT4_MAX, max=v.INT4_MAX, coerce=True)),
                    "driverId": v.optional(v.integer(min=-v.INT4_MAX, max=v.INT4_MAX, coerce=True)),
                    "limit": v.default(v.integer(min=1, max=100, coerce=True), 50),
                    "offset": v.default(v.integer(min=0, max=v.INT4_MAX, coerce=True), 0)})


def _verified(req, ctx):
    """Un dueño sin verificar puede entrar a la app y completar sus datos de cobro, pero no dar de alta unidades ni choferes.
    Se consulta la base en cada petición (no va en el token) para que un cambio de CLABE o llaves surta efecto al instante."""
    if not ctx.owners.is_verified(req.user["id"]):
        raise AppError(403, "owner_not_verified", "Primero verifica tu cuenta de cobro en Ajustes.")


def _verify_limit(req, ctx):
    # Cada intento de verificación llama a pey con llaves que escribió el usuario: se limita por dueño para que no sirva de tanteo.
    hit(ctx.db, ctx.config, "verify", f"owner:{req.user['id']}", 20, 3600)


def _pid(req):
    return v.validate(_id, req.params, "params")["id"]


@router.route("GET", "/api/owner/settings")
def get_settings(req, ctx):
    return ok(ctx.owners.settings_view(req.user["id"], req.mode(ctx.config)))


@router.route("PUT", "/api/owner/settings")
def put_settings(req, ctx):
    _verify_limit(req, ctx)
    return ok(ctx.owners.save_settings(req.user["id"], v.validate(_settings, req.json()), req.mode(ctx.config)))


@router.route("PUT", "/api/owner/assignment-mode")
def assignment_mode(req, ctx):
    """Quién escoge la unidad del turno. No toca los datos de cobro, así que no reinicia la verificación."""
    return ok(ctx.owners.set_assignment_mode(req.user["id"], v.validate(_mode, req.json())["mode"], req.mode(ctx.config)))


@router.route("POST", "/api/owner/verification")
def verification(req, ctx):
    _verify_limit(req, ctx)
    return ok(ctx.owners.verify_now(req.user["id"], req.mode(ctx.config)))


@router.route("POST", "/api/owner/codi-check")
def codi_check(req, ctx):
    """Comprueba si la llave de pey ya puede cobrar con CoDi. En real crea un QR de prueba de $1 sin pagar, así que se limita."""
    hit(ctx.db, ctx.config, "codi_check", f"owner:{req.user['id']}", 10, 3600)
    return ok(ctx.owners.codi_check(req.user["id"], req.mode(ctx.config)), no_store=True)


@router.route("GET", "/api/owner/units")
def list_units(req, ctx):
    q = v.validate(_list_q, req.query, "query")
    return ok(ctx.owners.list_units(req.user["id"], q.get("limit"), q["offset"]))


@router.route("POST", "/api/owner/units")
def create_unit(req, ctx):
    _verified(req, ctx)
    return created(ctx.owners.create_unit(req.user["id"], v.validate(_unit_create(ctx.config), req.json())))


@router.route("PATCH", "/api/owner/units/{id}")
def patch_unit(req, ctx):
    _verified(req, ctx)
    uid = _pid(req)
    return ok(ctx.owners.update_unit(req.user["id"], uid, v.validate(_unit_patch, req.json())))


@router.route("GET", "/api/owner/routes")
def list_routes(req, ctx):
    q = v.validate(_list_q, req.query, "query")
    return ok(ctx.owners.list_routes(req.user["id"], q.get("limit"), q["offset"]))


@router.route("POST", "/api/owner/routes", body_limit=400_000)
def create_route(req, ctx):
    _verified(req, ctx)
    return created(ctx.owners.create_route(req.user["id"], v.validate(_route_create, req.json())))


@router.route("PATCH", "/api/owner/routes/{id}", body_limit=400_000)
def patch_route(req, ctx):
    _verified(req, ctx)
    rid = _pid(req)
    return ok(ctx.owners.update_route(req.user["id"], rid, v.validate(_route_patch, req.json())))


@router.route("DELETE", "/api/owner/routes/{id}")
def delete_route(req, ctx):
    _verified(req, ctx)
    ctx.owners.delete_route(req.user["id"], _pid(req))
    return no_content()


@router.route("GET", "/api/owner/drivers")
def list_drivers(req, ctx):
    q = v.validate(_list_q, req.query, "query")
    return ok(ctx.owners.list_drivers(req.user["id"], q.get("limit"), q["offset"]))


@router.route("POST", "/api/owner/drivers")
def create_driver(req, ctx):
    _verified(req, ctx)
    return created(ctx.owners.create_driver(req.user["id"], v.validate(_driver_create, req.json())))


@router.route("PATCH", "/api/owner/drivers/{id}")
def patch_driver(req, ctx):
    _verified(req, ctx)
    did = _pid(req)
    return ok(ctx.owners.update_driver(req.user["id"], did, v.validate(_driver_patch, req.json())))


@router.route("PUT", "/api/owner/drivers/{id}/unit")
def assign_unit(req, ctx):
    did = _pid(req)
    return ok(ctx.owners.assign_unit(req.user["id"], did, v.validate(_assign, req.json())["unitId"]))


@router.route("GET", "/api/owner/live")
def live(req, ctx):
    """Choferes con turno abierto. La app lo consulta cada pocos segundos; nunca se cachea."""
    return ok(ctx.reports.live(req.user["id"], req.mode(ctx.config)), no_store=True)


@router.route("GET", "/api/owner/reports/summary")
def summary(req, ctx):
    return ok(ctx.reports.summary(req.user["id"], v.validate(_summary_q, req.query, "query")["date"], req.mode(ctx.config)))


@router.route("GET", "/api/owner/charges")
def charges(req, ctx):
    q = v.validate(_charges_q, req.query, "query")
    return ok(ctx.reports.history(req.user["id"], q["date"], q.get("unitId"), q.get("driverId"), q["limit"], q["offset"], req.mode(ctx.config)))


handler = make_handler(router, get_ctx)
