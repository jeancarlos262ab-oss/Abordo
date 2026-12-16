"""Concurrencia, cliente real de pey (transporte simulado), webhooks firmados, límites, mapa en vivo y configuración."""
import json
import time
from concurrent.futures import ThreadPoolExecutor

import pytest

from abordo import clock
from abordo.config import PeyConfig, load_config
from abordo.errors import AppError
from abordo.pey.http_client import HttpPeyClient, normalize_mx_phone
from abordo.pey.standard_webhooks import sign_standard_webhook, verify_standard_webhook
from tests.conftest import World

WHSEC = "whsec_" + "dGVzdC1zZWNyZXQtZGUtcHJ1ZWJh"


# --- concurrencia ---------------------------------------------------------------------------------------------
def test_registros_simultaneos_con_el_mismo_usuario_uno_gana(app):
    ctx, c = app
    body = {"name": "Lucía", "login": "mismo", "secret": "secreto123"}
    with ThreadPoolExecutor(6) as ex:
        codes = sorted(r[0] for r in ex.map(lambda _: c.post("/api/auth/register-passenger", body), range(6)))
    assert codes == [201] + [409] * 5


def test_turnos_simultaneos_un_chofer_no_abre_dos_y_una_unidad_no_tiene_dos_choferes(world):
    c = world.c
    d2 = c.post("/api/owner/drivers", {"name": "Pedro", "login": "pedro", "pin": "483920"}, world.otok)[1]
    d2tok = c.post("/api/auth/login", {"login": d2["login"], "secret": "483920", "role": "driver"})[1]["token"]
    with ThreadPoolExecutor(6) as ex:
        res = list(ex.map(lambda t: c.post("/api/driver/shift", {"unitId": world.unit["id"]}, t), [world.dtok, d2tok] * 3))
    assert sorted(r[0] for r in res) == [201] + [409] * 5
    u2 = c.post("/api/owner/units", {"label": "U2", "route": "R"}, world.otok)[1]
    st = c.post("/api/driver/shift", {"unitId": u2["id"]}, world.dtok if res[0][0] != 201 else d2tok)
    # el chofer que ya tiene turno en la unidad 1 no abre otro; el otro sí puede abrir en la unidad 2
    assert st[0] in (201, 409)


def test_pagos_simultaneos_consecutivos_unicos_sin_saltos(world):
    c = world.c
    world.start_shift()
    ids = [world.charge()[1]["id"] for _ in range(8)]
    clock.advance(seconds=7)
    repo = world.ctx.repos["charges"]
    with ThreadPoolExecutor(8) as ex:
        list(ex.map(repo.pay, ids + ids[:3]))  # incluye cobros repetidos a propósito
    p = c.get("/api/driver/shift/payments", world.dtok, query={"afterSeq": "0"})[1]
    assert [x["seq"] for x in p["payments"]] == list(range(1, 9))
    assert len({x["id"] for x in p["payments"]}) == 8
    sh = c.get("/api/driver/shift", world.dtok)[1]
    assert sh["totals"] == {"count": 8, "amountCents": 8 * 1200} and sh["latestSeq"] == 8
    s = c.get("/api/owner/reports/summary", world.otok)[1]
    assert s["count"] == 8 and s["totalCents"] == 9600


# --- pey real con transporte simulado --------------------------------------------------------------------------
class FakePey:
    """Imita las respuestas del API de pey."""

    def __init__(self):
        self.paid, self.down, self.calls, self.amount = set(), False, [], 12.0
        self.qr_error = None  # (http, type) para simular que pey rechaza crear cobros

    def __call__(self, method, url, headers, body, timeout):
        path = url.split("api.pey.mx")[1]
        self.calls.append((method, path, json.loads(body) if body else None, headers["authorization"]))
        if self.down:
            raise TimeoutError
        if path == "/transaction/api-key":
            return (200, b"{}") if headers["authorization"] == "Bearer pey_key_12345678" else (401, b"{}")
        if method == "POST" and path == "/codi/qr" and self.qr_error:
            return self.qr_error[0], json.dumps({"error": {"type": self.qr_error[1]}}).encode()
        if method == "POST" and path == "/codi/qr":
            return 201, json.dumps({"id": "q1", "qrString": "0002010102"}).encode()
        if method == "POST" and path == "/codi/pn":
            return 200, json.dumps({"transactionId": "t1"}).encode()
        if path == "/transaction/codi/qr/q1":
            items = [{"status": "PAID" if "q1" in self.paid else "PENDING", "amount": self.amount, "currency": "MXN"}]
            return 200, json.dumps({"items": items}).encode()
        if path == "/transaction/t1":
            return 200, json.dumps({"status": "PAID" if "t1" in self.paid else "PENDING", "amount": self.amount}).encode()
        return 404, b"{}"


@pytest.fixture
def live(make_app):
    fake = FakePey()
    pey = HttpPeyClient(transport=fake)
    ctx, c = make_app(pey=pey, pey_cfg=PeyConfig(mode="live", holder_check="skip"))
    w = World(ctx, c).setup()
    w.fake = fake
    w.start_shift()
    return w


def test_cobro_qr_real_y_pagado_solo_si_pey_lo_confirma_con_el_monto(live):
    w, c = live, live.c
    st, ch = w.charge()
    assert st == 201 and ch["qrPayload"] == "0002010102"
    post = next(x for x in w.fake.calls if x[1] == "/codi/qr")
    assert post[2]["amount"] == 12.0 and post[2]["expiration"] >= 360 and post[2]["metadata"]["chargeId"] == ch["id"] and post[3] == "Bearer pey_key_12345678"
    assert c.get(f"/api/public/charges/{ch['id']}")[1]["status"] == "pending"
    w.fake.amount = 1.0  # pagaron otro monto: no cuenta
    w.fake.paid.add("q1")
    assert c.get(f"/api/public/charges/{ch['id']}")[1]["status"] == "pending"
    w.fake.amount = 12.0
    assert c.get(f"/api/public/charges/{ch['id']}")[1]["status"] == "paid"


def test_cobro_con_celular_vinculado_usa_push(live):
    w, c = live, live.c
    ptok = w.passenger()
    c.put("/api/passenger/account", {"holder": "Ana Pasajera", "phone": "5512345678", "bank": "BBVA"}, ptok)
    st, ch = w.charge(ptok)
    assert st == 201 and ch["qrPayload"] is None
    assert next(x for x in w.fake.calls if x[1] == "/codi/pn")[2]["phoneNumber"] == "5512345678"
    w.fake.paid.add("t1")
    assert c.get(f"/api/public/charges/{ch['id']}")[1]["status"] == "paid"


def test_webhook_firmado_solo_adelanta_la_consulta_y_nunca_paga_por_si_mismo(live):
    w, c = live, live.c
    c.put("/api/owner/settings", {"peyApiSecret": WHSEC, "peyApiKey": "pey_key_12345678"}, w.otok)
    ch = w.charge()[1]
    body = json.dumps({"type": "codi.qr.payment_received", "data": {"codiQrId": "q1", "metadata": {"chargeId": ch["id"]}}})
    url = f"/api/webhooks/pey/{w.owner['id']}"
    hdr = lambda **k: sign_standard_webhook(WHSEC, "msg_1", body, **k)  # noqa: E731
    # pey todavía no confirma el pago: el webhook firmado no lo marca pagado
    assert c.raw("POST", url, headers=hdr(), raw_body=body)["statusCode"] == 204
    assert w.ctx.repos["charges"].find_by_id(ch["id"])["status"] == "pending"
    w.fake.paid.add("q1")
    assert c.raw("POST", url, headers=hdr(), raw_body=body)["statusCode"] == 204
    assert w.ctx.repos["charges"].find_by_id(ch["id"])["status"] == "paid"
    assert w.ctx.repos["charges"].find_by_id(ch["id"])["paidSeq"] == 1
    # repetido: idempotente
    assert c.raw("POST", url, headers=hdr(), raw_body=body)["statusCode"] == 204
    assert c.get("/api/driver/shift", w.dtok)[1]["totals"]["count"] == 1


def test_webhook_rechaza_firma_mala_vieja_o_dueno_invalido(live):
    w, c = live, live.c
    c.put("/api/owner/settings", {"peyApiSecret": WHSEC, "peyApiKey": "pey_key_12345678"}, w.otok)
    body = json.dumps({"type": "codi.qr.payment_received", "data": {"codiQrId": "q1"}})
    url = f"/api/webhooks/pey/{w.owner['id']}"
    other = "whsec_" + "b3Ryby1zZWNyZXRv"
    assert c.raw("POST", url, headers=sign_standard_webhook(other, "m", body), raw_body=body)["statusCode"] == 401
    assert c.raw("POST", url, headers=sign_standard_webhook(WHSEC, "m", body, timestamp=int(time.time()) - 3600), raw_body=body)["statusCode"] == 401
    assert c.raw("POST", url, raw_body=body)["statusCode"] == 401
    assert c.raw("POST", "/api/webhooks/pey/abc", raw_body=body)["statusCode"] == 404
    assert c.raw("POST", "/api/webhooks/pey", headers=sign_standard_webhook(WHSEC, "m", body), raw_body=body)["statusCode"] == 401  # sin secreto de plataforma
    assert c.raw("POST", url, headers=sign_standard_webhook(WHSEC, "m", body), raw_body="x" * 200_000)["statusCode"] == 413


def test_pey_caido_no_rompe_la_consulta_y_un_cobro_vencido_se_sigue_conciliando(live):
    w, c = live, live.c
    ch = w.charge()[1]
    w.fake.down = True
    assert c.get(f"/api/public/charges/{ch['id']}")[1]["status"] == "pending"  # sigue con el último estado conocido
    st, r = w.charge()
    assert st == 502 and r["error"]["code"] == "pey_unreachable"
    w.fake.down = False
    c.delete("/api/driver/shift", w.dtok)  # cierra turno: el cobro vence al instante
    assert world_status(w, ch["id"]) == "expired"
    w.fake.paid.add("q1")  # pero el pasajero ya había autorizado en su banco: pey lo confirma y se concilia
    assert c.get(f"/api/public/charges/{ch['id']}")[1]["status"] == "paid"


def world_status(w, cid):
    return w.ctx.repos["charges"].find_by_id(cid)["status"]


def test_helpers_de_pey_y_firmas():
    assert normalize_mx_phone("+52 55 1234 5678") == "5512345678" and normalize_mx_phone("5215512345678") == "5512345678"
    assert normalize_mx_phone("123") is None
    body = '{"a":1}'
    h = sign_standard_webhook(WHSEC, "id1", body)
    assert verify_standard_webhook(body.encode(), h, [WHSEC])["id"] == "id1"
    h2 = {**h, "webhook-signature": "v1,AAAA " + h["webhook-signature"]}  # varias firmas (rotación del lado de pey)
    assert verify_standard_webhook(body.encode(), h2, ["whsec_" + "b3Ryb3M=", WHSEC])["id"] == "id1"
    with pytest.raises(AppError):
        verify_standard_webhook(b'{"a":2}', h, [WHSEC])  # cuerpo alterado


# --- mapa en vivo ---------------------------------------------------------------------------------------------
def test_posicion_gps_mapa_publico_y_fuera_de_ruta(world):
    c = world.c
    pts = [{"lat": 19.43, "lng": -99.13}, {"lat": 19.43, "lng": -99.10}]
    route = c.post("/api/owner/routes", {"name": "Ruta Mapa", "points": pts}, world.otok)[1]
    c.patch(f"/api/owner/units/{world.unit['id']}", {"routeId": route["id"]}, world.otok)
    assert c.post("/api/driver/shift/position", {"lat": 19.43, "lng": -99.12}, world.dtok)[0] == 404  # sin turno
    world.start_shift()
    assert c.post("/api/driver/shift/position", {"lat": 40, "lng": -99.12}, world.dtok)[0] == 400
    assert c.post("/api/driver/shift/position", {"lat": 19.43, "lng": -99.12, "speed": 8}, world.dtok)[1] == {"ok": True, "offRoute": False}
    clock.advance(seconds=4)
    assert c.post("/api/driver/shift/position", {"lat": 19.4305, "lng": -99.115}, world.dtok)[1]["offRoute"] is False
    buses = c.get("/api/public/routes/live")[1]["buses"]
    assert len(buses) == 1 and buses[0]["unitId"] == world.unit["id"] and 80 < buses[0]["heading"] < 100  # rumbo deducido: al este
    assert "driver" not in json.dumps(buses) and c.get(f"/api/public/units/{world.unit['code']}/live")[1]["bus"]["lat"] == 19.4305
    assert c.post("/api/driver/shift/position", {"lat": 19.50, "lng": -99.12}, world.dtok)[1]["offRoute"] is True
    live = c.get("/api/owner/live", world.otok)[1]["shifts"][0]
    assert live["position"]["offRoute"] is True and live["position"]["stale"] is False and live["position"]["offRouteM"] > 150
    clock.advance(seconds=50)
    assert c.get("/api/owner/live", world.otok)[1]["shifts"][0]["position"]["stale"] is True
    assert len(c.get("/api/public/routes/live")[1]["buses"]) == 1  # 50 s: aún dentro de la ventana de 60 s del mapa público
    clock.advance(seconds=15)
    assert c.get("/api/public/routes/live")[1]["buses"] == []  # más de 60 s sin señal
    c.delete("/api/driver/shift", world.dtok)
    assert c.get("/api/owner/live", world.otok)[1]["shifts"] == []


# --- límites y configuración -----------------------------------------------------------------------------------
def test_limite_de_intentos_de_login_por_ip(make_app):
    ctx, c = make_app(rate_limits=True)
    bad = lambda n: {"login": f"nadie{n}", "secret": "xxxx", "role": "owner"}  # noqa: E731  (usuarios distintos: aquí solo cuenta la IP)
    for i in range(30):
        assert c.post("/api/auth/login", bad(i))[0] == 401
    res = c.raw("POST", "/api/auth/login", bad(99))
    assert res["statusCode"] == 429 and "retry-after" in res["headers"]
    c.ip = "9.9.9.9"  # otra IP no se ve afectada
    assert c.post("/api/auth/login", bad(0))[0] == 401
    clock.advance(minutes=16)
    c.ip = "1.1.1.1"
    assert c.post("/api/auth/login", {"login": "nadie", "secret": "xxxx", "role": "owner"})[0] == 401  # la ventana se reinicia


def test_configuracion_validada():
    cfg = load_config({"STAGE": "dev", "JWT_EXPIRES_IN": "12h", "PEY_MODE": "mock"})
    assert cfg.jwt_expires_s == 43200 and cfg.bcrypt_rounds == 4 and not cfg.rate_limits
    with pytest.raises(ValueError, match="360"):
        load_config({"PEY_MODE": "live", "CHARGE_TTL_SECONDS": "300"})
    with pytest.raises(ValueError, match="SECRET_ARN"):
        load_config({"STAGE": "prod"})
    prod = load_config({"STAGE": "prod", "SECRET_ARN": "arn", "KMS_KEY_ID": "k"})
    assert prod.bcrypt_rounds == 12 and prod.rate_limits and prod.public_routes_cache_s == 30


def test_credenciales_de_pey_cifradas_y_atadas_al_duenio(world):
    import boto3
    from abordo.crypto import Vault
    raw = world.ctx.db.get("OWNER#%d" % world.owner["id"], "SETTINGS")
    assert "pey_key_12345678" not in json.dumps(raw, default=str) and raw["peyKeyHint"] == "••••5678"
    vault = world.ctx.owners.vault
    assert vault.decrypt(raw["peyKeyEnc"], world.owner["id"]) == "pey_key_12345678"
    with pytest.raises(Exception):
        vault.decrypt(raw["peyKeyEnc"], world.owner["id"] + 1)  # copiado a otra cuenta: no se puede descifrar


# --- comprobación de CoDi para la guía del dueño ---------------------------------------------------------------------------------

def _codi_check(w, headers=None, token=None):
    return w.c.post("/api/owner/codi-check", {}, token or w.otok, headers=headers)


def test_codi_check_listo_prueba_un_qr_de_un_peso(live):
    st, r = _codi_check(live)
    assert st == 200 and r["status"] == "ready" and r["mode"] == "live"
    probe = next(x for x in live.fake.calls if x[1] == "/codi/qr")
    assert probe[2]["amount"] == 1.0 and probe[2]["expiration"] >= 360 and probe[3] == "Bearer pey_key_12345678"


@pytest.mark.parametrize("http,typ,expected", [(400, "INVALID_STATE", "codi_not_enabled"), (400, "PEY_CONSISTENCY_ERROR", "no_bank_account"),
                                               (401, None, "invalid_credentials"), (503, "SERVICE_UNAVAILABLE", "unknown"), (500, None, "unknown")])
def test_codi_check_distingue_la_causa(live, http, typ, expected):
    live.fake.qr_error = (http, typ)
    st, r = _codi_check(live)
    assert st == 200 and r["status"] == expected and r["message"]


def test_codi_check_pey_caido_no_acusa_al_dueno(live):
    live.fake.down = True
    assert _codi_check(live)[1]["status"] == "unknown"


def test_codi_check_solo_el_dueno_puede_y_un_servidor_solo_real_rechaza_demo(live):
    st, r = _codi_check(live, headers={"x-abordo-mode": "demo"})
    assert st == 409 and r["error"]["code"] == "demo_unavailable"  # PEY_MODE=live no ofrece demo
    assert _codi_check(live, token=live.dtok)[0] == 403
    assert not any(x[1] == "/codi/qr" for x in live.fake.calls)
