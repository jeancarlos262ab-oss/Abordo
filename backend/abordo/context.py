"""Composición de dependencias: único lugar donde se "cablea" la app. En Lambda se construye una vez
por contenedor; en pruebas se arma a mano con `build_context`."""
from dataclasses import dataclass

import boto3

from .config import Config, load_config
from .crypto import PlatformSecrets, Vault, load_platform_secrets
from .db import Table
from .pey import PeyHub, create_pey_client
from .repos.charges import ChargesRepo
from .repos.passengers import PassengersRepo
from .repos.positions import PositionsRepo
from .repos.routes import RoutesRepo
from .repos.settings import SettingsRepo
from .repos.shifts import ShiftsRepo
from .repos.trust import TrustRepo
from .repos.units import UnitsRepo
from .repos.users import UsersRepo
from .services.auth import AuthService
from .services.charge import ChargeService
from .services.owner import OwnerService
from .services.passenger import PassengerService
from .services.report import ReportService
from .services.shift import ShiftService
from .services.trust import TrustService


@dataclass
class Ctx:
    config: Config
    db: Table
    pey: object
    auth: AuthService
    owners: OwnerService
    passengers: PassengerService
    charges: ChargeService
    shifts: ShiftService
    trusts: TrustService
    reports: ReportService
    repos: dict


def build_context(config: Config, db: Table | None = None, pey=None, vault=None, secrets: PlatformSecrets | None = None) -> Ctx:
    db = db or Table(config.table_name)
    secrets = secrets or load_platform_secrets(config)
    pey = create_pey_client(config, secrets.pey_webhook_secrets) if pey is None else (pey if isinstance(pey, PeyHub) else PeyHub.wrap(pey, config))
    vault = vault or Vault(boto3.client("kms"), config.kms_key_id)
    users, units, settings = UsersRepo(db), UnitsRepo(db), SettingsRepo(db)
    routes = RoutesRepo(db, units, settings, config.public_routes_cache_s)
    shifts, passengers_repo = ShiftsRepo(db), PassengersRepo(db)
    charges_repo, trust_repo = ChargesRepo(db, config.trust.window_days, demo_in_trust=config.pey.mode != "both"), TrustRepo(db)
    positions = PositionsRepo(db, units, shifts, settings)
    auth = AuthService(users, config, secrets.jwt_key)
    owners = OwnerService(users, units, routes, settings, vault, auth, config, pey, secrets.fingerprint_key)
    passengers = PassengerService(passengers_repo, charges_repo)
    return Ctx(config=config, db=db, pey=pey, auth=auth, owners=owners, passengers=passengers,
               charges=ChargeService(charges_repo, units, routes, shifts, owners, passengers, pey, config),
               shifts=ShiftService(shifts, units, charges_repo, routes, positions, users, settings),
               trusts=TrustService(charges_repo, units, settings, trust_repo, config),
               reports=ReportService(charges_repo, shifts, positions, units, users),
               repos={"users": users, "units": units, "routes": routes, "shifts": shifts, "charges": charges_repo, "settings": settings,
                      "passengers": passengers_repo, "trust": trust_repo, "positions": positions})


_ctx: Ctx | None = None


def get_ctx() -> Ctx:
    """Contexto del contenedor Lambda (se crea en el primer uso y se reutiliza entre invocaciones)."""
    global _ctx
    if _ctx is None:
        _ctx = build_context(load_config())
    return _ctx


def set_ctx(ctx: Ctx | None) -> None:  # pruebas
    global _ctx
    _ctx = ctx
