import base64
import hmac
import re

from .. import security
from ..errors import UniqueViolation, bad_request, conflict, unauthorized
from ..repos.users import public_user

# DynamoDB limita cada ítem a 400 KB: la foto se guarda en binario en su propio ítem, así que el tope es 300 KB
# (la app ya reduce las fotos a 512 px, que pesan decenas de KB).
MAX_AVATAR_BYTES = 300 * 1024
_MAGIC = [
    ("image/jpeg", lambda b: len(b) > 3 and b[:3] == b"\xff\xd8\xff"),
    ("image/png", lambda b: len(b) > 8 and b[:8] == b"\x89PNG\r\n\x1a\n"),
    ("image/webp", lambda b: len(b) > 12 and b[:4] == b"RIFF" and b[8:12] == b"WEBP"),
]
_DATA_URI = re.compile(r"data:(image/(?:jpeg|png|webp));base64,([A-Za-z0-9+/]+={0,2})")
LOGIN_TAKEN = "Ese usuario ya existe. Prueba con otro."


class AuthService:
    def __init__(self, users, config, jwt_key: bytes):
        self.users, self.config, self.jwt_key = users, config, jwt_key

    def hash(self, secret: str) -> str:
        return security.hash_secret(secret, self.config.bcrypt_rounds)

    def _session(self, u: dict) -> dict:
        return {"token": security.sign_token(u["id"], u["role"], self.jwt_key, self.config.jwt_expires_s, security.secret_version(u["secretHash"])), "user": public_user(u)}

    def _register(self, role: str, name: str, login: str, secret: str) -> dict:
        if self.users.find_by_login(login):
            raise conflict(LOGIN_TAKEN)
        try:
            return self._session(self.users.create(role, name, login, self.hash(secret)))
        except UniqueViolation:  # dos registros simultáneos
            raise conflict(LOGIN_TAKEN) from None

    def register_owner(self, d):
        return self._register("owner", d["name"], d["login"], d["secret"])

    def register_passenger(self, d):
        return self._register("passenger", d["name"], d["login"], d["secret"])

    def login(self, d: dict) -> dict:
        u = self.users.find_by_login(d["login"])
        ok = security.check_secret(d["secret"], u["secretHash"] if u else None, self.config.bcrypt_rounds)
        # El usuario se escribe EXACTO como se registró (mayúsculas incluidas): "Juan" no entra como "juan". La búsqueda
        # sigue sin distinguir mayúsculas solo para que nadie pueda registrar "Juan" teniendo ya a "juan" (suplantación).
        exact = u is not None and hmac.compare_digest(u["login"].encode(), d["login"].encode())
        # Un usuario de otro rol (p. ej. un dueño entrando por la puerta del pasajero) recibe lo mismo que con una
        # contraseña mala: no se revela que existe en otra entrada.
        if not u or not exact or not ok or not u["active"] or u["role"] != d["role"]:
            raise unauthorized("Usuario o contraseña incorrectos.")
        return self._session(u)

    def verify_token(self, token: str):
        p = security.read_token(token, self.jwt_key)
        if not p:
            return None
        u = self.users.find_by_id(p["sub"])  # un fallo de base de datos es un 500, no una "sesión terminada"
        if not (u and u["active"] and u["role"] == p["role"]):
            return None
        # Token de antes de un cambio de PIN/contraseña (o sin huella): ya no vale.
        return u if hmac.compare_digest(p["pv"], security.secret_version(u["secretHash"])) else None

    @staticmethod
    def me(user): return public_user(user)

    def get_avatar(self, uid: int):
        a = self.users.get_avatar(uid)
        return f"data:{a['mime']};base64,{base64.b64encode(a['data']).decode()}" if a else None

    def set_avatar(self, uid: int, data_uri: str):
        """Verifica el contenido real (no solo lo que diga el cliente) y el tamaño."""
        m = _DATA_URI.fullmatch(data_uri)
        if not m:
            raise bad_request("La foto debe ser JPG, PNG o WebP.")
        try:
            data = base64.b64decode(m[2], validate=True)
        except ValueError:
            raise bad_request("Ese archivo no es una imagen válida.") from None
        if len(data) > MAX_AVATAR_BYTES:
            raise bad_request(f"La foto pesa demasiado. Elige una de menos de {MAX_AVATAR_BYTES // 1024} KB.")
        real = next((mime for mime, ok in _MAGIC if ok(data)), None)
        if real != m[1]:
            raise bad_request("Ese archivo no es una imagen válida.")
        self.users.set_avatar(uid, real, data)

    def clear_avatar(self, uid: int):
        self.users.clear_avatar(uid)
