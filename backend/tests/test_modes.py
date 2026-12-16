"""Modo demo y modo dinero real conviviendo en el mismo servidor (PEY_MODE=both): la app elige por petición con `x-abordo-mode`."""
import pytest

from abordo.config import Config, PeyConfig, TrustConfig, load_config, resolve_mode
from abordo.errors import AppError
from abordo.pey import PeyHub
from abordo.pey.http_client import HttpPeyClient
from abordo.pey.mock import MockPeyClient
from tests.conftest import World
from tests.test_misc import FakePey

LIVE = {"x-abordo-mode": "live"}
DEMO = {"x-abordo-mode": "demo"}


def _cfg(mode):
    return Config(pey=PeyConfig(mode=mode))


def test_resolve_mode_el_servidor_manda_y_sin_cabecera_nunca_es_dinero_real():
    assert resolve_mode(_cfg("mock"), None) == "demo" and resolve_mode(_cfg("mock"), "demo") == "demo"
    assert resolve_mode(_cfg("live"), None) == "live" and resolve_mode(_cfg("live"), "live") == "live"
    assert resolve_mode(_cfg("both"), None) == "demo" and resolve_mode(_cfg("both"), "") == "demo"
    assert resolve_mode(_cfg("both"), "LIVE") == "live" and resolve_mode(_cfg("both"), "demo") == "demo"
    with pytest.raises(AppError) as e:
        resolve_mode(_cfg("mock"), "live")
    assert e.value.code == "live_unavailable"
    with pytest.raises(AppError) as e:
        resolve_mode(_cfg("live"), "demo")  # nunca cree estar en demo mientras se cobra de verdad
    assert e.value.code == "demo_unavailable"
    with pytest.raises(AppError):
        resolve_mode(_cfg("both"), "otra-cosa")


def test_config_both_exige_vigencia_minima_de_pey():
    assert load_config({"PEY_MODE": "both"}).pey.mode == "both"
    with pytest.raises(ValueError):
        load_config({"PEY_MODE": "both", "CHARGE_TTL_SECONDS": "300"})


@pytest.fixture
def both(make_app):
    fake = FakePey()
    hub = PeyHub({"demo": MockPeyClient(pay_delay_s=6), "live": HttpPeyClient(transport=fake)})
    ctx, c = make_app(pey=hub, pey_cfg=PeyConfig(mode="both", holder_check="skip"))
    w = World(ctx, c).setup()  # el dueño se registra y verifica SIN cabecera = demo
    w.fake = fake
    w.start_shift()
    return w


def charge(w, mode=None, token=None, body=None):
    return w.c.post(f"/api/public/units/{w.unit['code']}/charges", body or {}, token, headers={"x-abordo-mode": mode} if mode else None)


def test_health_dice_que_modos_ofrece_el_servidor(both):
    assert both.c.get("/health")[1]["modes"] == ["demo", "live"]


def test_sin_cabecera_es_demo_y_dinero_real_exige_verificar_con_pey_de_verdad(both):
    w = both
    st, ch = charge(w)
    assert st == 201 and ch["mode"] == "demo" and ch["qrPayload"].startswith("codi-mock://")
    # La cuenta se verificó en demo: para dinero real todavía no cuenta (y la unidad lo dice).
    st, r = charge(w, "live")
    assert st == 409 and r["error"]["code"] == "unit_not_ready"
    assert w.c.get(f"/api/public/units/{w.unit['code']}", headers=LIVE)[1]["acceptsPayments"] is False
    assert w.c.get(f"/api/public/units/{w.unit['code']}", headers=DEMO)[1]["acceptsPayments"] is True
    s = w.c.get("/api/owner/settings", w.otok, headers=LIVE)[1]
    assert s["verification"]["status"] == "rejected" and s["verification"]["reason"] == "live_unverified" and s["mode"] == "live"
    assert w.c.get("/api/owner/settings", w.otok, headers=DEMO)[1]["verification"]["status"] == "verified"
    assert not any(x[1].startswith("/codi") for x in w.fake.calls)  # nada salió a pey


def test_verificar_en_real_una_llave_mala_no_borra_la_verificacion_de_demo(both):
    w = both
    # La llave de demo ("pey_key_12345678") no la conoce el pey simulado de las pruebas salvo esa misma: se cambia por otra.
    st, s = w.c.put("/api/owner/settings", {"peyApiKey": "pey_otra_llave_999"}, w.otok, headers=DEMO)
    assert s["verification"]["status"] == "verified"  # en demo cualquier llave sirve
    st, s = w.c.post("/api/owner/verification", {}, w.otok, headers=LIVE)
    assert s["verification"]["status"] == "rejected" and s["verification"]["reason"] == "invalid_credentials"
    assert w.c.get("/api/owner/settings", w.otok, headers=DEMO)[1]["verification"]["status"] == "verified"  # demo intacto
    assert charge(w, "demo")[0] == 201 and charge(w, "live")[0] == 409


def _go_live(w):
    """Deja al dueño verificado con pey de verdad: re-guardar con la llave que el pey simulado acepta."""
    st, s = w.c.put("/api/owner/settings", {"peyApiKey": "pey_key_12345678"}, w.otok, headers=LIVE)
    assert s["verification"]["status"] == "verified", s
    assert w.ctx.repos["settings"].get(w.owner["id"])["verifiedMode"] == "live"


def test_cobro_real_va_a_pey_y_cobro_demo_no_toca_a_pey(both):
    w = both
    _go_live(w)
    st, real = charge(w, "live")
    assert st == 201 and real["mode"] == "live" and real["qrPayload"] == "0002010102"
    assert any(x[1] == "/codi/qr" for x in w.fake.calls)
    n = len(w.fake.calls)
    st, demo = charge(w, "demo")
    assert st == 201 and demo["mode"] == "demo" and demo["qrPayload"].startswith("codi-mock://")
    assert len(w.fake.calls) == n  # el demo nunca llama a pey


def test_cada_cobro_se_consulta_con_el_modo_con_que_se_creo(both):
    from abordo import clock
    w = both
    _go_live(w)
    _, real = charge(w, "live")
    _, demo = charge(w, "demo")
    clock.set_now(clock.now() + __import__("datetime").timedelta(seconds=10))  # el demo "paga" a los 6 s
    # Consultando con la cabecera contraria el resultado es el mismo: manda el modo del cobro, no el de la petición.
    assert w.c.get(f"/api/public/charges/{demo['id']}", headers=LIVE)[1]["status"] == "paid"
    assert w.c.get(f"/api/public/charges/{real['id']}", headers=DEMO)[1]["status"] == "pending"  # pey real no lo ha confirmado
    w.fake.paid.add("q1")
    assert w.c.get(f"/api/public/charges/{real['id']}", headers=DEMO)[1]["status"] == "paid"


def test_totales_listas_e_historial_no_mezclan_demo_con_dinero_real(both):
    from abordo import clock
    w = both
    _go_live(w)
    ptok = w.passenger()
    _, demo = charge(w, "demo", ptok)
    _, real = charge(w, "live", ptok)
    clock.set_now(clock.now() + __import__("datetime").timedelta(seconds=10))
    w.c.get(f"/api/public/charges/{demo['id']}")  # se paga solo (demo)
    w.fake.paid.add("q1")
    w.c.get(f"/api/public/charges/{real['id']}")
    for mode, other, cid in (("demo", "live", demo["id"]), ("live", "demo", real["id"])):
        h = {"x-abordo-mode": mode}
        shift = w.c.get("/api/driver/shift", w.dtok, headers=h)[1]
        assert shift["totals"] == {"count": 1, "amountCents": 1200} and [p["id"] for p in shift["recent"]] == [cid]
        assert [p["id"] for p in w.c.get("/api/driver/shift/payments", w.dtok, headers=h)[1]["payments"]] == [cid]
        pays = w.c.get("/api/passenger/payments", ptok, headers=h)[1]
        assert [p["id"] for p in pays["payments"]] == [cid] and pays["monthCents"] == 1200
        assert w.c.get("/api/passenger/trip", ptok, headers=h)[1]["trip"]["id"] == cid
        day = w.c.get("/api/owner/reports/summary", w.otok, headers=h)[1]
        assert day["totalCents"] == 1200 and day["count"] == 1
        assert w.c.get("/api/owner/charges", w.otok, headers=h)[1]["total"] == 1
        live = w.c.get("/api/owner/live", w.otok, headers=h)[1]["shifts"][0]
        assert (live["count"], live["amountCents"]) == (1, 1200)


def test_reportes_sobre_pagos_de_demo_no_suspenden_unidades_reales(both):
    from abordo import clock
    w = both
    ids = [charge(w, "demo")[1]["id"] for _ in range(4)]  # cada reporte cuenta por cobro distinto: harían falta 3
    clock.set_now(clock.now() + __import__("datetime").timedelta(seconds=10))
    for cid in ids:
        assert w.c.get(f"/api/public/charges/{cid}")[1]["status"] == "paid"
        assert w.c.post(f"/api/public/charges/{cid}/report", {"reason": "not_this_route"})[0] == 204
    assert w.ctx.repos["units"].find_by_id(w.unit["id"])["suspended"] is False


def test_reportes_sobre_pagos_reales_si_suspenden(both):
    import uuid
    from abordo import clock
    w = both
    repo = w.ctx.repos["charges"]
    shift = w.ctx.repos["shifts"].find_open_by_unit(w.unit["id"])
    for i in range(3):  # el pey simulado reparte siempre el mismo id de QR: se insertan cobros reales directos, ya pagados
        cid = str(uuid.uuid4())
        repo.insert({"id": cid, "ownerId": w.owner["id"], "unitId": w.unit["id"], "shiftId": shift["id"], "driverId": shift["driverId"],
                     "amountCents": 1200, "peyRef": f"qr:x{i}", "expiresAt": clock.plus(360), "mode": "live"})
        assert repo.pay(cid)["status"] == "paid"
        assert w.c.post(f"/api/public/charges/{cid}/report", {"reason": "not_this_route"})[0] == 204
    assert w.ctx.repos["units"].find_by_id(w.unit["id"])["suspended"] is True


def test_pedir_un_modo_que_el_servidor_no_ofrece_se_rechaza(app):
    ctx, c = app  # el servidor de pruebas es solo demo (PEY_MODE=mock)
    st, r = c.get("/api/public/routes", headers=LIVE)
    assert st == 200  # rutas públicas no dependen del modo
    st, r = c.post("/api/auth/login", {"login": "x", "secret": "y", "role": "driver"}, headers=LIVE)
    assert st in (401, 400)  # login tampoco
    w = World(ctx, c).setup()
    w.start_shift()
    st, r = w.c.post(f"/api/public/units/{w.unit['code']}/charges", {}, headers=LIVE)
    assert st == 409 and r["error"]["code"] == "live_unavailable"
    assert w.c.get(f"/api/public/units/{w.unit['code']}", headers={"x-abordo-mode": "basura"})[0] == 400


def test_codi_check_en_demo_no_llama_a_pey_y_en_real_pide_la_llave(both):
    w = both
    st, r = w.c.post("/api/owner/codi-check", {}, w.otok, headers=DEMO)
    assert st == 200 and r["status"] == "demo" and r["message"]
    assert not any(x[1].startswith("/codi") for x in w.fake.calls)  # el demo nunca llama a pey
    st, r = w.c.post("/api/owner/codi-check", {}, w.otok, headers=LIVE)  # la llave de demo es "pey_key_12345678", la que acepta el pey simulado
    assert st == 200 and r["status"] == "ready" and any(x[1] == "/codi/qr" for x in w.fake.calls)
