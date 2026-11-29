/// Un bus visible en el mapa: dónde está, hacia dónde va y cómo viene (en ruta, fuera de ruta o sin señal).
class LiveBus {
  const LiveBus({
    required this.id,
    required this.label,
    required this.lat,
    required this.lng,
    this.heading,
    this.speed,
    this.routeId,
    this.offRoute = false,
    this.stale = false,
    this.updatedAt,
  });

  /// Del panel del dueño: `position` de un turno en `GET /owner/live`.
  factory LiveBus.fromOwner({required int unitId, required String label, required int? routeId, required Map<String, dynamic> pos}) => LiveBus(
        id: '$unitId',
        label: label,
        lat: (pos['lat'] as num).toDouble(),
        lng: (pos['lng'] as num).toDouble(),
        heading: (pos['heading'] as num?)?.toDouble(),
        speed: (pos['speed'] as num?)?.toDouble(),
        routeId: routeId,
        offRoute: pos['offRoute'] == true,
        stale: pos['stale'] == true,
        updatedAt: pos['updatedAt'] as String?,
      );

  /// Del mapa de pasajeros: un elemento de `GET /public/routes/live` o `bus` de `GET /public/units/:code/live`.
  factory LiveBus.fromPublic(Map<String, dynamic> j) => LiveBus(
        id: '${j['unitId']}',
        label: (j['unitLabel'] as String?) ?? '',
        lat: (j['lat'] as num).toDouble(),
        lng: (j['lng'] as num).toDouble(),
        heading: (j['heading'] as num?)?.toDouble(),
        speed: (j['speed'] as num?)?.toDouble(),
        routeId: j['routeId'] as int?,
      );

  final String id;
  final String label;
  final double lat;
  final double lng;

  /// Grados desde el norte, en sentido del reloj. Null si aún no se conoce.
  final double? heading;

  /// Metros por segundo.
  final double? speed;
  final int? routeId;

  /// Va por una calle que no es la de su ruta (solo lo ve el dueño).
  final bool offRoute;

  /// Hace rato que no manda su ubicación (solo lo ve el dueño).
  final bool stale;

  /// Cuándo llegó la última posición, en ISO UTC (solo lo ve el dueño).
  final String? updatedAt;
}
