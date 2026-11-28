import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// Punto ya ajustado a la calle más cercana.
class SnappedPoint {
  const SnappedPoint({required this.point, required this.distanceM, this.street = ''});

  /// Posición sobre la calle.
  final LatLng point;

  /// Cuánto se movió el punto desde donde tocó la persona, en metros.
  final double distanceM;

  /// Nombre de la calle (puede venir vacío).
  final String street;
}

class RoadRouterException implements Exception {
  const RoadRouterException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Ajusta puntos a las calles y calcula el camino por calle entre dos puntos (como al marcar un destino en GTA
/// o en cualquier app de mapas).
///
/// MapLibre solo **dibuja** el mapa; no sabe de calles ni de rutas. Por eso esto usa un motor de rutas
/// OSRM sobre datos de OpenStreetMap, gratuito y sin llave (igual que OpenFreeMap):
///  - `nearest`: devuelve el punto de calle más cercano a donde se tocó (casa, terreno, etc.).
///  - `route`: devuelve el recorrido por calles entre dos puntos, respetando sentidos de las calles.
///
/// El servidor público es para uso ligero. Si la app crece, apunta [baseUrl] a tu propio OSRM o Valhalla.
class RoadRouter {
  RoadRouter._();
  static final instance = RoadRouter._();

  /// Servidor OSRM con perfil de auto (el camión sigue las mismas calles que un auto).
  static const baseUrl = 'https://routing.openstreetmap.de/routed-car';

  final Dio _dio = Dio(BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
  ));

  /// Tramos ya calculados (se reutilizan al deshacer, borrar o volver a abrir una ruta).
  final Map<String, List<LatLng>> _legs = {};

  static String _c(LatLng p) => '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';

  /// Calle más cercana a [p].
  Future<SnappedPoint> snap(LatLng p) async {
    final Map<String, dynamic> json;
    try {
      final res = await _dio.get<Map<String, dynamic>>('/nearest/v1/driving/${_c(p)}', queryParameters: {'number': 1});
      json = res.data ?? const {};
    } on DioException {
      throw const RoadRouterException('No pudimos conectar con el servicio de calles. Revisa tu internet e intenta de nuevo.');
    }
    final wps = json['waypoints'];
    if (json['code'] != 'Ok' || wps is! List || wps.isEmpty) {
      throw const RoadRouterException('No encontramos una calle cerca de ese punto.');
    }
    final w = wps.first as Map<String, dynamic>;
    final loc = w['location'] as List;
    return SnappedPoint(
      point: LatLng((loc[1] as num).toDouble(), (loc[0] as num).toDouble()),
      distanceM: (w['distance'] as num?)?.toDouble() ?? 0,
      street: (w['name'] as String?) ?? '',
    );
  }

  /// Camino por calle de [a] a [b] (lista de puntos, el primero cerca de [a] y el último cerca de [b]).
  Future<List<LatLng>> leg(LatLng a, LatLng b) async {
    final key = '${_c(a)}>${_c(b)}';
    final cached = _legs[key];
    if (cached != null) return cached;
    return _legs[key] = await _route([a, b]);
  }

  /// Camino por calle que pasa por todos los [points] en orden (para dibujar una ruta ya guardada: una sola
  /// petición por grupo de puntos en lugar de una por tramo).
  Future<List<LatLng>> through(List<LatLng> points) async {
    if (points.length < 2) return points;
    final key = points.map(_c).join(';');
    final cached = _legs[key];
    if (cached != null) return cached;
    const chunk = 40; // el servidor limita cuántos puntos acepta por petición
    final out = <LatLng>[];
    for (var s = 0; s < points.length - 1; s += chunk - 1) {
      final seg = await _route(points.sublist(s, math.min(s + chunk, points.length)));
      out.addAll(out.isEmpty ? seg : seg.skip(1));
    }
    return _legs[key] = out;
  }

  Future<List<LatLng>> _route(List<LatLng> pts) async {
    final Map<String, dynamic> json;
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/route/v1/driving/${pts.map(_c).join(';')}',
        queryParameters: {'overview': 'full', 'geometries': 'geojson', 'continue_straight': 'false'},
      );
      json = res.data ?? const {};
    } on DioException {
      throw const RoadRouterException('No pudimos conectar con el servicio de calles. Revisa tu internet e intenta de nuevo.');
    }
    final routes = json['routes'];
    if (json['code'] != 'Ok' || routes is! List || routes.isEmpty) {
      throw const RoadRouterException('No hay camino por calle hasta ese punto desde el anterior.');
    }
    final coords = (routes.first as Map<String, dynamic>)['geometry']['coordinates'] as List;
    final line = [for (final c in coords) LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble())];
    if (line.length < 2) throw const RoadRouterException('No hay camino por calle hasta ese punto desde el anterior.');
    return line;
  }

  /// Distancia en metros entre dos puntos.
  static double meters(LatLng a, LatLng b) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(b.latitude - a.latitude), dLng = rad(b.longitude - a.longitude);
    final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(a.latitude)) * math.cos(rad(b.latitude)) * math.pow(math.sin(dLng / 2), 2);
    return 2 * r * math.asin(math.sqrt(h.toDouble()));
  }

  /// Como [simplify], pero sube la tolerancia hasta que el trazo no pase de [maxPoints] (el servidor limita el tamaño).
  static List<LatLng> compact(List<LatLng> pts, {int maxPoints = 2500}) {
    var tol = 2.0;
    var out = simplify(pts, toleranceM: tol);
    while (out.length > maxPoints && tol < 200) {
      tol *= 2;
      out = simplify(pts, toleranceM: tol);
    }
    return out;
  }

  /// Quita puntos que sobran en tramos rectos (Douglas-Peucker) para que el trazo que se guarda pese poco.
  static List<LatLng> simplify(List<LatLng> pts, {double toleranceM = 2}) {
    if (pts.length < 3) return pts;
    final lat0 = pts.first.latitude * math.pi / 180;
    final kx = 111320 * math.cos(lat0), ky = 110540.0;
    final xs = [for (final p in pts) p.longitude * kx];
    final ys = [for (final p in pts) p.latitude * ky];
    final keep = List<bool>.filled(pts.length, false)..[0] = true..[pts.length - 1] = true;
    final stack = <(int, int)>[(0, pts.length - 1)];
    while (stack.isNotEmpty) {
      final (s, e) = stack.removeLast();
      var maxD = 0.0, idx = -1;
      final dx = xs[e] - xs[s], dy = ys[e] - ys[s];
      final len2 = dx * dx + dy * dy;
      for (var i = s + 1; i < e; i++) {
        double d;
        if (len2 == 0) {
          d = math.sqrt(math.pow(xs[i] - xs[s], 2) + math.pow(ys[i] - ys[s], 2));
        } else {
          final t = (((xs[i] - xs[s]) * dx + (ys[i] - ys[s]) * dy) / len2).clamp(0.0, 1.0);
          d = math.sqrt(math.pow(xs[i] - (xs[s] + t * dx), 2) + math.pow(ys[i] - (ys[s] + t * dy), 2));
        }
        if (d > maxD) {
          maxD = d;
          idx = i;
        }
      }
      if (idx != -1 && maxD > toleranceM) {
        keep[idx] = true;
        stack..add((s, idx))..add((idx, e));
      }
    }
    return [for (var i = 0; i < pts.length; i++) if (keep[i]) pts[i]];
  }
}
