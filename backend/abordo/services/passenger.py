from .. import timeutil


def _mask(phone: str) -> str:
    """El celular nunca sale completo del servidor: la app solo necesita los últimos 4 dígitos."""
    return f"••••••{phone[-4:]}"


def _account_view(a):
    return {"holder": a["holder"], "phone": _mask(a["phone"]), "bank": a["bank"]} if a else None


class PassengerService:
    def __init__(self, passengers, charges):
        self.passengers, self.charges = passengers, charges

    def profile(self, user):
        return {"name": user["name"], "login": user["login"], "account": _account_view(self.passengers.find_account(user["id"]))}

    def link_account(self, user, d):
        return _account_view(self.passengers.save_account(user["id"], d["holder"], d["phone"], d["bank"]))

    def unlink_account(self, user):
        self.passengers.remove_account(user["id"])

    def linked_phone(self, passenger_id: int):
        a = self.passengers.find_account(passenger_id)
        return a["phone"] if a else None

    def payments(self, user, limit: int, mode: str = "demo", offset: int = 0):
        frm, to = timeutil.month_range_utc()
        page, has_more = self.charges.for_passenger(user["id"], limit, mode, offset)
        cents, count = self.charges.passenger_paid_total(user["id"], frm, to, mode)
        return {"payments": page, "hasMore": has_more, "monthCents": cents, "monthCount": count}
