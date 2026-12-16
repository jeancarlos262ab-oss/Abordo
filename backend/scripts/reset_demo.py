"""BORRA TODA la tabla de DynamoDB y la deja con unos pocos datos de prueba listos para usar en la app (modo DEMO).

Deja: 1 dueño con la cuenta de cobro ya verificada, 2 rutas, 3 unidades (con su código de QR), 3 choferes, 3 pasajeros
con su banco vinculado y, si no pasas --sin-historial, unos cobros de los últimos 3 días para que el cuadre del dueño no
salga vacío. NO deja turnos abiertos: el chofer los abre desde la app.

  Contra tu tabla real (usa tus credenciales de AWS y las mismas variables que las Lambdas):
      TABLE_NAME=<tabla> KMS_KEY_ID=<llave> SECRET_ARN=<secreto> STAGE=dev python -m scripts.reset_demo
      (agrega --yes para no tener que escribir el nombre de la tabla al confirmar)
  En memoria (moto), para probar el script sin tocar AWS:
      python -m scripts.reset_demo --moto

Se niega a correr con STAGE=prod. Cierra sesión en los celulares antes de probar: las sesiones viejas siguen apuntando a ids
que ahora pertenecen a otros usuarios (los ids vuelven a empezar en 1)."""
import argparse
import os
import random
import sys
import time
import uuid
from datetime import datetime, timedelta, timezone

from abordo import clock

OWNER_LOGIN, PASSWORD, PIN = "demo.dueno", "demo1234", "482916"
MX = timezone(timedelta(hours=-6))  # hora de México (sin horario de verano)

ROUTES = [
    ("Ruta 52 Indios Verdes – Centro", [(19.4958, -99.1177), (19.4690, -99.1400), (19.4326, -99.1332)]),
    ("Ruta 17 Taxqueña – Zócalo", [(19.3440, -99.1430), (19.3900, -99.1500), (19.4326, -99.1332)]),
]
# (nombre de la unidad, índice de ruta, pasaje en centavos)
UNITS = [("Unidad 01", 0, 1200), ("Unidad 02", 0, 1000), ("Unidad 03", 1, 1500)]
DRIVERS = ["Carlos Pérez", "Ana Gómez", "Luis Ruiz"]
PASSENGERS = ["Pasajero Uno", "Pasajero Dos", "Pasajero Tres"]
HISTORY_DAYS = 3


# --------------------------------------------------------------------------------------------------------------- borrar
def count_items(db) -> int:
    total, kw = 0, dict(TableName=db.name, Select="COUNT")
    while True:
        r = db.c.scan(**kw)
        total += r["Count"]
        if not r.get("LastEvaluatedKey"):
            return total
        kw["ExclusiveStartKey"] = r["LastEvaluatedKey"]


def wipe(db) -> int:
    """Borra TODOS los ítems de la tabla (incluidos los contadores de ids). Devuelve cuántos borró."""
    deleted, kw = 0, dict(TableName=db.name, ProjectionExpression="pk, sk", ConsistentRead=True)
    while True:
        r = db.c.scan(**kw)
        items = r.get("Items", [])
        for i in range(0, len(items), 25):
            pending = [{"DeleteRequest": {"Key": {"pk": it["pk"], "sk": it["sk"]}}} for it in items[i:i + 25]]
            for attempt in range(8):
                resp = db.c.batch_write_item(RequestItems={db.name: pending})
                pending = resp.get("UnprocessedItems", {}).get(db.name)
                if not pending:
                    break
                time.sleep(0.2 * 2 ** attempt)
            else:
                raise RuntimeError("DynamoDB no aceptó todos los borrados; vuelve a correr el script.")
        deleted += len(items)
        if not r.get("LastEvaluatedKey"):
            return deleted
        kw["ExclusiveStartKey"] = r["LastEvaluatedKey"]


# --------------------------------------------------------------------------------------------------------------- sembrar
def seed(ctx, with_history: bool = True, rng=None) -> dict:
    from abordo.clabe import control_digit

    rng = rng or random.Random(7)
    users, units, charges = ctx.repos["users"], ctx.repos["units"], ctx.repos["charges"]
    if users.find_by_login(OWNER_LOGIN):
        raise RuntimeError("La tabla no quedó vacía: ya existe el dueño de prueba.")

    owner = ctx.auth.register_owner({"name": "Lucía Romero", "login": OWNER_LOGIN, "secret": PASSWORD})["user"]
    oid = owner["id"]

    # Datos de cobro completos; en modo demo la verificación con pey es automática (llave simulada).
    clabe = "00201007777777771" + str(control_digit("00201007777777771"))  # CLABE válida de ejemplo
    s = ctx.owners.save_settings(oid, {"businessName": "Combis Lucía", "clabe": clabe,
                                       "peyApiKey": "pey_demo_llave_" + uuid.uuid4().hex[:10]}, "demo")
    if s["verification"]["status"] != "verified":
        raise RuntimeError(f"La cuenta de cobro del dueño no quedó verificada: {s['verification']}")

    routes = []
    for name, pts in ROUTES:
        r = ctx.owners.create_route(oid, {"name": name, "routePath": None, "points": [
            {"lat": a, "lng": b, "name": n} for (a, b), n in zip(pts, ("Inicio", "Parada", "Fin"))]})
        routes.append((r["id"], name))

    # Por repositorio: la cuenta nueva tiene tope de unidades y aquí no queremos toparlo.
    unit_rows = [units.create(oid, label, routes[ri][1], routes[ri][0], fare) for label, ri, fare in UNITS]

    drivers = []
    for i, name in enumerate(DRIVERS, 1):
        d = ctx.owners.create_driver(oid, {"name": name, "login": f"chofer{i:02d}", "pin": PIN})
        users.set_assigned_unit(d["id"], unit_rows[i - 1]["id"])
        drivers.append(d)

    pax = []
    for i, name in enumerate(PASSENGERS, 1):
        p = ctx.auth.register_passenger({"name": name, "login": f"pasajero{i}", "secret": PASSWORD})["user"]
        ctx.passengers.link_account({"id": p["id"]}, {"holder": name, "phone": f"55100000{i:02d}", "bank": "BBVA"})
        pax.append(p)

    n = 0
    if with_history:
        def make_paid(unit, driver, passenger):
            cid = str(uuid.uuid4())
            charges.insert({"id": cid, "ownerId": oid, "unitId": unit["id"], "shiftId": None, "driverId": driver["id"],
                            "passengerId": passenger["id"] if passenger else None, "amountCents": unit["fareCents"],
                            "expiresAt": clock.plus(minutes=6)})
            charges.pay(cid)

        try:
            today = datetime.now(MX).date()
            for back in range(HISTORY_DAYS, 0, -1):
                day = today - timedelta(days=back)
                for _ in range(rng.randint(8, 14)):
                    t = datetime(day.year, day.month, day.day, rng.randint(6, 20), rng.randint(0, 59), rng.randint(0, 59), tzinfo=MX)
                    clock.set_now(t.astimezone(timezone.utc))
                    k = rng.randrange(len(unit_rows))
                    make_paid(unit_rows[k], drivers[k], rng.choice([None, None, *pax]))
                    n += 1
        finally:
            clock.set_now(None)

    return {"owner": (OWNER_LOGIN, PASSWORD), "drivers": [(d["login"], PIN) for d in drivers],
            "passengers": [(f"pasajero{i}", PASSWORD) for i in range(1, len(pax) + 1)],
            "units": [(u["label"], u["code"], u["fareCents"]) for u in unit_rows], "charges": n}


def report(out: dict) -> None:
    print("\nListo. Todo está en modo DEMO (pagos simulados). Usuarios para probar:\n")
    print(f"  DUEÑO      usuario: {out['owner'][0]:<12} contraseña: {out['owner'][1]}")
    for login, pin in out["drivers"]:
        print(f"  CHOFER     usuario: {login:<12} PIN: {pin}")
    for login, pw in out["passengers"]:
        print(f"  PASAJERO   usuario: {login:<12} contraseña: {pw}")
    print("\n  Unidades (el código va debajo del QR; el chofer N maneja la unidad N):")
    for label, code, fare in out["units"]:
        print(f"    {label}: código {code}, pasaje ${fare / 100:.2f}")
    print(f"\n  Cobros de ejemplo de días anteriores: {out['charges']}")


# --------------------------------------------------------------------------------------------------------------- main
def reset(ctx, *, with_history=True, confirm=None) -> dict:
    """Borra y siembra. `confirm(n, tabla)` debe devolver True para seguir (None = sin preguntar)."""
    db = ctx.db
    n = count_items(db)
    if confirm and not confirm(n, db.name):
        sys.exit("Cancelado: no se borró nada.")
    print(f"Borrando {n} ítems de '{db.name}'…")
    print(f"Borrados {wipe(db)}. Sembrando datos de prueba…")
    return seed(ctx, with_history)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--moto", action="store_true", help="en memoria con moto (no toca AWS)")
    ap.add_argument("--yes", action="store_true", help="no pedir confirmación antes de borrar")
    ap.add_argument("--sin-historial", action="store_true", help="no crear cobros de días anteriores")
    a = ap.parse_args(argv)
    if os.environ.get("STAGE", "dev") == "prod":
        sys.exit("Me niego a borrar la base en producción (STAGE=prod).")

    def ask(n, table):
        if a.yes:
            return True
        print(f"Esto BORRARÁ los {n} ítems de la tabla '{table}' y no se puede deshacer.")
        return input(f"Escribe el nombre de la tabla ({table}) para continuar: ").strip() == table

    if a.moto:
        os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")
        os.environ.setdefault("AWS_ACCESS_KEY_ID", "testing")
        os.environ.setdefault("AWS_SECRET_ACCESS_KEY", "testing")
        import boto3
        from moto import mock_aws
        from abordo.config import Config, PeyConfig
        from abordo.context import build_context
        from abordo.crypto import PlatformSecrets, Vault
        from abordo.db import Table
        from tests.support import create_table
        with mock_aws():
            table = create_table()
            kms = boto3.client("kms")
            key = kms.create_key()["KeyMetadata"]["KeyId"]
            cfg = Config(table_name=table, kms_key_id=key, pey=PeyConfig(mode="mock"))
            ctx = build_context(cfg, db=Table(table), vault=Vault(kms, key, cache_s=0), secrets=PlatformSecrets("m" * 40))
            # Datos "viejos" para comprobar que el borrado funciona
            ctx.auth.register_owner({"name": "Usuario viejo", "login": "viejo", "secret": "clave1234"})
            ctx.auth.register_passenger({"name": "Otro viejo", "login": "viejo2", "secret": "clave1234"})
            out = reset(ctx, with_history=not a.sin_historial, confirm=None)
            report(out)
            assert ctx.repos["users"].find_by_login("viejo") is None, "el usuario viejo debería haberse borrado"
            assert ctx.auth.login({"login": OWNER_LOGIN, "secret": PASSWORD, "role": "owner"})["token"]
            assert ctx.auth.login({"login": "chofer01", "secret": PIN, "role": "driver"})["token"]
            assert ctx.auth.login({"login": "pasajero1", "secret": PASSWORD, "role": "passenger"})["token"]
            print("\nComprobado en moto: viejo borrado y los 3 roles pueden entrar.")
        return

    from abordo.config import load_config
    from abordo.context import build_context
    report(reset(build_context(load_config()), with_history=not a.sin_historial, confirm=ask))


if __name__ == "__main__":
    main()
