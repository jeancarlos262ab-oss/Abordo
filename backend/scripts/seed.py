"""Datos de ejemplo para la base: un dueño verificado con rutas, unidades, choferes, pasajeros y cobros de varios días.
Sirve para ver las listas paginadas y los reportes con volumen.

  Contra tu tabla real (usa tus credenciales de AWS y las mismas variables que las Lambdas):
      TABLE_NAME=<tabla> KMS_KEY_ID=<llave> SECRET_ARN=<secreto> STAGE=dev python -m scripts.seed
  En memoria (moto), para probar el script sin tocar AWS:
      python -m scripts.seed --moto

Todo es modo demo (sin dinero real). Entra a la app como dueño con  demo.dueno / demo1234  (choferes: chofer01…, PIN 482916;
pasajeros: pasajero1…, clave demo1234). Si el dueño ya existe el script no hace nada. Se niega a correr con STAGE=prod."""
import argparse
import os
import random
import sys
import uuid
from datetime import datetime, timedelta, timezone

from abordo import clock

OWNER, SECRET, PIN = "demo.dueno", "demo1234", "482916"
N_UNITS, N_DRIVERS, DAYS = 35, 35, 6
MX = timezone(timedelta(hours=-6))  # hora de México (sin horario de verano)

ROUTES = [
    ("Ruta 52 Indios Verdes – Centro", [(19.4958, -99.1177), (19.4690, -99.1400), (19.4326, -99.1332)]),
    ("Ruta 17 Taxqueña – Zócalo", [(19.3440, -99.1430), (19.3900, -99.1500), (19.4326, -99.1332)]),
    ("Ruta 8 Tacubaya – Polanco", [(19.4020, -99.1870), (19.4210, -99.1900), (19.4340, -99.1950)]),
    ("Ruta 33 Observatorio – Reforma", [(19.3980, -99.2000), (19.4200, -99.1750), (19.4270, -99.1670)]),
]


def seed(ctx, rng=None) -> dict:
    rng = rng or random.Random(7)
    users, units, charges, shifts, passengers = (ctx.repos[k] for k in ("users", "units", "charges", "shifts", "passengers"))
    if users.find_by_login(OWNER):
        print(f"Ya existe '{OWNER}': no se agregó nada.")
        return {}
    owner = ctx.auth.register_owner({"name": "Lucía Romero", "login": OWNER, "secret": SECRET})["user"]
    oid = owner["id"]

    # Cobro: datos completos y verificados (en demo la verificación es automática con la llave simulada).
    from abordo.clabe import control_digit
    make_clabe = lambda: "00201007777777771" + str(control_digit("00201007777777771"))  # CLABE válida de ejemplo
    s = ctx.owners.save_settings(oid, {"businessName": "Combis Lucía", "clabe": make_clabe(), "peyApiKey": "pey_demo_llave_" + uuid.uuid4().hex[:10]}, "demo")
    assert s["verification"]["status"] == "verified", s

    route_ids = []
    for name, pts in ROUTES:
        r = ctx.owners.create_route(oid, {"name": name, "points": [{"lat": a, "lng": b, "name": n} for (a, b), n in zip(pts, ("Inicio", "Parada", "Fin"))], "routePath": None})
        route_ids.append((r["id"], name))

    # Por repositorio: la cuenta nueva tiene tope de unidades y aquí queremos volumen.
    unit_rows = []
    for i in range(1, N_UNITS + 1):
        rid, rname = route_ids[(i - 1) % len(route_ids)]
        unit_rows.append(units.create(oid, f"Unidad {i:02d}", rname, rid, rng.choice([1000, 1200, 1300, 1500])))
    if N_UNITS > 3:  # algunas apagadas
        for u in unit_rows[-3:]:
            units.update(u["id"], active=False)

    drivers = [ctx.owners.create_driver(oid, {"name": f"Chofer {i:02d} {rng.choice(['Pérez', 'Gómez', 'Ruiz', 'Soto', 'Mena'])}", "login": f"chofer{i:02d}", "pin": PIN})
               for i in range(1, N_DRIVERS + 1)]
    for d in drivers[5:8]:
        ctx.owners.update_driver(oid, d["id"], {"active": False})  # sin acceso
    for d, u in zip(drivers[:12], unit_rows[:12]):
        users.set_assigned_unit(d["id"], u["id"])

    pax = []
    for i in range(1, 4):
        p = ctx.auth.register_passenger({"name": f"Pasajero {i}", "login": f"pasajero{i}", "secret": SECRET})["user"]
        ctx.passengers.link_account({"id": p["id"]}, {"holder": f"Pasajero {i}", "phone": f"55100000{i:02d}", "bank": "BBVA"})
        pax.append(p)

    def make_paid(unit, driver, shift_id, passenger):
        cid = str(uuid.uuid4())
        charges.insert({"id": cid, "ownerId": oid, "unitId": unit["id"], "shiftId": shift_id, "driverId": driver["id"],
                        "passengerId": passenger["id"] if passenger else None, "amountCents": unit["fareCents"], "expiresAt": clock.plus(minutes=6)})
        charges.pay(cid)

    active_units = unit_rows[:-3]
    active_drivers = [d for i, d in enumerate(drivers) if not 5 <= i < 8]
    n = 0
    try:
        # Días anteriores: cobros sueltos repartidos de 6:00 a 21:00 (hora de México), sin turno abierto.
        today = datetime.now(MX).date()
        for back in range(DAYS, 0, -1):
            day = today - timedelta(days=back)
            for _ in range(rng.randint(25, 45)):
                t = datetime(day.year, day.month, day.day, rng.randint(6, 20), rng.randint(0, 59), rng.randint(0, 59), tzinfo=MX)
                clock.set_now(t.astimezone(timezone.utc))
                make_paid(rng.choice(active_units), rng.choice(active_drivers), None, rng.choice([None, None, *pax]))
                n += 1
    finally:
        clock.set_now(None)

    # Hoy: tres choferes con turno abierto y sus cobros (se ven en el panel en vivo).
    for d, u in zip(active_drivers[:3], active_units[:3]):
        sh = shifts.start(oid, d["id"], u["id"])
        for _ in range(rng.randint(4, 9)):
            make_paid(u, d, sh["id"], rng.choice([None, *pax]))
            n += 1
    out = {"ownerId": oid, "units": N_UNITS, "drivers": N_DRIVERS, "routes": len(ROUTES), "passengers": len(pax), "charges": n}
    print("Listo:", out, f"\nEntra como dueño con {OWNER} / {SECRET}")
    return out


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--moto", action="store_true", help="en memoria con moto (no toca AWS)")
    a = ap.parse_args(argv)
    if os.environ.get("STAGE", "dev") == "prod":
        sys.exit("Me niego a sembrar datos de ejemplo en producción (STAGE=prod).")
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
            seed(ctx)
            print("Unidades pág. 1:", len(ctx.owners.list_units(ctx.repos["users"].find_by_login(OWNER)["id"], 30)["units"]), "de",
                  ctx.owners.list_units(ctx.repos["users"].find_by_login(OWNER)["id"], 30)["total"])
        return
    from abordo.context import build_context
    from abordo.config import load_config
    seed(build_context(load_config()))


if __name__ == "__main__":
    main()
