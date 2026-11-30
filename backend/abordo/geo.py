import math

R = 6_371_000  # radio de la Tierra, metros


def haversine_m(lat1, lng1, lat2, lng2) -> float:
    """Distancia en metros entre dos coordenadas."""
    d_lat = math.radians(lat2 - lat1)
    d_lng = math.radians(lng2 - lng1)
    a = math.sin(d_lat / 2) ** 2 + math.cos(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.sin(d_lng / 2) ** 2
    return 2 * R * math.asin(math.sqrt(a))


def bearing_deg(lat1, lng1, lat2, lng2) -> float:
    """Rumbo (0-360°, 0 = norte, sentido del reloj) de la recta que va del punto 1 al 2."""
    y = math.sin(math.radians(lng2 - lng1)) * math.cos(math.radians(lat2))
    x = math.cos(math.radians(lat1)) * math.sin(math.radians(lat2)) - math.sin(math.radians(lat1)) * math.cos(math.radians(lat2)) * math.cos(math.radians(lng2 - lng1))
    return (math.degrees(math.atan2(y, x)) + 360) % 360


def distance_to_path_m(lat, lng, path) -> float | None:
    """Distancia mínima en metros de un punto a un trazo [[lat, lng], ...] (proyección plana local)."""
    if not path:
        return None
    kx = 111_320 * math.cos(math.radians(lat))  # metros por grado de longitud en esta latitud
    ky = 110_540  # metros por grado de latitud
    px = lambda g: (g - lng) * kx  # noqa: E731
    py = lambda t: (t - lat) * ky  # noqa: E731
    if len(path) == 1:
        return math.hypot(px(path[0][1]), py(path[0][0]))
    best = math.inf
    for i in range(len(path) - 1):
        ax, ay = px(path[i][1]), py(path[i][0])
        bx, by = px(path[i + 1][1]), py(path[i + 1][0])
        dx, dy = bx - ax, by - ay
        len2 = dx * dx + dy * dy
        t = 0 if len2 == 0 else max(0, min(1, -(ax * dx + ay * dy) / len2))  # el punto está en (0,0)
        best = min(best, math.hypot(ax + t * dx, ay + t * dy))
    return best
