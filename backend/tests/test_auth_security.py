"""Seguridad del inicio de sesión: usuario exacto, unicidad sin mayúsculas y bloqueo por cuenta."""
from abordo import clock


def _owner(c, login="Juan", secret="secreto123"):
    st, r = c.post("/api/auth/register-owner", {"name": "Juan Pérez", "login": login, "secret": secret})
    assert st == 201, r
    return r


def _login(c, login, secret="secreto123", role="owner", **kw):
    return c.post("/api/auth/login", {"login": login, "secret": secret, "role": role}, **kw)


def test_el_usuario_distingue_mayusculas_al_entrar(app):
    ctx, c = app
    _owner(c, "Juan")
    assert _login(c, "Juan")[0] == 200
    for mal in ("juan", "JUAN", "jUAN"):
        st, r = _login(c, mal)
        assert st == 401 and r["error"]["message"] == "Usuario o contraseña incorrectos."


def test_mismo_mensaje_con_usuario_en_otra_caja_y_con_contrasena_mala(app):
    ctx, c = app
    _owner(c, "Juan")
    a = _login(c, "juan")
    b = _login(c, "Juan", secret="otra-cosa")
    assert a[0] == b[0] == 401 and a[1] == b[1]  # no se revela cuál de las dos cosas falló


def test_no_se_puede_registrar_el_mismo_usuario_cambiando_la_caja(app):
    ctx, c = app
    _owner(c, "Juan")
    for otro in ("juan", "JUAN"):
        st, r = c.post("/api/auth/register-owner", {"name": "Otro", "login": otro, "secret": "secreto123"})
        assert st == 409
        st, r = c.post("/api/auth/register-passenger", {"name": "Otro", "login": otro, "secret": "secreto123"})
        assert st == 409


def test_choferes_tambien_exigen_el_usuario_exacto(app):
    from tests.conftest import World
    ctx, c = app
    otok, _, _ = World(ctx, c).register_owner("Dueno")
    st, d = c.post("/api/owner/drivers", {"name": "Pepe Lopez", "login": "Pepe", "pin": "483920"}, otok)
    assert st == 201, d
    assert d["login"] == "Pepe"
    assert _login(c, "Pepe", "483920", "driver")[0] == 200
    assert _login(c, "pepe", "483920", "driver")[0] == 401


def test_bloqueo_por_cuenta_tras_fallos_aunque_cambie_la_ip(make_app):
    ctx, c = make_app(rate_limits=True)
    _owner(c, "Juan")
    for i in range(8):
        c.ip = f"10.0.0.{i}"  # cada intento desde una IP distinta: el tope por IP no los frena
        assert _login(c, "Juan", "mala-contra")[0] == 401
    c.ip = "10.0.0.99"
    res = c.raw("POST", "/api/auth/login", {"login": "Juan", "secret": "secreto123", "role": "owner"})
    assert res["statusCode"] == 429 and "retry-after" in res["headers"]  # ni con la contraseña correcta
    clock.advance(minutes=16)
    assert _login(c, "Juan")[0] == 200  # la ventana se reinicia


def test_los_aciertos_no_gastan_el_cupo_de_fallos(make_app):
    ctx, c = make_app(rate_limits=True)
    _owner(c, "Juan")
    for _ in range(7):
        assert _login(c, "Juan", "mala-contra")[0] == 401
    for _ in range(5):
        assert _login(c, "Juan")[0] == 200
    assert _login(c, "Juan", "mala-contra")[0] == 401  # el octavo fallo todavía se atiende (no es 429)
    assert _login(c, "Juan")[0] == 429


# --- política de PIN y contraseña ---------------------------------------------------------------------------------
def test_pin_de_chofer_exige_6_numeros_no_triviales(app):
    from tests.conftest import World
    ctx, c = app
    otok, _, _ = World(ctx, c).register_owner("Dueno")
    for pin in ("1234", "12345", "1234567", "abcdef", "000000", "123456", "654321", "121212", "123123"):
        st, r = c.post("/api/owner/drivers", {"name": "Pepe Lopez", "login": "pepe", "pin": pin}, otok)
        assert st == 400, (pin, r)
    assert c.post("/api/owner/drivers", {"name": "Pepe Lopez", "login": "pepe", "pin": "483920"}, otok)[0] == 201


def test_contrasena_debe_ser_dificil_de_adivinar(app):
    ctx, c = app
    for secret in ("12345678", "aaaaaaaa", "password1", "contraseña99", "juan1234x", "qwertyui"):
        st, r = c.post("/api/auth/register-owner", {"name": "Juan Pérez", "login": "juan", "secret": secret})
        assert st == 400, (secret, r)
    st, r = c.post("/api/auth/register-owner", {"name": "Juan Pérez", "login": "juan", "secret": "mi-gato-come-pescado"})
    assert st == 201, r


def test_cambiar_el_pin_cierra_las_sesiones_anteriores(app):
    from tests.conftest import World
    ctx, c = app
    w = World(ctx, c).setup()
    assert c.get("/api/driver/assignment", w.dtok)[0] == 200
    st, _ = c.patch(f"/api/owner/drivers/{w.driver['id']}", {"pin": "815926"}, w.otok)
    assert st == 200
    assert c.get("/api/driver/assignment", w.dtok)[0] == 401  # el token con el PIN viejo ya no sirve
    st, r = _login(c, w.driver["login"], "815926", "driver")
    assert st == 200 and c.get("/api/driver/assignment", r["token"])[0] == 200
    assert c.get("/api/owner/units", w.otok)[0] == 200  # la sesión del dueño no se afecta


def test_token_sin_huella_no_vale(app):
    from abordo import security
    ctx, c = app
    r = _owner(c, "Juan")
    old = security.sign_token(r["user"]["id"], "owner", ctx.auth.jwt_key, 3600)  # formato anterior, sin "pv"
    assert c.get("/api/auth/me", old)[0] == 401
    assert c.get("/api/auth/me", r["token"])[0] == 200
