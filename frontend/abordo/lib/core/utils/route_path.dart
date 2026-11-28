/// Punto geográfico simple (sin depender del mapa).
class GeoPoint {
  const GeoPoint(this.lat, this.lng);
  final double lat;
  final double lng;
}

/// Recorrido de una ruta: la lista de puntos por donde pasa la unidad, en orden.
/// El servidor lo manda como `routePath: [[lat, lng], ...]`; si no llega, la ruta simplemente no se dibuja.
class RoutePath {
  const RoutePath(this.points);

  /// Lee `[[lat, lng], ...]`. Devuelve null si no hay al menos dos puntos válidos.
  static RoutePath? fromJson(Object? json) {
    if (json is! List) return null;
    final pts = <GeoPoint>[];
    for (final p in json) {
      if (p is List && p.length >= 2 && p[0] is num && p[1] is num) {
        pts.add(GeoPoint((p[0] as num).toDouble(), (p[1] as num).toDouble()));
      }
    }
    return pts.length >= 2 ? RoutePath(pts) : null;
  }

  final List<GeoPoint> points;

  GeoPoint get start => points.first;
  GeoPoint get end => points.last;
}
