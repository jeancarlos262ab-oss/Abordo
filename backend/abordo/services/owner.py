import re
import unicodedata

from .. import clock
from ..clabe import is_valid_clabe
from ..crypto import hmac_hex
from ..errors import AppError, UniqueViolation, bad_request, conflict, not_found
from ..names import names_match
from ..repos.units import UNSET

DRIVER_TAKEN = "Ya tienes un chofer con ese usuario. Elige otro."
MAX_ROUTES = 30

REASON_TEXT = {
    "invalid_clabe": "La CLABE no es válida. Revisa los 18 dígitos.",
    "invalid_credentials": "pey no reconoció tus llaves. Cópialas otra vez desde tu cuenta de pey.",
    "holder_mismatch": "El titular de la cuenta en pey no coincide con tu nombre ni con el nombre de tu negocio. Corrige alguno de los dos.",
    "holder_unknown": "pey no nos confirmó quién es el titular de la cuenta, así que no pudimos verificarla.",
    "key_in_use": "Esa llave de pey ya está verificada en otra cuenta de ABORDO.",
    "key_blocked": "Esa llave de pey no se puede usar en ABORDO.",
    "clabe_blocked": "Esa CLABE no se puede usar en ABORDO.",
    "pey_unavailable": "No pudimos comunicarnos con pey. Lo volvemos a intentar solos en unos minutos.",
}


def _owner_tag(login) -> str:
    """Marca corta y segura del dueño para armar usuarios de choferes: "Combis Lucía" → "combislucia"."""
    s = unicodedata.normalize("NFD", str(login or ""))
    s = "".join(c for c in s if not unicodedata.category(c).startswith("M")).lower()
    return re.sub(r"[^a-z0-9]+", "", s)[:15]


def _verification_view(s: dict) -> dict:
    """Estado que ve la app. `pending` y `rejected` bloquean el cobro igual; cambia lo que se le dice al dueño."""
    if s["suspendedAt"]:
        return {"status": "suspended", "message": "Suspendimos tu cuenta porque varios pasajeros reportaron tus unidades. Si crees que es un error, contáctanos."}
    if s["verifiedAt"]:
        return {"status": "verified", "holder": s["verifiedHolder"], "verifiedAt": s["verifiedAt"]}
    if not s["clabe"] or not s["peyKeyEnc"]:
        return {"status": "incomplete"}
    reason = s["verificationReason"]
    if not reason or reason == "pey_unavailable":
        return {"status": "pending", **({"reason": reason} if reason else {}),
                "message": REASON_TEXT[reason] if reason else "Estamos verificando tus datos con pey."}
    return {"status": "rejected", "reason": reason, "message": REASON_TEXT.get(reason, "No pudimos verificar tu cuenta.")}


class OwnerService:
    def __init__(self, users, units, routes, settings, vault, auth, config, pey, fingerprint_key: bytes):
        self.users, self.units, self.routes, self.settings = users, units, routes, settings
        self.vault, self.auth, self.config, self.pey, self.fp_key = vault, auth, config, pey, fingerprint_key

    # --- vistas -----------------------------------------------------------------------------------------------
    @staticmethod
    def _view(s):
        return {"businessName": s["businessName"], "clabe": s["clabe"], "peyConfigured": bool(s["peyKeyEnc"]), "peyKeyHint": s["peyKeyHint"],
                "verification": _verification_view(s), "assignmentMode": s["assignmentMode"]}

    @staticmethod
    def _unit_brief(u):
        return {"id": u["id"], "label": u["label"], "route": u["route"], "routeId": u["routeId"], "fareCents": u["fareCents"]} if u else None

    def _driver_view(self, d, assigned_unit=None):
        return {"id": d["id"], "name": d["name"], "login": d["login"], "active": d["active"], "assignedUnit": self._unit_brief(assigned_unit)}

    def _unit_view(self, u, assigned_driver=None):
        return {"id": u["id"], "code": u["code"], "label": u["label"], "route": u["route"], "routeId": u["routeId"], "fareCents": u["fareCents"],
                "active": u["active"], "suspended": u["suspended"], "qrContent": f"{self.config.public_base_url}/u/{u['code']}",
                "assignedDriver": {"id": assigned_driver["id"], "name": assigned_driver["name"]} if assigned_driver else None}

    @staticmethod
    def _route_view(r):
        return {k: v for k, v in r.items() if k != "ownerId"}

    # --- cobro y verificación ---------------------------------------------------------------------------------
    @staticmethod
    def can_charge_with(s) -> bool:
        """Cobrar exige datos completos Y que pey los haya verificado (cualquier cambio de CLABE o llaves quita la verificación)."""
        return bool(s["clabe"] and s["peyKeyEnc"] and s["verifiedAt"] and not s["suspendedAt"])

    def credentials_of(self, s) -> dict:
        oid = s["ownerId"]
        return {"apiKey": self.vault.decrypt(s["peyKeyEnc"], oid) if s["peyKeyEnc"] else None,
                "apiSecret": self.vault.decrypt(s["peySecretEnc"], oid) if s["peySecretEnc"] else None}

    def _key_fp(self, api_key: str) -> str:
        """Huella no reversible de la llave de pey: identifica la cuenta que recibe el dinero sin guardar la llave en claro."""
        return hmac_hex(self.fp_key, f"pey-key:{api_key}")

    def _check(self, owner, s) -> dict:
        """Revisa los datos de cobro contra pey. Devuelve el resultado; no escribe nada."""
        fail = lambda reason: {"ok": False, "reason": reason}  # noqa: E731
        if not is_valid_clabe(s["clabe"]):
            return fail("invalid_clabe")
        if self.settings.is_key_blocked(s["peyKeyFp"]):
            return fail("key_blocked")  # llave de una cuenta suspendida por reportes
        try:
            r = self.pey.verify_account(self.credentials_of(s), s["clabe"])
        except AppError:
            return fail("pey_unavailable")  # pey caído o lento: no es culpa del dueño, se reintenta
        if not r["valid"]:
            return fail("invalid_clabe" if r.get("reason") == "invalid_clabe" else "invalid_credentials")
        holder = r.get("holderName")
        if holder is not None and self.settings.is_clabe_blocked(s["clabe"]):
            return fail("clabe_blocked")
        if holder is None:
            # El demo no conoce al titular. En producción un titular sin confirmar NO es verificación, salvo decisión explícita
            # (PEY_HOLDER_CHECK=skip) porque el API de pey no lo expone: entonces basta con que la llave sea válida.
            if self.config.pey.mode == "live" and self.config.pey.holder_check != "skip":
                return fail("holder_unknown")
            return {"ok": True, "holder": None}
        if not names_match(holder, owner["name"]) and not names_match(holder, s["businessName"]):
            return fail("holder_mismatch")
        return {"ok": True, "holder": holder}

    def _verify(self, owner_id: int) -> dict:
        """Verifica si hace falta y guarda el resultado. Idempotente y seguro en paralelo."""
        s = self.settings.get(owner_id)
        if s["verifiedAt"] or s["suspendedAt"] or not s["clabe"] or not s["peyKeyEnc"]:
            return s
        owner = self.users.find_by_id(owner_id)
        if not owner or not owner["active"] or owner["role"] != "owner":
            return s
        out = self._check(owner, s)
        try:
            saved = self.settings.record_verification(owner_id, s["credRev"], out["ok"], out.get("holder"), out.get("reason"))
        except UniqueViolation:
            saved = self.settings.record_verification(owner_id, s["credRev"], False, reason="key_in_use")
        return saved or self.settings.get(owner_id)

    def get_settings(self, owner_id): return self.settings.get(owner_id)

    def settings_view(self, owner_id): return self._view(self.settings.get(owner_id))

    def save_settings(self, owner_id, d):
        key, sec = d.get("peyApiKey"), d.get("peyApiSecret")
        self.settings.save(owner_id, business_name=d.get("businessName"), clabe=d.get("clabe"),
                           pey_key_enc=self.vault.encrypt(key, owner_id) if key else None,
                           pey_secret_enc=self.vault.encrypt(sec, owner_id) if sec else None,
                           pey_key_hint=f"••••{key[-4:]}" if key else None, pey_key_fp=self._key_fp(key) if key else None)
        return self._view(self._verify(owner_id))  # verificación automática al guardar: sin aprobación manual de nadie

    def verify_now(self, owner_id): return self._view(self._verify(owner_id))

    def verify_pending(self, limit: int = 20) -> int:
        """Para el proceso periódico: verifica a los dueños pendientes. Un fallo en uno no detiene a los demás."""
        done = 0
        for oid in self.settings.list_pending_verification(limit):
            try:
                self._verify(oid)
                done += 1
            except Exception:  # noqa: BLE001  se reintenta en la siguiente vuelta
                pass
        return done

    def payee(self, owner_id):
        """Lo que el pasajero necesita saber de a quién le va a pagar: si la unidad cobra y el titular que confirmó pey."""
        s = self.settings.get(owner_id)
        return {"canCharge": self.can_charge_with(s), "holder": s["verifiedHolder"]}

    def is_verified(self, owner_id) -> bool: return bool(self.settings.get(owner_id)["verifiedAt"])

    def get_pey_credentials(self, owner_id): return self.credentials_of(self.settings.get(owner_id))

    # --- unidades ---------------------------------------------------------------------------------------------
    def list_units(self, owner_id):
        by_unit = {d["assignedUnitId"]: d for d in self.users.list_drivers(owner_id) if d["assignedUnitId"] is not None}
        return [self._unit_view(u, by_unit.get(u["id"])) for u in self.units.list(owner_id)]

    def _with_route(self, owner_id, d: dict) -> dict:
        """Si la unidad se liga a una ruta (`routeId`), el nombre de la ruta se guarda como su texto de ruta."""
        if d.get("routeId") is None:
            return d
        r = self.routes.find_owned(owner_id, d["routeId"])
        if not r:
            raise not_found("No encontramos esa ruta.")
        return {**d, "route": r["name"]}

    def create_unit(self, owner_id, d):
        # Periodo de prueba: una cuenta recién verificada tiene tope de unidades, y se amplía sola con el tiempo.
        t = self.config.trust
        since = self.settings.get(owner_id)["firstVerifiedAt"]
        if since and (clock.now() - clock.parse_iso(since)).total_seconds() < t.new_owner_days * 86400 and len(self.units.list(owner_id)) >= t.new_owner_max_units:
            raise AppError(409, "unit_limit", f"Tu cuenta es nueva y por ahora puede tener hasta {t.new_owner_max_units} unidades. El límite se quita solo con el tiempo.")
        d = self._with_route(owner_id, d)
        return self._unit_view(self.units.create(owner_id, d["label"], d["route"], d.get("routeId"), d["fareCents"]))

    def update_unit(self, owner_id, uid, d):
        if not self.units.find_owned(owner_id, uid):
            raise not_found("No encontramos esa unidad.")
        d = self._with_route(owner_id, d)
        saved = self.units.update(uid, label=d.get("label"), route=d.get("route"), route_id=d["routeId"] if "routeId" in d else UNSET,
                                  fare_cents=d.get("fareCents"), active=d.get("active"))
        holder = next((x for x in self.users.list_drivers(owner_id) if x["assignedUnitId"] == saved["id"]), None)
        return self._unit_view(saved, holder)

    # --- rutas con mapa ---------------------------------------------------------------------------------------
    def list_routes(self, owner_id): return [self._route_view(r) for r in self.routes.list(owner_id)]

    def create_route(self, owner_id, d):
        if self.routes.count(owner_id) >= MAX_ROUTES:
            raise AppError(409, "route_limit", f"Puedes tener hasta {MAX_ROUTES} rutas.")
        try:
            return self._route_view(self.routes.create(owner_id, d["name"], d["points"], d.get("routePath")))
        except UniqueViolation:
            raise conflict("Ya tienes una ruta con ese nombre.") from None

    def update_route(self, owner_id, rid, d):
        r = self.routes.find_owned(owner_id, rid)
        if not r:
            raise not_found("No encontramos esa ruta.")
        if not any(k in d for k in ("name", "points", "routePath")):
            raise bad_request("No hay nada que cambiar.")
        try:
            saved = self._route_view(self.routes.update(rid, d.get("name"), d.get("points"), d.get("routePath")))
        except UniqueViolation:
            raise conflict("Ya tienes una ruta con ese nombre.") from None
        if d.get("name") and d["name"] != r["name"]:  # las unidades ligadas guardan el nombre como texto
            self.units.rename_route(owner_id, rid, d["name"])
        return saved

    def delete_route(self, owner_id, rid):
        if not self.routes.find_owned(owner_id, rid):
            raise not_found("No encontramos esa ruta.")
        self.routes.remove(owner_id, rid)

    def public_routes(self):
        return [{k: v for k, v in r.items() if k not in ("ownerId", "active")} for r in self.routes.list_public()]

    # --- choferes ---------------------------------------------------------------------------------------------
    def list_drivers(self, owner_id):
        by_id = {u["id"]: u for u in self.units.list(owner_id)}
        return [self._driver_view(d, by_id.get(d["assignedUnitId"])) for d in self.users.list_drivers(owner_id)]

    def set_assignment_mode(self, owner_id, mode): return self._view(self.settings.set_assignment_mode(owner_id, mode))

    def assign_unit(self, owner_id, driver_id, unit_id):
        """Asigna una unidad a un chofer (o se la quita con None). Una unidad solo tiene un chofer: si ya era de otro, se mueve."""
        driver = self.users.find_driver(owner_id, driver_id)
        if not driver:
            raise not_found("No encontramos a ese chofer.")
        if unit_id is None:
            return self._driver_view(self.users.set_assigned_unit(driver_id, None))
        if not driver["active"]:
            raise conflict("Ese chofer no tiene acceso. Actívalo para asignarle una unidad.")
        unit = self.units.find_owned(owner_id, unit_id)
        if not unit:
            raise not_found("No encontramos esa unidad.")
        if not unit["active"]:
            raise conflict("Esa unidad está apagada. Enciéndela para asignarla.")
        return self._driver_view(self.users.set_assigned_unit(driver_id, unit["id"]), unit)

    def create_driver(self, owner_id, d):
        """El usuario del chofer solo tiene que ser único entre SUS choferes. Como el inicio de sesión sigue siendo global, si
        ya lo tiene otra cuenta se le asigna una variante ("juan.combislucia", y en último caso "juan.<id del dueño>") y se
        devuelve el usuario final para que el dueño se lo dé al chofer."""
        owner = self.users.find_by_id(owner_id)
        tag = _owner_tag(owner["login"] if owner else "")
        login = d["login"]
        candidates = [login, *([f"{login}.{tag}"] if tag else []), f"{login}.{owner_id}"]
        own = lambda u: u and u["role"] == "driver" and u["ownerId"] == owner_id  # noqa: E731
        secret_hash = self.auth.hash(d["pin"])
        for cand in candidates:
            holder = self.users.find_by_login(cand)
            if holder:
                if own(holder):
                    raise conflict(DRIVER_TAKEN)
                continue  # lo usa otra cuenta: se prueba la siguiente variante
            try:
                return self._driver_view(self.users.create("driver", d["name"], cand, secret_hash, owner_id=owner_id))
            except UniqueViolation:  # alguien lo tomó justo ahora
                if own(self.users.find_by_login(cand)):
                    raise conflict(DRIVER_TAKEN) from None
        raise conflict("Ese usuario ya existe. Prueba con otro.")

    def update_driver(self, owner_id, did, d):
        if not self.users.find_driver(owner_id, did):
            raise not_found("No encontramos a ese chofer.")
        if not any(k in d for k in ("name", "active", "pin")):
            raise bad_request("No hay nada que cambiar.")
        saved = self.users.update(did, name=d.get("name"), active=d.get("active"), secret_hash=self.auth.hash(d["pin"]) if d.get("pin") else None)
        return self._driver_view(saved, self.units.find_by_id(saved["assignedUnitId"]) if saved["assignedUnitId"] else None)
