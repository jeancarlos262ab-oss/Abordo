import 'package:flutter/painting.dart' show Color;

import 'route_path.dart';

/// Un punto marcado por el dueño en el mapa. El primero de la ruta es el inicio, el último el fin y los demás paradas.
class RouteStop {
  const RouteStop({required this.lat, required this.lng, this.name = ''});

  factory RouteStop.fromJson(Map<String, dynamic> j) =>
      RouteStop(lat: (j['lat'] as num).toDouble(), lng: (j['lng'] as num).toDouble(), name: (j['name'] as String?) ?? '');

  final double lat;
  final double lng;
  final String name;

  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng, if (name.trim().isNotEmpty) 'name': name.trim()};

  RouteStop named(String n) => RouteStop(lat: lat, lng: lng, name: n);
}

/// Una ruta registrada por un dueño: su nombre, su trazo (si ya lo tiene) y cuántas unidades la hacen.
class RouteInfo {
  const RouteInfo({required this.id, required this.name, this.path, this.stops = const [], this.units = 0});

  /// Lee un elemento de `GET /public/routes`:
  /// `{ "id": 3, "name": "Ruta 5", "routePath": [[lat, lng], ...], "units": 4 }`.
  /// Acepta también `route` en lugar de `name` y `path` en lugar de `routePath`.
  factory RouteInfo.fromJson(Map<String, dynamic> j) => RouteInfo(
        id: '${j['id'] ?? j['name'] ?? j['route']}',
        name: (j['name'] ?? j['route'] ?? 'Ruta') as String,
        path: RoutePath.fromJson(j['routePath'] ?? j['path']),
        stops: [
          for (final e in (j['stops'] as List? ?? const []))
            if (e is Map<String, dynamic>) RouteStop.fromJson(e),
        ],
        units: (j['units'] ?? j['unitsCount'] ?? 0) as int,
      );

  final String id;
  final String name;

  /// Null si el dueño aún no le ha trazado el recorrido (no se puede dibujar).
  final RoutePath? path;
  final int units;

  /// Inicio, paradas y fin en orden (vacío si el servidor solo mandó el trazo).
  final List<RouteStop> stops;

  int? get dbId => int.tryParse(id);

  bool get hasPath => path != null;

  /// Colores bien distintos entre sí para distinguir las rutas en el mapa (se repiten si hay más).
  static const palette = [
    Color(0xFFE63946), Color(0xFF2A9D8F), Color(0xFFF4A261), Color(0xFF457B9D),
    Color(0xFF8E44AD), Color(0xFF2E7D32), Color(0xFFFF006E), Color(0xFFFB8500),
  ];

  static Color colorAt(int i) => palette[i % palette.length];

  /// `#RRGGBB` para MapLibre.
  static String hex(Color c) => '#${(c.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
