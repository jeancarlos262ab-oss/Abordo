import os

import pytest
from moto import mock_aws

os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
os.environ.setdefault("AWS_ACCESS_KEY_ID", "testing")
os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "testing")


@pytest.fixture
def aws():
    with mock_aws():
        from tests.support import create_table
        yield create_table()


import json

import boto3

from abordo import clock
from abordo.clabe import control_digit
from abordo.config import Config, PeyConfig, TrustConfig
from abordo.context import build_context
from abordo.crypto import PlatformSecrets, Vault
from abordo.db import Table
from abordo.handlers import auth, driver, owner, passenger, public, webhooks


def make_clabe(prefix17="00201007777777771"):
    return prefix17 + str(control_digit(prefix17))


class _AtomicCalls:
    """DynamoDB real atiende cada petición de forma atómica; moto no es seguro entre hilos. Este envoltorio serializa SOLO la
    llamada individual (no el read-modify-write de la aplicación), así los hilos siguen entrelazándose entre una lectura y su
    escritura condicional, que es justo lo que pone a prueba los reintentos optimistas."""

    def __init__(self, inner):
        import threading
        self._inner, self._lock = inner, threading.RLock()

    def __getattr__(self, name):
        fn = getattr(self._inner, name)
        if not callable(fn):
            return fn

        def locked(*a, **kw):
            with self._lock:
                return fn(*a, **kw)
        return locked


class Client:
    """Invoca los handlers como lo haría API Gateway (evento HTTP API v2) y devuelve (status, json)."""

    ROUTERS = [auth.router, public.router, driver.router, passenger.router, owner.router, webhooks.router]

    def __init__(self, ctx, ip="1.1.1.1"):
        self.ctx, self.ip = ctx, ip

    def raw(self, method, path, body=None, token=None, query=None, headers=None, raw_body=None):
        for r in self.ROUTERS:
            if any(m == method and rx.match(path) for m, rx, *_ in r.routes):
                break
        else:
            r = auth.router
        from abordo.http import make_handler
        h = {"content-type": "application/json", **(headers or {})}
        if token:
            h["authorization"] = f"Bearer {token}"
        event = {"rawPath": path, "headers": h, "queryStringParameters": query,
                 "body": raw_body if raw_body is not None else (json.dumps(body) if body is not None else None),
                 "requestContext": {"http": {"method": method, "sourceIp": self.ip}}}
        return make_handler(r, lambda: self.ctx)(event)

    def call(self, method, path, body=None, token=None, query=None, **kw):
        res = self.raw(method, path, body, token, query, **kw)
        return res["statusCode"], json.loads(res["body"]) if res.get("body") else None

    def get(self, p, token=None, **kw): return self.call("GET", p, token=token, **kw)
    def post(self, p, body=None, token=None, **kw): return self.call("POST", p, body if body is not None else {}, token, **kw)
    def put(self, p, body=None, token=None, **kw): return self.call("PUT", p, body, token, **kw)
    def patch(self, p, body=None, token=None, **kw): return self.call("PATCH", p, body, token, **kw)
    def delete(self, p, token=None, **kw): return self.call("DELETE", p, token=token, **kw)


@pytest.fixture
def make_app(aws):
    """Fábrica de apps con configuración ajustable. La limpieza del reloj va aparte."""
    kms = boto3.client("kms")
    key_id = kms.create_key()["KeyMetadata"]["KeyId"]

    def build(pey=None, **cfg):
        pey_cfg = cfg.pop("pey_cfg", PeyConfig(mode="mock", mock_pay_delay_s=6))
        config = Config(table_name=aws, pey=pey_cfg, trust=cfg.pop("trust", TrustConfig()), kms_key_id=key_id, **cfg)
        ctx = build_context(config, db=Table(aws, client=_AtomicCalls(boto3.client('dynamodb'))), pey=pey, vault=Vault(kms, key_id, cache_s=0), secrets=PlatformSecrets("m" * 40))
        return ctx, Client(ctx)
    yield build
    clock.set_now(None)


@pytest.fixture
def app(make_app):
    return make_app()


class World:
    """Datos de ejemplo: un dueño verificado con una unidad, un chofer y un pasajero."""

    def __init__(self, ctx, c):
        self.ctx, self.c = ctx, c

    def register_owner(self, login="lucia", name="Lucía Romero", key="pey_key_12345678", clabe=None, business=None):
        st, r = self.c.post("/api/auth/register-owner", {"name": name, "login": login, "secret": "secreto123"})
        assert st == 201, r
        tok = r["token"]
        body = {"clabe": clabe or make_clabe(), "peyApiKey": key}
        if business:
            body["businessName"] = business
        st, s = self.c.put("/api/owner/settings", body, tok)
        assert st == 200, s
        return tok, r["user"], s

    def setup(self):
        self.otok, self.owner, s = self.register_owner()
        assert s["verification"]["status"] == "verified", s
        st, self.unit = self.c.post("/api/owner/units", {"label": "Unidad 14", "route": "Ruta 52", "fareCents": 1200}, self.otok)
        assert st == 201, self.unit
        st, self.driver = self.c.post("/api/owner/drivers", {"name": "Juan Pérez", "login": "juan", "pin": "483920"}, self.otok)
        assert st == 201, self.driver
        st, r = self.c.post("/api/auth/login", {"login": self.driver["login"], "secret": "483920", "role": "driver"})
        assert st == 200, r
        self.dtok = r["token"]
        return self

    def start_shift(self):
        st, r = self.c.post("/api/driver/shift", {"unitId": self.unit["id"]}, self.dtok)
        assert st == 201, r
        return r

    def passenger(self, login="pasajero1"):
        st, r = self.c.post("/api/auth/register-passenger", {"name": "Ana Pasajera", "login": login, "secret": "secreto123"})
        assert st == 201, r
        return r["token"]

    def charge(self, token=None, body=None):
        return self.c.post(f"/api/public/units/{self.unit['code']}/charges", body or {}, token)

    def pay(self, charge_id):
        clock.advance(seconds=7)  # el pey de demostración "paga" a los 6 s
        st, r = self.c.get(f"/api/public/charges/{charge_id}")
        assert st == 200 and r["status"] == "paid", r
        return r


@pytest.fixture
def world(app):
    ctx, c = app
    return World(ctx, c).setup()
