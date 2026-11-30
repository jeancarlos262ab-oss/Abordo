"""Hora de México. CDMX no usa horario de verano desde 2022: UTC−6 fijo."""
from datetime import datetime, timedelta, timezone

from . import clock

MX_OFFSET_HOURS = -6
_MX = timezone(timedelta(hours=MX_OFFSET_HOURS))


def _utc_midnight_of_mx_day(date_str: str) -> datetime:
    y, m, d = (int(x) for x in date_str.split("-"))
    return datetime(y, m, d, tzinfo=_MX).astimezone(timezone.utc)


def day_range_utc(date_str: str) -> tuple[str, str]:
    """Rango UTC (ISO) que cubre el día calendario `YYYY-MM-DD` en hora de México."""
    start = _utc_midnight_of_mx_day(date_str)
    return clock.to_iso(start), clock.to_iso(start + timedelta(hours=24))


def today_mx() -> str:
    return clock.now().astimezone(_MX).strftime("%Y-%m-%d")


def day_of(iso: str) -> str:
    """Día calendario de México (AAAA-MM-DD) de un instante ISO UTC."""
    return clock.parse_iso(iso).astimezone(_MX).strftime("%Y-%m-%d")


def hour_mx(iso: str) -> int:
    return clock.parse_iso(iso).astimezone(_MX).hour


def month_range_utc() -> tuple[str, str]:
    """Rango UTC (ISO) del mes calendario en curso en hora de México, hasta el inicio del mes siguiente."""
    local = clock.now().astimezone(_MX)
    start = datetime(local.year, local.month, 1, tzinfo=_MX)
    end = datetime(local.year + (local.month == 12), 1 if local.month == 12 else local.month + 1, 1, tzinfo=_MX)
    return clock.to_iso(start), clock.to_iso(end)


def is_real_date(s: str) -> bool:
    try:
        datetime.strptime(s, "%Y-%m-%d")
        return True
    except ValueError:
        return False
