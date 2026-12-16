"""Verificación automática de dueños, anti-suplantación, rutas, choferes y asignación de unidades."""
from abordo import clock
from abordo.config import TrustConfig
from abordo.errors import AppError
from abordo.pey.mock import MockPeyClient
from tests.conftest import World, make_clabe


class FlakyPey(MockPeyClient):
    def __init__(self, **kw):
        super().__init__(**kw)
        self.down, self.calls = False, 0

    def verify_account(self, credentials, clabe=None):
        self.calls += 1
        if self.down:
            raise AppError(502, "pey_unreachable", "x")
        return super().verify_account(credentials, clabe)


# --- verificación ---------------------------------------------------------------------------------------------
def test_llaves_rechazadas_no_permiten_unidades_ni_cobros(app):
    ctx, c = app
    w = World(ctx, c)
    tok, _, s = w.register_owner(key="pey_bad_llave123")
    assert s["verification"] == {"status": "rejected", "reason": "invalid_credentials", "message": "pey no reconoció tus llaves. Cópialas otra vez desde tu cuenta de pey."}
    assert c.post("/api/owner/units", {"label": "U", "route": "R"}, tok)[0] == 403
    st, s = c.put("/api/owner/settings", {"peyApiKey": "pey_buena_12345678"}, tok)  # corregir → se verifica sola
    assert s["verification"]["status"] == "verified"


def test_una_llave_verificada_no_se_usa_en_otra_cuenta_y_la_clabe_es_declarativa(app):
    ctx, c = app
    w = World(ctx, c)
    _, _, s1 = w.register_owner("uno", "Uno Dueño", key="pey_misma_llave_1")
    assert s1["verification"]["status"] == "verified"
    _, _, s2 = w.register_owner("dos", "Dos Dueño", key="pey_misma_llave_1")
    assert s2["verification"] == {"status": "rejected", "reason": "key_in_use", "message": "Esa llave de pey ya está verificada en otra cuenta de ABORDO."}
    _, _, s3 = w.register_owner("tres", "Tres Dueño", key="pey_otra_llave_333", clabe=make_clabe())  # misma CLABE que 'uno'
    assert s3["verification"]["status"] == "verified"


def test_cambiar_clabe_o_llaves_quita_la_verificacion_y_libera_la_llave(app):
    ctx, c = app
    w = World(ctx, c)
    tok, _, s = w.register_owner("uno", "Uno Dueño", key="pey_llave_original1")
    assert s["verification"]["status"] == "verified"
    ctx.repos["settings"].save(ctx.repos["users"].find_by_login("uno")["id"], business_name="Combis Uno")  # solo nombre: sigue verificado
    assert c.get("/api/owner/settings", tok)[1]["verification"]["status"] == "verified"
    owner_id = ctx.repos["users"].find_by_login("uno")["id"]
    st, s = c.put("/api/owner/settings", {"peyApiKey": "pey_bad_nueva_llave"}, tok)
    assert s["verification"]["status"] == "rejected"
    assert ctx.repos["settings"].get(owner_id)["verifiedAt"] is None
    # la llave original quedó libre: otra cuenta ya puede verificarla
    _, _, s2 = w.register_owner("dos", "Dos Dueño", key="pey_llave_original1")
    assert s2["verification"]["status"] == "verified"


def test_pey_caido_deja_pendiente_y_el_barrido_lo_recupera(make_app):
    pey = FlakyPey(pay_delay_s=6)
    pey.down = True
    ctx, c = make_app(pey=pey)
    w = World(ctx, c)
    tok, _, s = w.register_owner()
    assert s["verification"]["status"] == "pending" and s["verification"]["reason"] == "pey_unavailable"
    assert ctx.owners.verify_pending() == 1  # sigue caído: se intenta y se queda pendiente
    assert c.get("/api/owner/settings", tok)[1]["verification"]["status"] == "pending"
    pey.down = False
    assert ctx.owners.verify_pending() == 1
    assert c.get("/api/owner/settings", tok)[1]["verification"]["status"] == "verified"
    assert ctx.owners.verify_pending() == 0  # ya no hay pendientes


def test_titular_debe_coincidir_con_el_nombre(make_app):
    pey = MockPeyClient(pay_delay_s=6, holder_name="PEREZ GOMEZ JUAN")
    ctx, c = make_app(pey=pey)
    w = World(ctx, c)
    tok, _, s = w.register_owner(name="Lucía Romero")
    assert s["verification"]["reason"] == "holder_mismatch"
    # corregir el nombre del negocio (que sí coincide con el titular) lo verifica solo, sin tocar llaves
    st, s = c.put("/api/owner/settings", {"businessName": "Juan Gómez Pérez S.A. de C.V."}, tok)
    assert s["verification"]["status"] == "verified" and s["verification"]["holder"] == "PEREZ GOMEZ JUAN"


# --- anti-suplantación ----------------------------------------------------------------------------------------
def _paid_charges(w, n, passengers=True):
    ids = []
    for i in range(n):
        tok = w.passenger(f"pax{len(w.ctx.repos['users'].list_drivers(0))}{i}{clock.epoch_ms()}") if passengers else None
        ids.append((w.charge(tok)[1]["id"], tok))
    clock.advance(seconds=7)
    for cid, _ in ids:
        w.ctx.repos["charges"].pay(cid)
    return ids


def test_solo_reporta_quien_ya_pago_y_un_cobro_reporta_una_vez(world):
    c = world.c
    world.start_shift()
    pend = world.charge()[1]["id"]
    st, r = c.post(f"/api/public/charges/{pend}/report", {"reason": "other"})
    assert st == 409 and r["error"]["code"] == "not_paid"
    (cid, _), = _paid_charges(world, 1, passengers=False)
    assert c.post(f"/api/public/charges/{cid}/report", {"reason": "raro"})[0] == 400
    assert c.post(f"/api/public/charges/{cid}/report", {"reason": "other"})[0] == 204
    assert c.post(f"/api/public/charges/{cid}/report", {"reason": "other"})[0] == 204  # repetido: cuenta una sola
    assert c.get(f"/api/public/units/{world.unit['code']}")[1]["acceptsPayments"] is True


def test_tres_pasajeros_distintos_suspenden_la_unidad(world):
    c = world.c
    world.start_shift()
    ids = _paid_charges(world, 3)
    for cid, _ in ids[:2]:
        c.post(f"/api/public/charges/{cid}/report", {"reason": "not_this_route"})
    assert c.get(f"/api/public/units/{world.unit['code']}")[1]["acceptsPayments"] is True
    c.post(f"/api/public/charges/{ids[2][0]}/report", {"reason": "wrong_owner"})
    info = c.get(f"/api/public/units/{world.unit['code']}")[1]
    assert info["acceptsPayments"] is False
    st, r = world.charge()
    assert st == 409 and r["error"]["code"] == "unit_suspended"
    assert c.get("/api/owner/units", world.otok)[1]["units"][0]["suspended"] is True
    clock.advance(hours=49)  # la suspensión es temporal
    assert c.get(f"/api/public/units/{world.unit['code']}")[1]["acceptsPayments"] is True


def test_en_una_unidad_con_mucho_movimiento_hace_falta_una_fraccion(world):
    c = world.c
    world.start_shift()
    ids = _paid_charges(world, 40, passengers=False)  # 10 % de 40 = 4 reportes
    for cid, _ in ids[:3]:
        c.post(f"/api/public/charges/{cid}/report", {"reason": "other"})
    assert c.get(f"/api/public/units/{world.unit['code']}")[1]["acceptsPayments"] is True
    c.post(f"/api/public/charges/{ids[3][0]}/report", {"reason": "other"})
    assert c.get(f"/api/public/units/{world.unit['code']}")[1]["acceptsPayments"] is False


def test_la_reincidencia_suspende_al_dueno_y_bloquea_su_llave(make_app):
    ctx, c = make_app(trust=TrustConfig(min_reports=1, new_owner_max_units=5))
    w = World(ctx, c).setup()
    u2 = c.post("/api/owner/units", {"label": "Unidad 2", "route": "Ruta 52"}, w.otok)[1]
    d2 = c.post("/api/owner/drivers", {"name": "Pedro", "login": "pedro", "pin": "483920"}, w.otok)[1]
    d2tok = c.post("/api/auth/login", {"login": d2["login"], "secret": "483920", "role": "driver"})[1]["token"]
    w.start_shift()
    c.post("/api/driver/shift", {"unitId": u2["id"]}, d2tok)
    for code in (w.unit["code"], u2["code"]):
        cid = c.post(f"/api/public/units/{code}/charges", {})[1]["id"]
        clock.advance(seconds=7)
        c.get(f"/api/public/charges/{cid}")
        assert c.post(f"/api/public/charges/{cid}/report", {"reason": "wrong_owner"})[0] == 204
    s = c.get("/api/owner/settings", w.otok)[1]
    assert s["verification"]["status"] == "suspended"
    # guardar los ajustes otra vez no lo revierte; la llave suspendida no sirve en otra cuenta
    assert c.put("/api/owner/settings", {"peyApiKey": "pey_key_12345678"}, w.otok)[1]["verification"]["status"] == "suspended"
    _, _, other = w.register_owner("otro", "Otro Dueño", key="pey_key_12345678")
    assert other["verification"]["reason"] == "key_blocked"
    assert c.get("/api/public/routes")[1]["routes"] == []


def test_cuenta_recien_verificada_tiene_tope_de_unidades(app):
    ctx, c = app
    w = World(ctx, c).setup()
    for i in range(2):
        assert c.post("/api/owner/units", {"label": f"U{i}", "route": "R"}, w.otok)[0] == 201
    st, r = c.post("/api/owner/units", {"label": "U9", "route": "R"}, w.otok)
    assert st == 409 and r["error"]["code"] == "unit_limit"
    clock.advance(days=15)  # el periodo de prueba termina (y el JWT de 7 días caduca: se entra de nuevo)
    assert c.post("/api/owner/units", {"label": "U9", "route": "R"}, w.otok)[0] == 401
    tok = c.post("/api/auth/login", {"login": "lucia", "secret": "secreto123", "role": "owner"})[1]["token"]
    assert c.post("/api/owner/units", {"label": "U9", "route": "R"}, tok)[0] == 201


# --- rutas con mapa -------------------------------------------------------------------------------------------
PTS = [{"lat": 19.43, "lng": -99.13, "name": "Zócalo"}, {"lat": 19.44, "lng": -99.14}, {"lat": 19.45, "lng": -99.15, "name": "Fin"}]


def test_rutas_con_mapa(app):
    ctx, c = app
    w = World(ctx, c)
    otok, _, _ = w.register_owner()
    st, r = c.post("/api/owner/routes", {"name": "Ruta 1", "points": PTS}, otok)
    assert st == 201 and [s["kind"] for s in r["stops"]] == ["start", "stop", "end"] and "ownerId" not in r
    assert r["routePath"] == [[19.43, -99.13], [19.44, -99.14], [19.45, -99.15]] and r["units"] == 0
    assert c.post("/api/owner/routes", {"name": "ruta 1", "points": PTS}, otok)[0] == 409  # nombre repetido sin importar mayúsculas
    assert c.post("/api/owner/routes", {"name": "X", "points": PTS[:1]}, otok)[0] == 400
    assert c.post("/api/owner/routes", {"name": "X", "points": [{"lat": 50, "lng": 0}, PTS[0]]}, otok)[0] == 400  # fuera de México
    path = [[19.43, -99.13], [19.431, -99.132], [19.45, -99.15]]
    st, r2 = c.post("/api/owner/routes", {"name": "Ruta 2", "points": PTS, "routePath": path}, otok)
    assert r2["routePath"] == path
    st, upd = c.patch(f"/api/owner/routes/{r2['id']}", {"name": "Ruta 2 bis"}, otok)
    assert upd["routePath"] == path  # renombrar conserva el trazo
    st, upd = c.patch(f"/api/owner/routes/{r2['id']}", {"points": PTS[:2]}, otok)
    assert upd["routePath"] == [[19.43, -99.13], [19.44, -99.14]]  # cambiar puntos sin trazo nuevo lo descarta
    assert c.patch(f"/api/owner/routes/{r2['id']}", {}, otok)[0] == 400
    assert c.patch(f"/api/owner/routes/{r2['id']}", {"name": "RUTA 1"}, otok)[0] == 409
    # liga una unidad: toma el nombre de la ruta y lo sigue al renombrar
    st, u = c.post("/api/owner/units", {"label": "U1", "routeId": r["id"]}, otok)
    assert st == 201 and u["route"] == "Ruta 1" and u["routeId"] == r["id"]
    c.patch(f"/api/owner/routes/{r['id']}", {"name": "Ruta Uno"}, otok)
    assert c.get("/api/owner/units", otok)[1]["units"][0]["route"] == "Ruta Uno"
    assert {r["name"]: r["units"] for r in c.get("/api/owner/routes", otok)[1]["routes"]} == {"Ruta Uno": 1, "Ruta 2 bis": 0}
    pub = c.get("/api/public/routes")[1]["routes"]
    assert {p["name"] for p in pub} == {"Ruta Uno", "Ruta 2 bis"} and "ownerId" not in pub[0] and pub[0]["stops"]
    # otro dueño no la toca
    otok2, _, _ = w.register_owner("otro", "Otro Dueño", key="pey_otra_llave_999")
    assert c.patch(f"/api/owner/routes/{r['id']}", {"name": "mía"}, otok2)[0] == 404
    assert c.delete(f"/api/owner/routes/{r['id']}", otok2)[0] == 404
    assert c.post("/api/owner/units", {"label": "U", "routeId": r["id"]}, otok2)[0] == 404
    # borrar: sale del mapa, la unidad conserva el nombre, y el nombre queda libre
    assert c.delete(f"/api/owner/routes/{r['id']}", otok)[0] == 204
    assert {p["name"] for p in c.get("/api/public/routes")[1]["routes"]} == {"Ruta 2 bis"}
    un = c.get("/api/owner/units", otok)[1]["units"][0]
    assert un["route"] == "Ruta Uno" and un["routeId"] is None
    assert c.post("/api/owner/routes", {"name": "ruta uno", "points": PTS}, otok)[0] == 201


def test_rutas_de_duenos_sin_verificar_no_salen_en_el_mapa(app):
    ctx, c = app
    w = World(ctx, c)
    otok, _, _ = w.register_owner()
    c.post("/api/owner/routes", {"name": "Ruta 1", "points": PTS}, otok)
    c.put("/api/owner/settings", {"peyApiKey": "pey_bad_cambio_123"}, otok)  # pierde la verificación
    assert c.get("/api/public/routes")[1]["routes"] == []
    assert c.post("/api/owner/routes", {"name": "Otra", "points": PTS}, otok)[0] == 403


# --- choferes y asignación -------------------------------------------------------------------------------------
def test_usuario_de_chofer_unico_por_dueno_con_variantes(app):
    ctx, c = app
    w = World(ctx, c)
    t1, _, _ = w.register_owner("combis", "Dueño Uno", key="pey_llave_uno_1111")
    t2, _, _ = w.register_owner("taxis", "Dueño Dos", key="pey_llave_dos_2222")
    mk = lambda t, login="juan": c.post("/api/owner/drivers", {"name": "Juan", "login": login, "pin": "483920"}, t)
    st, d = mk(t1)
    assert st == 201 and d["login"] == "juan"
    st, d = mk(t2)
    assert st == 201 and d["login"] == "juan.taxis"  # otro dueño ya usa "juan": recibe una variante
    st, r = mk(t1)
    assert st == 409 and r["error"]["message"] == "Ya tienes un chofer con ese usuario. Elige otro."
    w.passenger("maria")
    assert mk(t1, "maria")[1]["login"] == "maria.combis"
    assert c.post("/api/owner/drivers", {"name": "J", "login": "bad login", "pin": "12"}, t1)[0] == 400
    # el chofer se puede apagar y cambiar de PIN
    did = c.get("/api/owner/drivers", t1)[1]["drivers"][0]["id"]
    assert c.patch(f"/api/owner/drivers/{did}", {"active": False}, t1)[1]["active"] is False
    assert c.post("/api/auth/login", {"login": "juan", "secret": "483920", "role": "driver"})[0] == 401
    c.patch(f"/api/owner/drivers/{did}", {"active": True, "pin": "724193"}, t1)
    assert c.post("/api/auth/login", {"login": "juan", "secret": "724193", "role": "driver"})[0] == 200
    assert c.patch(f"/api/owner/drivers/{did}", {}, t1)[0] == 400
    assert c.patch(f"/api/owner/drivers/{did}", {"name": "xx"}, t2)[0] == 404


def test_asignacion_de_unidades_por_el_dueno(world):
    c = world.c
    u2 = c.post("/api/owner/units", {"label": "Unidad 2", "route": "Ruta 52"}, world.otok)[1]
    d2 = c.post("/api/owner/drivers", {"name": "Pedro", "login": "pedro", "pin": "483920"}, world.otok)[1]
    d2tok = c.post("/api/auth/login", {"login": d2["login"], "secret": "483920", "role": "driver"})[1]["token"]
    assert c.get("/api/driver/assignment", world.dtok)[1] == {"mode": "driver_choice", "unit": None}
    assert len(c.get("/api/driver/units", world.dtok)[1]["units"]) == 2
    assert c.put("/api/owner/assignment-mode", {"mode": "owner_assigns"}, world.otok)[1]["assignmentMode"] == "owner_assigns"
    assert c.get("/api/driver/units", world.dtok)[1]["units"] == []
    assert c.post("/api/driver/shift", {"unitId": world.unit["id"]}, world.dtok)[0] == 409  # aún no le asignan
    r = c.put(f"/api/owner/drivers/{world.driver['id']}/unit", {"unitId": world.unit["id"]}, world.otok)[1]
    assert r["assignedUnit"]["id"] == world.unit["id"]
    # una unidad solo tiene un chofer: al asignársela a Pedro, Juan la pierde
    c.put(f"/api/owner/drivers/{d2['id']}/unit", {"unitId": world.unit["id"]}, world.otok)
    drivers = {d["id"]: d for d in c.get("/api/owner/drivers", world.otok)[1]["drivers"]}
    assert drivers[world.driver["id"]]["assignedUnit"] is None and drivers[d2["id"]]["assignedUnit"]["id"] == world.unit["id"]
    assert next(u for u in c.get("/api/owner/units", world.otok)[1]["units"] if u["id"] == world.unit["id"])["assignedDriver"] == {"id": d2["id"], "name": "Pedro"}
    assert c.get("/api/driver/assignment", d2tok)[1]["unit"]["id"] == world.unit["id"]
    assert c.post("/api/driver/shift", {"unitId": u2["id"]}, d2tok)[0] == 403
    st, sh = c.post("/api/driver/shift", {}, d2tok)
    assert st == 201 and sh["shift"]["unit"]["id"] == world.unit["id"]
    # mover la asignación de Pedro a la otra unidad, y quitarla
    c.put(f"/api/owner/drivers/{d2['id']}/unit", {"unitId": u2["id"]}, world.otok)
    assert c.put(f"/api/owner/drivers/{d2['id']}/unit", {"unitId": None}, world.otok)[1]["assignedUnit"] is None
    assert c.put(f"/api/owner/drivers/{d2['id']}/unit", {"unitId": 12345}, world.otok)[0] == 404
    assert c.put("/api/owner/drivers/4040/unit", {"unitId": None}, world.otok)[0] == 404
    c.put("/api/owner/assignment-mode", {"mode": "driver_choice"}, world.otok)
    assert len(c.get("/api/driver/units", world.dtok)[1]["units"]) == 2
    assert world.ctx.owners.settings_view(world.owner["id"])["verification"]["status"] == "verified"  # no reinicia la verificación
