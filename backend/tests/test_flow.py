"""Flujo completo ABORDO: dueño → unidad/chofer → turno → pago → cuadre."""
import re

from abordo import clock
from abordo.timeutil import day_range_utc, today_mx
from tests.conftest import make_clabe


def test_dia_en_hora_de_mexico():
    assert day_range_utc("2026-03-15") == ("2026-03-15T06:00:00.000Z", "2026-03-16T06:00:00.000Z")


def test_registro_y_validaciones(app):
    ctx, c = app
    st, r = c.post("/api/auth/register-owner", {"name": "Lucía", "login": "lu", "secret": "corta"})
    assert st == 400 and r["error"]["code"] == "bad_request"
    assert {d["campo"] for d in r["error"]["details"]} == {"login", "secret"}
    st, r = c.post("/api/auth/register-owner", {"name": "Lucía", "login": "lucia", "secret": "secreto123"})
    assert st == 201 and r["user"]["role"] == "owner" and r["user"]["ownerId"] == r["user"]["id"]
    st, r = c.post("/api/auth/register-owner", {"name": "Otra", "login": "LUCIA", "secret": "secreto123"})
    assert st == 409 and r["error"]["message"] == "Ese usuario ya existe. Prueba con otro."
    st, r = c.raw("POST", "/api/auth/login", raw_body="{nojson")["statusCode"], None
    assert st == 400


def test_cuenta_nueva_es_inerte_y_se_verifica_sola(app):
    from tests.conftest import World
    ctx, c = app
    w = World(ctx, c)
    st, r = c.post("/api/auth/register-owner", {"name": "Lucía Romero", "login": "lucia", "secret": "secreto123"})
    tok = r["token"]
    st, r = c.post("/api/owner/units", {"label": "U1", "route": "R"}, tok)
    assert st == 403 and r["error"]["code"] == "owner_not_verified"
    assert c.get("/api/owner/settings", tok)[1]["verification"]["status"] == "incomplete"
    st, r = c.put("/api/owner/settings", {"clabe": "123456789012345678", "peyApiKey": "pey_key_12345678"}, tok)
    assert st == 400  # dígito de control incorrecto: ni siquiera llega a pey
    st, s = c.put("/api/owner/settings", {"clabe": make_clabe(), "peyApiKey": "pey_key_12345678"}, tok)
    assert s["verification"]["status"] == "verified" and s["peyKeyHint"] == "••••5678" and s["peyConfigured"]
    assert "peyApiKey" not in s
    assert c.post("/api/owner/units", {"label": "U1", "route": "R"}, tok)[0] == 201


def test_roles_separados(world):
    c, w = world.c, world
    assert c.get("/api/owner/units")[0] == 401
    assert c.get("/api/owner/units", w.dtok)[0] == 403
    assert c.get("/api/driver/shift", w.otok)[0] == 403
    assert c.post("/api/auth/login", {"login": "lucia", "secret": "secreto123", "role": "driver"})[0] == 401
    assert c.post("/api/auth/login", {"login": "lucia", "secret": "mala", "role": "owner"})[0] == 401
    st, r = c.post("/api/auth/login", {"login": "lucia", "secret": "secreto123", "role": "owner"})
    assert st == 200 and c.get("/api/auth/me", r["token"])[1]["user"]["login"] == "lucia"


def test_sin_chofer_en_ruta_no_se_puede_pagar(world):
    c = world.c
    st, info = c.get(f"/api/public/units/{world.unit['code']}")
    assert st == 200 and info["inService"] is False and info["acceptsPayments"] is False
    st, r = world.charge()
    assert st == 409 and r["error"]["code"] == "unit_not_in_service"
    world.start_shift()
    info = c.get(f"/api/public/units/{world.unit['code']}")[1]
    assert info["inService"] and info["acceptsPayments"] and info["fareCents"] == 1200 and info["payeeName"] is None


def test_chofer_abre_turno_pasajero_paga_y_dueno_ve_cuadre(world):
    c = world.c
    world.start_shift()
    assert c.post("/api/driver/shift", {"unitId": world.unit["id"]}, world.dtok)[0] == 409  # ya tiene uno abierto
    st, ch = world.charge()
    assert st == 201 and ch["status"] == "pending" and ch["qrPayload"].startswith("codi-mock://") and ch["amountCents"] == 1200
    assert "ownerId" not in ch and "driverId" not in ch
    assert c.get("/api/driver/shift/payments", world.dtok, query={"afterSeq": "0"})[1]["payments"] == []
    paid = world.pay(ch["id"])
    assert paid["paidAt"] and paid["tripFinishedAt"] is None

    st, p = c.get("/api/driver/shift/payments", world.dtok, query={"afterSeq": "0"})
    assert [(x["seq"], x["amountCents"], x["id"]) for x in p["payments"]] == [(1, 1200, ch["id"])] and p["latestSeq"] == 1
    assert c.get("/api/driver/shift/payments", world.dtok, query={"afterSeq": "1"})[1]["payments"] == []
    sh = c.get("/api/driver/shift", world.dtok)[1]
    assert sh["totals"] == {"count": 1, "amountCents": 1200} and sh["latestSeq"] == 1 and sh["recent"][0]["id"] == ch["id"]

    live = c.get("/api/owner/live", world.otok)[1]["shifts"]
    assert live[0]["driver"]["name"] == "Juan Pérez" and live[0]["count"] == 1 and live[0]["amountCents"] == 1200

    day = today_mx()
    s = c.get("/api/owner/reports/summary", world.otok, query={"date": day})[1]
    assert s["totalCents"] == 1200 and s["count"] == 1 and len(s["hourly"]) == 24
    assert s["byDriver"] == [{"id": world.driver["id"], "name": "Juan Pérez", "totalCents": 1200, "count": 1}]
    assert s["byUnit"][0]["name"] == "Unidad 14"
    h = c.get("/api/owner/charges", world.otok, query={"date": day})[1]
    assert h["total"] == 1 and h["items"][0]["unitLabel"] == "Unidad 14" and h["items"][0]["driverName"] == "Juan Pérez"
    assert c.get("/api/owner/reports/summary", world.otok, query={"date": "2026-02-30"})[0] == 400
    assert c.get("/api/owner/charges", world.otok, query={"date": day, "unitId": "999"})[1]["total"] == 0


def test_consecutivos_sin_saltos_y_cobro_pagado_una_sola_vez(world):
    world.start_shift()
    ids = [world.charge()[1]["id"] for _ in range(4)]
    clock.advance(seconds=7)
    ch = world.ctx.repos["charges"]
    for i in ids:
        ch.pay(i)
    ch.pay(ids[0])  # idempotente
    ch.pay(ids[0])
    p = world.c.get("/api/driver/shift/payments", world.dtok, query={"afterSeq": "0"})[1]
    assert [x["seq"] for x in p["payments"]] == [1, 2, 3, 4]
    assert world.c.get("/api/driver/shift", world.dtok)[1]["totals"]["count"] == 4


def test_cerrar_turno_vence_pendientes_y_cierra_viajes(world):
    c = world.c
    world.start_shift()
    ptok = world.passenger()
    paid_id = world.charge(ptok)[1]["id"]
    world.pay(paid_id)
    pending_id = world.charge()[1]["id"]
    trip = c.get("/api/passenger/trip", ptok)[1]["trip"]
    assert trip["id"] == paid_id and trip["tripFinishedAt"] is None
    st, summary = c.delete("/api/driver/shift", world.dtok)
    assert st == 200 and summary["totals"]["count"] == 1
    assert c.get("/api/driver/shift", world.dtok)[1]["shift"] is None
    assert c.get("/api/passenger/trip", ptok)[1]["trip"] is None
    done = c.get(f"/api/public/charges/{paid_id}")[1]
    assert done["tripEndReason"] == "driver_shift_ended" and done["tripFinishedAt"]
    assert c.get(f"/api/public/charges/{pending_id}")[1]["status"] == "expired"
    assert world.charge()[1]["error"]["code"] == "unit_not_in_service"
    assert c.get("/api/public/routes/live")[1]["buses"] == []


def test_pasajero_con_cuenta_historial_viaje_y_cuenta_vinculada(world):
    c = world.c
    world.start_shift()
    ptok = world.passenger()
    assert c.get("/api/passenger/me", ptok)[1]["account"] is None
    assert c.put("/api/passenger/account", {"holder": "Ana", "phone": "55123", "bank": "BBVA"}, ptok)[0] == 400
    acc = c.put("/api/passenger/account", {"holder": "Ana Pasajera", "phone": "5512345678", "bank": "BBVA"}, ptok)[1]["account"]
    assert acc["phone"] == "••••••5678"
    a_id = world.charge(ptok)[1]["id"]
    anon_id = world.charge()[1]["id"]
    world.pay(a_id)
    world.pay(anon_id)
    h = c.get("/api/passenger/payments", ptok)[1]
    assert [p["id"] for p in h["payments"]] == [a_id] and h["monthCents"] == 1200
    assert h["payments"][0]["tripStatus"] == "active" and h["payments"][0]["unitLabel"] == "Unidad 14"
    assert c.post("/api/public/charges/" + a_id + "/finish")[1]["tripFinishedAt"]
    assert c.get("/api/passenger/trip", ptok)[1]["trip"] is None
    assert c.get("/api/passenger/payments", ptok)[1]["payments"][0]["tripStatus"] == "finished"
    pend = world.charge()[1]["id"]
    st, r = c.post(f"/api/public/charges/{pend}/finish")
    assert st == 409 and r["error"]["code"] == "trip_not_paid"
    assert c.delete("/api/passenger/account", ptok)[0] == 204
    assert c.get("/api/driver/shift", ptok)[0] == 403 and c.get("/api/passenger/me", world.otok)[0] == 403


def test_cobro_pendiente_vencido_se_ve_como_vencido_y_tokens_ajenos_no_rompen(world):
    c = world.c
    world.start_shift()
    ch = world.charge("token.invalido.xx")[1]
    assert ch["status"] == "pending"
    ptok = world.passenger()
    hid = world.charge(ptok)[1]["id"]
    clock.advance(seconds=3)
    assert c.get(f"/api/public/charges/{hid}")[1]["status"] == "pending"
    clock.advance(seconds=400)  # vence (y el demo no concilia vencidos)
    # el demo "paga" por tiempo transcurrido: se consulta el estado con el demo apagado para ver el vencimiento local
    ctx = world.ctx
    ctx.pey.get("demo").pay_delay_ms = 10 ** 12
    assert c.get(f"/api/public/charges/{hid}")[1]["status"] == "expired"
    assert c.get("/api/passenger/payments", ptok)[1]["payments"][0]["status"] == "expired"
    assert c.get("/api/public/charges/no-es-uuid")[0] == 400
    assert c.get("/api/public/charges/6f1f3a58-3c4b-4a8e-9a3c-0b8f2a1d9e77")[0] == 404
    assert c.get("/api/public/units/12")[0] == 400 and c.get("/api/public/units/999999")[0] == 404


def test_unidad_desactivada_y_validaciones_de_ids(world):
    c = world.c
    st, u = c.patch(f"/api/owner/units/{world.unit['id']}", {"active": False}, world.otok)
    assert st == 200 and u["active"] is False
    assert c.get(f"/api/public/units/{world.unit['code']}")[0] == 404
    assert c.patch("/api/owner/units/99999999999", {"active": True}, world.otok)[0] == 400
    assert c.patch("/api/owner/units/777", {"active": True}, world.otok)[0] == 404
    assert c.post("/api/owner/units", {"label": "x", "route": "R", "fareCents": 5}, world.otok)[0] == 400
    assert c.post("/api/owner/units", {"label": "x"}, world.otok)[1]["error"]["details"][0]["mensaje"] == "Elige una ruta."


def test_foto_de_perfil(world):
    import base64
    c = world.c
    assert c.get("/api/auth/avatar", world.otok)[1] == {"avatar": None}
    png = b"\x89PNG\r\n\x1a\n" + b"x" * 50
    uri = "data:image/png;base64," + base64.b64encode(png).decode()
    st, r = c.put("/api/auth/avatar", {"image": uri}, world.otok)
    assert st == 200 and r["avatar"] == uri
    assert c.get("/api/auth/avatar", world.otok)[1]["avatar"] == uri
    assert c.get("/api/auth/avatar", world.dtok)[1]["avatar"] is None  # la foto es de cada quien
    assert c.put("/api/auth/avatar", {"image": "data:image/jpeg;base64," + base64.b64encode(png).decode()}, world.otok)[0] == 400  # tipo falso
    assert c.put("/api/auth/avatar", {"image": "hola"}, world.otok)[0] == 400
    big = "data:image/png;base64," + base64.b64encode(b"\x89PNG\r\n\x1a\n" + b"x" * (310 * 1024)).decode()
    assert c.put("/api/auth/avatar", {"image": big}, world.otok)[1]["error"]["message"].startswith("La foto pesa demasiado")
    assert c.get("/api/auth/avatar")[0] == 401
    assert c.delete("/api/auth/avatar", world.otok)[0] == 204 and c.get("/api/auth/avatar", world.otok)[1]["avatar"] is None
