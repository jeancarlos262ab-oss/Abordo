from __future__ import annotations

from .. import clock, keys
from ..db import Table, TxCanceled, build_update
from ..errors import AppError, UniqueViolation


def to_user(it: dict | None) -> dict | None:
    if it is None:
        return None
    return {"id": it["id"], "role": it["role"], "ownerId": it.get("ownerId"), "name": it["name"], "login": it["login"],
            "active": it["active"], "secretHash": it["secretHash"], "assignedUnitId": it.get("assignedUnitId")}


def public_user(u: dict) -> dict:
    return {"id": u["id"], "role": u["role"], "ownerId": u["ownerId"] if u["ownerId"] is not None else u["id"],
            "name": u["name"], "login": u["login"], "active": u["active"]}


class UsersRepo:
    def __init__(self, db: Table):
        self.db = db

    def find_by_id(self, uid: int):
        return to_user(self.db.get(*keys.user(uid)))

    def find_by_login(self, login: str):
        lock = self.db.get(*keys.login(login.lower()))
        return self.find_by_id(lock["userId"]) if lock else None

    def create(self, role: str, name: str, login: str, secret_hash: str, owner_id: int | None = None):
        """El usuario y su "candado" de login (único sin distinguir mayúsculas) se escriben en una transacción: dos
        registros simultáneos con el mismo usuario → uno gana y el otro recibe UniqueViolation (como el índice único)."""
        uid = self.db.next_id("users")
        item = {"pk": keys.user(uid)[0], "sk": "META", "entity": "USER", "id": uid, "role": role, "ownerId": owner_id,
                "name": name, "login": login, "secretHash": secret_hash, "active": True, "createdAt": clock.now_iso()}
        if role == "driver":
            item.update(keys.own_gsi1(owner_id, "DRIVER", uid))
        lock = {"pk": keys.login(login.lower())[0], "sk": "LOGIN", "userId": uid}
        try:
            self.db.transact([self.db.op_put(item, "attribute_not_exists(pk)"), self.db.op_put(lock, "attribute_not_exists(pk)")])
        except TxCanceled as e:
            if e.failed(1):
                raise UniqueViolation("uq_users_login") from None
            raise
        return to_user(item)

    def list_drivers(self, owner_id: int) -> list[dict]:
        rows = self.db.query(f"OWN#{owner_id}", index="gsi1", sk=("begins", "DRIVER#"))
        return sorted((to_user(r) for r in rows), key=lambda u: (not u["active"], u["name"].lower()))

    def find_driver(self, owner_id: int, uid: int):
        u = self.find_by_id(uid)
        return u if u and u["role"] == "driver" and u["ownerId"] == owner_id else None

    def update(self, uid: int, name=None, active=None, secret_hash=None):
        fields = {k: v for k, v in {"name": name, "active": active, "secretHash": secret_hash}.items() if v is not None}
        if not fields:
            return self.find_by_id(uid)
        expr, names, values = build_update(set_=fields)
        return to_user(self.db.update(*keys.user(uid), expr, names=names, values=values, condition="attribute_exists(pk)"))

    # --- foto de perfil ---------------------------------------------------------------------------------------
    def get_avatar(self, uid: int):
        it = self.db.get(*keys.avatar(uid))
        return {"mime": it["mime"], "data": it["data"]} if it else None

    def set_avatar(self, uid: int, mime: str, data: bytes):
        self.db.put({"pk": keys.avatar(uid)[0], "sk": "AVATAR", "mime": mime, "data": data, "updatedAt": clock.now_iso()})

    def clear_avatar(self, uid: int):
        self.db.delete(*keys.avatar(uid))

    # --- unidad asignada --------------------------------------------------------------------------------------
    def set_assigned_unit(self, driver_id: int, unit_id: int | None):
        """Asigna la unidad a un chofer. Una unidad solo tiene un chofer: si ya era de otro, pasa a este.
        `unit_id` None = quitar. El "candado" UNITDRIVER# hace las veces del índice único parcial."""
        db = self.db
        for _ in range(6):
            drv = db.get(*keys.user(driver_id))
            if drv is None:
                return None
            old = drv.get("assignedUnitId")
            ops = []
            if unit_id is not None:
                lock = db.get(*keys.unit_driver(unit_id))
                prev = lock["driverId"] if lock else None
                if prev is not None and prev != driver_id:  # su anterior chofer la pierde
                    ops.append(db.op_update(*keys.user(prev), "REMOVE assignedUnitId", condition="assignedUnitId = :u", values={":u": unit_id}))
                new_lock = {"pk": keys.unit_driver(unit_id)[0], "sk": "LOCK", "driverId": driver_id}
                ops.append(db.op_put(new_lock, "attribute_not_exists(pk)") if lock is None
                           else db.op_put(new_lock, "driverId = :p", values={":p": prev}))
            if old is not None and old != unit_id:
                ops.append(db.op_delete(*keys.unit_driver(old)))
            cond, vals = ("attribute_not_exists(assignedUnitId)", None) if old is None else ("assignedUnitId = :o", {":o": old})
            if unit_id is None:
                ops.append(db.op_update(*keys.user(driver_id), "REMOVE assignedUnitId", condition=cond, values=vals))
            else:
                ops.append(db.op_update(*keys.user(driver_id), "SET assignedUnitId = :n", condition=cond, values={**(vals or {}), ":n": unit_id}))
            try:
                db.transact(ops)
                return self.find_by_id(driver_id)
            except TxCanceled:
                continue  # alguien cambió la asignación al mismo tiempo: se lee otra vez y se reintenta
        raise AppError(409, "conflict", "La asignación cambió mientras la guardábamos. Intenta de nuevo.")
