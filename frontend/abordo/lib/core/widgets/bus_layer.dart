import 'dart:async';
import 'dart:math' as math;

import 'package:maplibre_gl/maplibre_gl.dart';

import '../utils/live_bus.dart';

/// Dibuja buses en 3D sobre un mapa de MapLibre y los mueve con suavidad entre una posición y la siguiente.
///
/// Cada bus es una caja en relieve (`fill-extrusion`) orientada según su rumbo, así que gira sola al dar la vuelta
/// y se ve en perspectiva al inclinar el mapa. Con el zoom lejano una caja del tamaño real sería invisible, por eso
/// su tamaño se escala para ocupar siempre unos píxeles; con mucho zoom queda a escala real. Un punto de color la
/// acompaña de lejos. Negro = en ruta, rojo = fuera de ruta, gris = sin señal; el frente va en rosa.
class BusLayer {
  BusLayer({this.glide = const Duration(milliseconds: 4000)});

  /// Cuánto tarda en deslizarse de una posición a la siguiente (≈ lo que tarda en llegar la siguiente).
  final Duration glide;

  /// Se llama en cada cuadro con la posición ya suavizada de cada bus (la cámara de "seguir" usa esto).
  void Function(String id, double lat, double lng, double heading)? onFrame;

  static const _bodySrc = 'abordo-bus-body-src';
  static const _dotSrc = 'abordo-bus-dot-src';
  static const _bodyLayer = 'abordo-bus-body';
  static const _dotLayer = 'abordo-bus-dot';

  MapLibreMapController? _c;
  bool _ready = false;
  double _zoom = 13;
  Timer? _timer;
  final _shown = <String, _Bus>{};

  bool get isReady => _ready;

  /// Posición suavizada de un bus (null si no está en el mapa).
  ({double lat, double lng, double heading})? positionOf(String id) {
    final b = _shown[id];
    return b == null ? null : (lat: b.lat, lng: b.lng, heading: b.hdg);
  }

  /// Crea las capas. Hay que llamarlo cada vez que el estilo del mapa termina de cargar (también al cambiar de vista).
  Future<void> attach(MapLibreMapController c, List<LiveBus> buses) async {
    _c = c;
    _ready = false;
    try {
      await c.addGeoJsonSource(_bodySrc, _empty);
      await c.addGeoJsonSource(_dotSrc, _empty);
      await c.addFillExtrusionLayer(
        _bodySrc,
        _bodyLayer,
        FillExtrusionLayerProperties(
          fillExtrusionColor: ['get', 'color'],
          fillExtrusionHeight: ['get', 'h'],
          fillExtrusionBase: ['get', 'b'],
          fillExtrusionOpacity: 1.0,
        ),
      );
      await c.addCircleLayer(
        _dotSrc,
        _dotLayer,
        CircleLayerProperties(
          circleRadius: 7.0,
          circleColor: ['get', 'color'],
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2.5,
          // De cerca ya se ve el bus 3D: el punto se desvanece.
          circleOpacity: ['interpolate', ['linear'], ['zoom'], 15.5, 1.0, 17.0, 0.0],
          circleStrokeOpacity: ['interpolate', ['linear'], ['zoom'], 15.5, 1.0, 17.0, 0.0],
        ),
      );
      _ready = true;
    } catch (_) {
      _ready = false; // el estilo no admite capas (o ya existían): el mapa sigue funcionando sin buses
      return;
    }
    // Tras recargar el estilo, cada bus reaparece directo en su posición actual.
    _shown.clear();
    update(buses);
  }

  /// Nueva lista de buses: los que ya estaban se deslizan hacia su nueva posición; los nuevos aparecen; los que ya no vienen se quitan.
  void update(List<LiveBus> buses) {
    final now = DateTime.now();
    final ids = {for (final b in buses) b.id};
    _shown.removeWhere((id, _) => !ids.contains(id));
    for (final b in buses) {
      final target = b.heading;
      final cur = _shown[b.id];
      if (cur == null) {
        _shown[b.id] = _Bus(b, b.heading ?? 0);
      } else if (cur.bus.lat == b.lat && cur.bus.lng == b.lng && cur.bus.heading == b.heading && cur.bus.offRoute == b.offRoute && cur.bus.stale == b.stale) {
        continue; // mismo dato (la pantalla se reconstruyó sin que llegara nada nuevo): no se reinicia el deslizamiento
      } else {
        cur
          ..bus = b
          ..fromLat = cur.lat
          ..fromLng = cur.lng
          ..fromHdg = cur.hdg
          ..toHdg = target ?? cur.hdg
          ..t0 = now;
      }
    }
    if (!_ready) return;
    _render();
    _timer ??= Timer.periodic(const Duration(milliseconds: 60), (_) => _tick());
  }

  /// El zoom cambia el tamaño con el que se dibujan (para que se vean a cualquier distancia).
  void setZoom(double z) {
    if ((z - _zoom).abs() < .05) return;
    _zoom = z;
    if (_ready) _render();
  }

  void _tick() {
    if (!_ready || _shown.isEmpty) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    final now = DateTime.now();
    var moving = false;
    for (final b in _shown.values) {
      final k = (now.difference(b.t0).inMilliseconds / glide.inMilliseconds).clamp(0.0, 1.0);
      if (k < 1) moving = true;
      b.lat = b.fromLat + (b.bus.lat - b.fromLat) * k;
      b.lng = b.fromLng + (b.bus.lng - b.fromLng) * k;
      b.hdg = _lerpAngle(b.fromHdg, b.toHdg, k);
      onFrame?.call(b.bus.id, b.lat, b.lng, b.hdg);
    }
    _render();
    if (!moving) {
      _timer?.cancel();
      _timer = null;
    }
  }

  static double _lerpAngle(double a, double b, double k) {
    final d = ((b - a + 540) % 360) - 180; // camino corto, para que no dé la vuelta larga al pasar de 359° a 1°
    return (a + d * k + 360) % 360;
  }

  static const Map<String, dynamic> _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

  void _render() {
    final c = _c;
    if (c == null || !_ready) return;
    final body = <Map<String, dynamic>>[];
    final dots = <Map<String, dynamic>>[];
    // Metros por píxel a esta latitud y zoom; el bus mide ~34 px de largo (nunca menos de su tamaño real, 12 m).
    for (final b in _shown.values) {
      final mPerPx = 156543.03 * math.cos(b.lat * math.pi / 180) / math.pow(2, _zoom);
      final len = math.max(12.0, 34 * mPerPx);
      final wid = len * .24;
      final h = len * .26;
      final color = b.bus.stale ? '#8A8A8A' : (b.bus.offRoute ? '#D62828' : '#231F20');
      body.add(_box(b.lat, b.lng, b.hdg, len, wid, h, 0, 0, color));
      // Frente: el último cuarto del largo, un poco más alto y en rosa (se nota hacia dónde va).
      body.add(_box(b.lat, b.lng, b.hdg, len * .26, wid * .98, h * 1.12, len * .37, 0, '#F7B5CD'));
      dots.add({
        'type': 'Feature',
        'properties': {'color': color},
        'geometry': {'type': 'Point', 'coordinates': [b.lng, b.lat]},
      });
    }
    c.setGeoJsonSource(_bodySrc, {'type': 'FeatureCollection', 'features': body});
    c.setGeoJsonSource(_dotSrc, {'type': 'FeatureCollection', 'features': dots});
  }

  /// Caja de [len]×[wid] metros centrada [shift] metros hacia adelante del centro, girada [hdg]° (0 = norte).
  static Map<String, dynamic> _box(double lat, double lng, double hdg, double len, double wid, double h, double shift, double base, String color) {
    final t = hdg * math.pi / 180;
    final fx = math.sin(t), fy = math.cos(t); // adelante (este, norte)
    final rx = math.cos(t), ry = -math.sin(t); // derecha
    final mLat = 1 / 110540;
    final mLng = 1 / (111320 * math.cos(lat * math.pi / 180));
    List<double> corner(double along, double across) {
      final a = along + shift;
      final east = fx * a + rx * across;
      final north = fy * a + ry * across;
      return [lng + east * mLng, lat + north * mLat];
    }

    final l = len / 2, w = wid / 2;
    final ring = [corner(l, -w), corner(l, w), corner(-l, w), corner(-l, -w), corner(l, -w)];
    return {
      'type': 'Feature',
      'properties': {'color': color, 'h': h, 'b': base},
      'geometry': {'type': 'Polygon', 'coordinates': [ring]},
    };
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _ready = false;
    _c = null;
    _shown.clear();
  }
}

class _Bus {
  _Bus(this.bus, double heading)
      : lat = bus.lat,
        lng = bus.lng,
        hdg = heading,
        fromLat = bus.lat,
        fromLng = bus.lng,
        fromHdg = heading,
        toHdg = heading,
        t0 = DateTime.now();

  LiveBus bus;
  double lat, lng, hdg;
  double fromLat, fromLng, fromHdg, toHdg;
  DateTime t0;
}
