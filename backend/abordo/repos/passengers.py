from __future__ import annotations

from .. import clock, keys
from ..db import Table


class PassengersRepo:
    """Cuenta (celular y banco para CoDi) que un pasajero vincula."""

    def __init__(self, db: Table):
        self.db = db

    @staticmethod
    def _view(it):
        return {"holder": it["holder"], "phone": it["phone"], "bank": it["bank"]} if it else None

    def find_account(self, passenger_id: int):
        return self._view(self.db.get(*keys.account(passenger_id)))

    def save_account(self, passenger_id: int, holder: str, phone: str, bank: str):
        item = {"pk": keys.account(passenger_id)[0], "sk": "ACCOUNT", "holder": holder, "phone": phone, "bank": bank, "updatedAt": clock.now_iso()}
        self.db.put(item)
        return self._view(item)

    def remove_account(self, passenger_id: int):
        self.db.delete(*keys.account(passenger_id))
