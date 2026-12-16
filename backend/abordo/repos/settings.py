from __future__ import annotations

from .. import clock, keys
from ..db import Table, TxCanceled
from ..errors import AppError, UniqueViolation

_DEFAULTS = {"businessName": "", "clabe": "", "peyKeyEnc": None, "peySecretEnc": None, "peyKeyHint": "", "peyKeyFp": None,
             "credRev": 0, "verifiedAt": None, "verifiedHolder": None, "verificationReason": None, "verificationCheckedAt": None,
             "suspendedAt": None, "suspendedReason": None, "firstVerifiedAt": None, "assignmentMode": "driver_choice", "ver": 0,
             # verifiedMode: con qué se verificó la llave ("demo" = simulada, "live" = pey real; None en cuentas anteriores = demo).
             # verifyMode: modo de la última petición que guardó datos; el barrido automático reintenta en ese modo.
             "verifiedMode": None, "verifyMode": "demo"}


def _state(raw: dict | None, owner_id: int) -> dict:
    s = {**_DEFAULTS, **{k: v for k, v in (raw or {}).items() if k in _DEFAULTS}}
    s["ownerId"] = owner_id
    return s


def _pending(s: dict) -> bool:
    """Datos completos que aún no se verifican: los que nunca se revisaron y los que fallaron porque pey no respondió.
    Los rechazados de verdad NO se reintentan solos: esperan a que el dueño corrija algo."""
    return bool(not s["verifiedAt"] and not s["suspendedAt"] and s["clabe"] and s["peyKeyEnc"]
                and (s["verificationReason"] is None or s["verificationReason"] == "pey_unavailable"))


class SettingsRepo:
    """Datos de cobro del dueño (una llave de pey por dueño). Toda escritura pasa por `_mutate`: lee, calcula y escribe
    con una condición de versión (`ver`); si alguien más escribió en medio, reintenta. Es el reemplazo de
    `SELECT … FOR UPDATE` y evita que dos operaciones (guardar ajustes, verificar, suspender) se pisen."""

    def __init__(self, db: Table):
        self.db = db

    def get(self, owner_id: int) -> dict:
        return _state(self.db.get(*keys.settings(owner_id)), owner_id)

    def public_owner_ids(self, owner_ids) -> set[int]:
        """Dueños verificados y no suspendidos (los únicos cuyas rutas y unidades se muestran a los pasajeros)."""
        got = self.db.batch_get([keys.settings(o) for o in owner_ids])
        return {int(pk.split("#")[1]) for (pk, _), it in got.items() if it.get("verifiedAt") and not it.get("suspendedAt")}

    def _mutate(self, owner_id: int, fn):
        """`fn(cur, exists)` → (nuevo_estado, ops_extra) o None (= descartar). Devuelve el estado guardado."""
        for _ in range(8):
            raw = self.db.get(*keys.settings(owner_id))
            cur = _state(raw, owner_id)
            res = fn(cur, raw is not None)
            if res is None:
                return None
            new, extra = res
            new["ver"] = cur["ver"] + 1
            item = {"pk": keys.settings(owner_id)[0], "sk": "SETTINGS", "entity": "SETTINGS", **new}
            if _pending(new):  # índice disperso: solo los dueños por verificar (para el barrido periódico)
                item["gsi3pk"] = "VERIFY#PENDING"
                item["gsi3sk"] = f"{new['verificationCheckedAt'] or '0'}#{keys.i10(owner_id)}"
            cond = ("attribute_not_exists(pk)", None) if raw is None else ("ver = :v", {":v": cur["ver"]})
            try:
                self.db.transact([self.db.op_put(item, cond[0], values=cond[1]), *extra])
                return new
            except TxCanceled as e:
                if e.failed(0):
                    continue  # versión cambiada: se lee de nuevo
                raise
        raise AppError(409, "conflict", "Tus datos cambiaron mientras los guardábamos. Intenta de nuevo.")

    def save(self, owner_id: int, business_name=None, clabe=None, pey_key_enc=None, pey_secret_enc=None, pey_key_hint=None, pey_key_fp=None,
             verify_mode=None):
        """Guarda los campos que lleguen. Si cambia la CLABE o las llaves, la verificación se pierde en la misma operación
        (el dueño deja de poder cobrar hasta que pey valide los datos nuevos): así no se puede verificar con unas llaves y
        luego redirigir el dinero a otra cuenta."""
        def fn(cur, _exists):
            changed = (clabe is not None and clabe != cur["clabe"]) or pey_key_enc is not None or pey_secret_enc is not None
            new = dict(cur)
            if verify_mode is not None:
                new["verifyMode"] = verify_mode
            for k, v in (("businessName", business_name), ("clabe", clabe), ("peyKeyEnc", pey_key_enc), ("peySecretEnc", pey_secret_enc),
                         ("peyKeyHint", pey_key_hint), ("peyKeyFp", pey_key_fp)):
                if v is not None:
                    new[k] = v
            extra = []
            if changed:
                new.update(credRev=cur["credRev"] + 1, verifiedAt=None, verifiedHolder=None, verificationReason=None, verifiedMode=None)
                if cur["verifiedAt"] and cur["peyKeyFp"]:  # libera la llave que tenía reclamada (solo la tiene quien está verificado)
                    extra.append(self.db.op_delete(*keys.key_claim(cur["peyKeyFp"])))
            return new, extra
        return self._mutate(owner_id, fn)

    def record_verification(self, owner_id: int, cred_rev: int, ok: bool, holder=None, reason=None, mode: str = "demo"):
        """Anota el resultado de una verificación, pero solo si los datos siguen siendo los que se revisaron (`cred_rev`):
        si el dueño los cambió mientras pey respondía, el resultado ya no vale y se descarta (None).
        Lanza UniqueViolation('uq_verified_pey_key') si otra cuenta ya verificó esa llave de pey."""
        def fn(cur, _exists):
            if cur["credRev"] != cred_rev:
                return None
            now = clock.now_iso()
            new = dict(cur, verificationCheckedAt=now)
            extra = []
            if ok:
                new.update(verifiedAt=now, firstVerifiedAt=cur["firstVerifiedAt"] or now, verifiedHolder=holder, verificationReason=None, verifiedMode=mode)
                if cur["peyKeyFp"]:  # una llave verificada pertenece a una sola cuenta
                    claim = {"pk": keys.key_claim(cur["peyKeyFp"])[0], "sk": "CLAIM", "ownerId": owner_id}
                    extra.append(self.db.op_put(claim, "attribute_not_exists(pk) OR ownerId = :o", values={":o": owner_id}))
            else:
                new.update(verifiedAt=None, verifiedHolder=None, verificationReason=reason, verifiedMode=None)
                if cur["verifiedAt"] and cur["peyKeyFp"]:
                    extra.append(self.db.op_delete(*keys.key_claim(cur["peyKeyFp"])))
            return new, extra
        try:
            return self._mutate(owner_id, fn)
        except TxCanceled as e:
            if e.failed(1):
                raise UniqueViolation("uq_verified_pey_key") from None
            raise

    def set_assignment_mode(self, owner_id: int, mode: str):
        """Quién escoge la unidad del turno. No toca la verificación de cobro."""
        return self._mutate(owner_id, lambda cur, _e: (dict(cur, assignmentMode=mode), []))

    def is_clabe_blocked(self, clabe: str) -> bool:
        return self.db.get(*keys.blocked_clabe(clabe)) is not None

    def is_key_blocked(self, fp: str | None) -> bool:
        return bool(fp) and self.db.get(*keys.blocked_key(fp)) is not None

    def suspend(self, owner_id: int, reason: str):
        """Suspende al dueño: pierde la verificación y su llave de pey queda bloqueada para cualquier otra cuenta. La CLABE
        solo se bloquea si pey confirmó el titular (`verifiedHolder`); si es declarativa, bloquearla permitiría que alguien
        hiciera bloquear la CLABE de otra persona escribiéndola en su cuenta."""
        def fn(cur, exists):
            if not exists:
                return None
            now = clock.now_iso()
            new = dict(cur, suspendedAt=cur["suspendedAt"] or now, suspendedReason=reason, verifiedAt=None, verifiedHolder=None)
            names, vals = {"#r": "reason", "#c": "createdAt"}, {":r": reason, ":n": now}
            upsert = "SET #r = if_not_exists(#r, :r), #c = if_not_exists(#c, :n)"
            extra = []
            if cur["peyKeyFp"]:
                extra.append(self.db.op_update(*keys.blocked_key(cur["peyKeyFp"]), upsert, names=names, values=vals))
                if cur["verifiedAt"]:
                    extra.append(self.db.op_delete(*keys.key_claim(cur["peyKeyFp"])))
            if cur["clabe"] and cur["verifiedHolder"]:
                extra.append(self.db.op_update(*keys.blocked_clabe(cur["clabe"]), upsert, names=names, values=vals))
            return new, extra
        self._mutate(owner_id, fn)

    def list_pending_verification(self, limit: int) -> list[int]:
        rows = self.db.query("VERIFY#PENDING", index="gsi3", limit=limit)  # por revisión más antigua primero
        return [int(r["pk"].split("#")[1]) for r in rows]
