"""Paginación (limit/offset/total/hasMore) de las listas del dueño y del historial del pasajero."""
from abordo import clock


def _page(c, path, tok, key, **q):
    st, r = c.get(path, tok, query={k: str(v) for k, v in q.items()})
    assert st == 200, r
    return r, [x["id"] for x in r[key]]


def _drivers(world, n):
    for i in range(n):
        assert world.c.post("/api/owner/drivers", {"name": f"Chofer {i:02d}", "login": f"chofer{i:02d}", "pin": "483920"}, world.otok)[0] == 201


def test_choferes_paginados_recorren_todo_sin_repetir(world):
    _drivers(world, 6)  # + Juan = 7
    full, ids = _page(world.c, "/api/owner/drivers", world.otok, "drivers")
    assert full["total"] == 7 and full["hasMore"] is False and full["activeCount"] == 7  # sin limit: todo, como antes
    seen, offset = [], 0
    while True:
        r, page = _page(world.c, "/api/owner/drivers", world.otok, "drivers", limit=3, offset=offset)
        assert r["total"] == 7 and len(page) <= 3
        seen += page
        if not r["hasMore"]:
            break
        offset += 3
    assert seen == ids and len(set(seen)) == 7


def test_unidades_paginadas_y_conteo_de_activas_es_global(world):
    for i in range(4):
        world.ctx.repos["units"].create(world.owner["id"], f"Extra {i}", "R", None, 1200)  # por repo: la cuenta nueva tiene tope de unidades
    world.c.patch(f"/api/owner/units/{world.unit['id']}", {"active": False}, world.otok)
    r, page = _page(world.c, "/api/owner/units", world.otok, "units", limit=2)
    assert r["total"] == 5 and r["hasMore"] is True and len(page) == 2
    assert r["activeCount"] == 4  # cuenta todas las activas, no solo las de esta página
    r, page = _page(world.c, "/api/owner/units", world.otok, "units", limit=2, offset=4)
    assert len(page) == 1 and r["hasMore"] is False
    r, page = _page(world.c, "/api/owner/units", world.otok, "units", limit=2, offset=10)
    assert page == [] and r["hasMore"] is False


def test_rutas_paginadas(world):
    pts = [{"lat": 19.43, "lng": -99.13}, {"lat": 19.44, "lng": -99.14}]
    for i in range(3):
        assert world.c.post("/api/owner/routes", {"name": f"Ruta {i}", "points": pts}, world.otok)[0] == 201
    r, page = _page(world.c, "/api/owner/routes", world.otok, "routes", limit=2)
    assert r["total"] == 3 and r["hasMore"] is True and len(page) == 2
    assert len(_page(world.c, "/api/owner/routes", world.otok, "routes", limit=2, offset=2)[1]) == 1


def test_parametros_invalidos_se_rechazan(world):
    for q in ({"limit": 0}, {"limit": 101}, {"limit": "x"}, {"offset": -1}):
        assert world.c.get("/api/owner/drivers", world.otok, query={k: str(v) for k, v in q.items()})[0] == 400


def test_historial_de_cobros_del_dia_con_has_more(world):
    world.start_shift()
    ids = []
    for _ in range(3):
        cid = world.charge()[1]["id"]
        world.pay(cid)
        ids.append(cid)
    r = world.c.get("/api/owner/charges", world.otok, query={"limit": "2"})[1]
    assert r["total"] == 3 and r["hasMore"] is True and len(r["items"]) == 2
    r2 = world.c.get("/api/owner/charges", world.otok, query={"limit": "2", "offset": "2"})[1]
    assert r2["hasMore"] is False and len(r2["items"]) == 1
    assert {x["id"] for x in r["items"]} | {x["id"] for x in r2["items"]} == set(ids)


def test_pagos_del_pasajero_paginados_y_total_del_mes_no_depende_de_la_pagina(world):
    ptok = world.passenger()
    pid = world.ctx.repos["users"].find_by_login("pasajero1")["id"]
    ids = []
    for i in range(5):
        clock.advance(seconds=30)
        cid = f"c{i}"
        world.ctx.repos["charges"].insert({"id": cid, "ownerId": world.owner["id"], "unitId": world.unit["id"], "passengerId": pid,
                                           "amountCents": 1200, "expiresAt": clock.plus(minutes=5)})
        world.ctx.repos["charges"].pay(cid)
        ids.append(cid)
    r = world.c.get("/api/passenger/payments", ptok, query={"limit": "2"})[1]
    assert [p["id"] for p in r["payments"]] == ["c4", "c3"] and r["hasMore"] is True
    assert r["monthCents"] == 6000 and r["monthCount"] == 5
    r = world.c.get("/api/passenger/payments", ptok, query={"limit": "2", "offset": "2"})[1]
    assert [p["id"] for p in r["payments"]] == ["c2", "c1"] and r["hasMore"] is True and r["monthCents"] == 6000
    r = world.c.get("/api/passenger/payments", ptok, query={"limit": "2", "offset": "4"})[1]
    assert [p["id"] for p in r["payments"]] == ["c0"] and r["hasMore"] is False
