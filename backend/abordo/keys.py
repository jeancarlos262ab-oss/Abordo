"""Construcción de claves (pk/sk y de los índices). Un solo lugar para que el formato no se desparrame."""


def i10(n: int) -> str:
    """Entero con ceros a la izquierda: las claves de ordenación son texto, así ordenan como números."""
    return f"{int(n):010d}"


def user(uid):          return (f"USER#{uid}", "META")
def avatar(uid):        return (f"USER#{uid}", "AVATAR")
def account(uid):       return (f"USER#{uid}", "ACCOUNT")
def login(lower):       return (f"LOGIN#{lower}", "LOGIN")
def settings(oid):      return (f"OWNER#{oid}", "SETTINGS")
def key_claim(fp):      return (f"PEYKEY#{fp}", "CLAIM")
def blocked_key(fp):    return (f"BLOCKKEY#{fp}", "B")
def blocked_clabe(c):   return (f"BLOCKCLABE#{c}", "B")
def route(rid):         return (f"ROUTE#{rid}", "META")
def route_name(oid, lower): return (f"ROUTENAME#{oid}#{lower}", "LOCK")
def unit(uid):          return (f"UNIT#{uid}", "META")
def unit_code(code):    return (f"UCODE#{code}", "CODE")
def unit_driver(uid):   return (f"UNITDRIVER#{uid}", "LOCK")
def shift(sid):         return (f"SHIFT#{sid}", "META")
def open_driver(did):   return (f"OPENSHIFT#D#{did}", "LOCK")
def open_unit(uid):     return (f"OPENSHIFT#U#{uid}", "LOCK")
def position(uid):      return (f"POS#{uid}", "POS")
def charge(cid):        return (f"CHARGE#{cid}", "META")
def pey_ref(ref):       return (f"PEYREF#{ref}", "REF")
def shift_pay(sid, seq):  return (f"SHIFT#{sid}", f"PAY#{i10(seq)}")
def shift_pending(sid, cid): return (f"SHIFT#{sid}", f"PEND#{cid}")
def owner_day(oid, day, paid_at, cid): return (f"OWNERDAY#{oid}#{day}", f"{paid_at}#{cid}")
def unit_paid(uid, paid_at, cid): return (f"UNITPAID#{uid}", f"{paid_at}#{cid}")
def report(uid, created_at, cid): return (f"REPORTS#{uid}", f"{created_at}#{cid}")
def report_lock(cid):   return (f"REPORT#{cid}", "LOCK")
def owner_flag(oid, created_at, uid): return (f"OWNERFLAGS#{oid}", f"{created_at}#{uid}")


def own_gsi1(oid: int, kind: str, eid: int) -> dict:
    """Atributos del índice por dueño: gsi1pk=OWN#<dueño>, gsi1sk=<TIPO>#<id>."""
    return {"gsi1pk": f"OWN#{oid}", "gsi1sk": f"{kind}#{i10(eid)}"}
