import 'dart:async';
import 'dart:math' as math;

import 'package:maplibre_gl/maplibre_gl.dart';

import '../utils/live_bus.dart';

typedef _GeoJson = Map<String, dynamic>;

/// Dibuja buses en 3D sobre un mapa de MapLibre y los mueve con suavidad entre una posición y la siguiente.
///
/// Cada bus es un modelo de varias piezas en relieve (`fill-extrusion`) con la forma exacta del bus de la marca:
/// carrocería rosa con faldón continuo más oscuro, techo liso redondeado con aire acondicionado y dos rejillas,
/// banda continua de ventanillas oscuras con escalón delantero, parabrisas panorámico, faros blancos, espejos
/// altos y cuatro ruedas con rines rosas.
///
/// Tamaño: el bus mide lo que un bus de verdad ([realLength] m de largo y ~2.6 m de ancho, cabe en su carril) a
/// cualquier zoom, así que **crece y se encoge con el mapa** exactamente como las calles. De lejos queda diminuto y un
/// punto de color lo acompaña. Va por el **carril derecho**, como un conductor normal.
/// Rosa = en ruta, rojo = fuera de ruta, gris = sin señal.
class BusLayer {
  BusLayer({this.glide = const Duration(milliseconds: 4000)});

  /// Cuánto tarda en deslizarse de una posición a la siguiente (≈ lo que tarda en llegar la siguiente).
  final Duration glide;

  /// Largo real de un bus urbano, en metros.
  static const realLength = 12.0;

  /// Cuánto se corre hacia el carril derecho, como fracción del largo (~1.9 m en un bus de 12 m).
  static const laneShift = .16;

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

  DateTime _pausedUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// Congela el redibujado de los buses un rato (mientras el usuario hace zoom o mueve el mapa). Cada cuadro manda el
  /// modelo 3D completo al mapa nativo; hacerlo a la vez que un gesto lo vuelve brusco. La posición se calcula por
  /// tiempo, así que al terminar el bus se pone donde debe estar, sin perder el hilo. Caduca solo.
  void pauseFor(Duration d) => _pausedUntil = DateTime.now().add(d);
  bool get _paused => DateTime.now().isBefore(_pausedUntil);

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
          circleRadius: 5.0,
          circleColor: ['get', 'color'],
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2.5,
          // De cerca ya se ve el bus 3D: el punto se desvanece.
          circleOpacity: ['interpolate', ['linear'], ['zoom'], 17.0, 1.0, 18.5, 0.0],
          circleStrokeOpacity: ['interpolate', ['linear'], ['zoom'], 17.0, 1.0, 18.5, 0.0],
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
      } else if (cur.bus.lat == b.lat &&
          cur.bus.lng == b.lng &&
          cur.bus.heading == b.heading &&
          cur.bus.offRoute == b.offRoute &&
          cur.bus.stale == b.stale) {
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
    if (!_paused) _render();
    _timer ??= Timer.periodic(const Duration(milliseconds: 70), (_) => _tick());
  }

  /// El zoom cambia el tamaño con el que se dibujan (para que se vean a cualquier distancia).
  void setZoom(double z) {
    if ((z - _zoom).abs() < .02) return;
    _zoom = z;
    if (_ready && !_paused) _render();
  }

  void _tick() {
    if (!_ready || _shown.isEmpty) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_paused) return; // el usuario está haciendo zoom/moviendo el mapa: no se compite con el gesto
    // Mientras se desliza, el tamaño sigue al zoom aunque el usuario lo esté cambiando con los dedos.
    final z = _c?.cameraPosition?.zoom;
    if (z != null) _zoom = z;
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

  static const _GeoJson _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

  /// Largo con el que se dibuja un bus: SIEMPRE el real. Así mide lo mismo que la calle por la que va en cualquier zoom.
  static double lengthFor(double zoom) => realLength;

  void _render() {
    final c = _c;
    if (c == null || !_ready) return;
    final body = <_GeoJson>[];
    final dots = <_GeoJson>[];
    for (final b in _shown.values) {
      final livery = b.bus.stale ? _Livery.stale : (b.bus.offRoute ? _Livery.offRoute : _Livery.onRoute);
      final len = lengthFor(_zoom);
      final mPerPx = 156543.03 * math.cos(b.lat * math.pi / 180) / math.pow(2, _zoom);
      // Carril derecho: se corre hacia la derecha de su rumbo (en México se maneja por la derecha).
      final t = b.hdg * math.pi / 180;
      final shift = len * laneShift;
      final lat = b.lat + (-math.sin(t) * shift) / 110540;
      final lng = b.lng + (math.cos(t) * shift) / (111320 * math.cos(b.lat * math.pi / 180));
      body.addAll(_busModel(lat, lng, b.hdg, len, livery, detail: len / mPerPx >= 40));
      dots.add({
        'type': 'Feature',
        'properties': {'color': livery.dot},
        'geometry': {'type': 'Point', 'coordinates': [b.lng, b.lat]},
      });
    }
    c.setGeoJsonSource(_bodySrc, {'type': 'FeatureCollection', 'features': body});
    c.setGeoJsonSource(_dotSrc, {'type': 'FeatureCollection', 'features': dots});
  }

  // Proporciones exactas del modelo de referencia: largo 1.0, ancho ~0.24, alto ~0.30.
  static const _widthRatio = .24;
  static const _heightRatio = .30;

  /// El bus completo como una lista de piezas en relieve, centrado en ([lat], [lng]) y mirando a [hdg]° (0 = norte).
  static List<_GeoJson> _busModel(
    double lat,
    double lng,
    double hdg,
    double len,
    _Livery k, {
    required bool detail,
  }) {
    final w = len * _widthRatio;
    final h = len * _heightRatio;
    final parts = <_GeoJson>[];

    void part({
      required double along,
      required double alongLen,
      double across = 0,
      required double acrossWid,
      required double base,
      required double top,
      required String color,
      double chamfer = 0,
    }) {
      parts.add(_box(
        lat,
        lng,
        hdg,
        along * len,
        alongLen * len,
        across * w,
        acrossWid * w,
        base * h,
        top * h,
        color,
        chamfer * len,
      ));
    }

    // Disco (rueda) con eje lateral apilado en [n] rebanadas.
    void disc(double along, double across, double r, double c, String color, int n) {
      final lo = math.max(0.0, c - r), hi = c + r;
      for (var i = 0; i < n; i++) {
        final y0 = lo + (hi - lo) * i / n, y1 = lo + (hi - lo) * (i + 1) / n;
        final dy = (y0 + y1) / 2 - c;
        final chord = 2 * math.sqrt(math.max(0.0, r * r - dy * dy));
        part(
          along: along,
          alongLen: chord * _heightRatio,
          across: across,
          acrossWid: .10,
          base: y0,
          top: y1,
          color: color,
        );
      }
    }

    // 1. Carrocería principal redondeada:
    // Faldón continuo rosa más intenso abajo, cuerpo rosa medio y techo liso con bisel superior claro.
    part(along: 0, alongLen: 1.0, acrossWid: 1.0, base: .11, top: .29, color: k.skirt, chamfer: .075);
    part(along: 0, alongLen: 1.0, acrossWid: 1.0, base: .29, top: .91, color: k.body, chamfer: .075);
    part(along: 0, alongLen: .992, acrossWid: .985, base: .91, top: .97, color: k.roof, chamfer: .07);
    part(along: 0, alongLen: .965, acrossWid: .935, base: .97, top: 1.0, color: k.roof, chamfer: .06);

    // 2. Banda continua de ventanillas laterales con marco negro redondeado (como en bus_perfil.png y bus.png):
    // Abarca 4 ventanas grandes + 1 ventanilla vertical estrecha + ventana delantera bajada en escalón.
    part(along: -.045, alongLen: .80, acrossWid: 1.012, base: .46, top: .86, color: k.frame, chamfer: .018);
    // Escalón delantero de la banda de ventanas (baja cerca del frente).
    part(along: .395, alongLen: .12, acrossWid: 1.012, base: .35, top: .86, color: k.frame, chamfer: .018);

    // Cristales interiores dentro de la banda negra (4 ventanas iguales + 1 estrecha + 1 delantera baja).
    // 4 ventanas principales:
    const winStart = -.425;
    const winStep = .172;
    const winW = .152;
    for (var i = 0; i < 4; i++) {
      final mid = winStart + i * winStep + winW / 2;
      part(along: mid, alongLen: winW, acrossWid: 1.022, base: .50, top: .82, color: k.glass);
    }
    // Ventanilla vertical estrecha (5ta sección antes del escalón):
    part(along: .292, alongLen: .052, acrossWid: 1.022, base: .50, top: .82, color: k.glass);
    // Ventana delantera bajada (puesto de conducción / puerta delantera):
    part(along: .395, alongLen: .092, acrossWid: 1.022, base: .39, top: .82, color: k.glass);

    // 3. Parabrisas delantero panorámico con marco oscuro redondeado y cristal oscuro:
    part(along: .496, alongLen: .018, acrossWid: .82, base: .38, top: .86, color: k.frame, chamfer: .015);
    part(along: .502, alongLen: .012, acrossWid: .74, base: .42, top: .82, color: k.glass);

    // Vidrio trasero discreto con marco oscuro:
    part(along: -.496, alongLen: .018, acrossWid: .76, base: .48, top: .85, color: k.frame, chamfer: .015);
    part(along: -.502, alongLen: .012, acrossWid: .68, base: .52, top: .81, color: k.glass);

    // 4. Unidad de aire acondicionado en el techo (centrada, rosa intenso y con 2 rejillas oscuras paralelas):
    part(along: .01, alongLen: .20, acrossWid: .52, base: 1.0, top: 1.11, color: k.roofUnit, chamfer: .035);
    for (final s in const [-1.0, 1.0]) {
      part(along: .01, alongLen: .125, across: s * .135, acrossWid: .14, base: 1.11, top: 1.135, color: k.slot);
    }

    // 5. Faros delanteros rectangulares blanco-rosado (sin intermitente ámbar):
    for (final s in const [-1.0, 1.0]) {
      part(along: .501, alongLen: .014, across: s * .30, acrossWid: .18, base: .19, top: .29, color: k.light, chamfer: .006);
      // Luces traseras sutiles
      part(along: -.501, alongLen: .014, across: s * .30, acrossWid: .16, base: .19, top: .28, color: k.tail, chamfer: .006);
    }

    // 6. Espejos retrovisores altos en las esquinas delanteras (brazo oscuro + carcasa rosa redondeada):
    for (final s in const [-1.0, 1.0]) {
      // Brazo oscuro que sale del marco superior
      part(along: .475, alongLen: .022, across: s * .535, acrossWid: .09, base: .78, top: .84, color: k.frame);
      // Carcasa rosa del espejo
      part(along: .488, alongLen: .032, across: s * .585, acrossWid: .09, base: .63, top: .84, color: k.body, chamfer: .012);
    }

    // 7. Ruedas REDONDAS grandes con paso de rueda sutil, llanta oscura y rin rosa:
    const radius = .235;
    const center = .235;
    final cuts = detail ? 14 : 6;
    for (final axle in const [.27, -.29]) {
      for (final s in const [-1.0, 1.0]) {
        // Paso de rueda / arco del color del faldón
        disc(axle, s * .485, radius * 1.16, center, k.skirt, cuts);
        // Neumático negro-morado oscuro
        disc(axle, s * .515, radius, center, k.tire, cuts);
        // Rin rosa del color de la carrocería
        disc(axle, s * .535, radius * .44, center, k.hub, math.max(4, cuts ~/ 2));
      }
    }
    return parts;
  }

  /// Pieza rectangular (o con las esquinas cortadas si [chamfer] > 0), de [len]×[wid] metros, con su centro
  /// [along] metros hacia adelante y [across] a la derecha del centro del bus, girada [hdg]° (0 = norte).
  static _GeoJson _box(
    double lat,
    double lng,
    double hdg,
    double along,
    double len,
    double across,
    double wid,
    double base,
    double top,
    String color,
    double chamfer,
  ) {
    final t = hdg * math.pi / 180;
    final fx = math.sin(t), fy = math.cos(t); // adelante (este, norte)
    final rx = math.cos(t), ry = -math.sin(t); // derecha
    final mLat = 1 / 110540;
    final mLng = 1 / (111320 * math.cos(lat * math.pi / 180));
    List<double> corner(double a, double c) {
      final al = along + a, ac = across + c;
      final east = fx * al + rx * ac;
      final north = fy * al + ry * ac;
      return [lng + east * mLng, lat + north * mLat];
    }

    final l = len / 2, w = wid / 2;
    final ch = math.min(chamfer, math.min(l, w) * .9);
    final List<List<double>> ring;
    if (ch <= 0) {
      ring = [corner(l, -w), corner(l, w), corner(-l, w), corner(-l, -w), corner(l, -w)];
    } else {
      // Esquinas redondeadas: un arco de 4 tramos en cada una.
      const steps = 4;
      final pts = <List<double>>[];
      for (final k in const [(1.0, 1.0, 0.0), (-1.0, 1.0, 90.0), (-1.0, -1.0, 180.0), (1.0, -1.0, 270.0)]) {
        for (var i = 0; i <= steps; i++) {
          final a = (k.$3 + 90.0 * i / steps) * math.pi / 180;
          pts.add(corner(k.$1 * (l - ch) + ch * math.cos(a), k.$2 * (w - ch) + ch * math.sin(a)));
        }
      }
      pts.add(pts.first);
      ring = pts;
    }
    return {
      'type': 'Feature',
      'properties': {'color': color, 'h': top, 'b': base},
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

/// Paleta exacta extraída de los renders de referencia (en ruta), más variantes fuera de ruta y sin señal.
class _Livery {
  const _Livery({
    required this.body,
    required this.roof,
    required this.skirt,
    required this.roofUnit,
    required this.dot,
  });

  final String body;
  final String roof;
  final String skirt;
  final String roofUnit;
  final String dot;

  String get frame => '#1B1622'; // marco oscuro continuo de ventanillas y parabrisas
  String get glass => '#2D2738'; // cristal oscuro
  String get slot => '#6C2A4D'; // rejillas del aire acondicionado
  String get tire => '#1E1824'; // neumático oscuro
  String get hub => body; // rin rosa
  String get light => '#FFF0F6'; // faros blanco-rosado
  String get tail => '#FF5C8A'; // luces traseras

  static const onRoute = _Livery(
    body: '#F988BC',
    roof: '#FFA3CE',
    skirt: '#EB5C99',
    roofUnit: '#EE629E',
    dot: '#EB5C99',
  );
  static const offRoute = _Livery(
    body: '#E5484D',
    roof: '#EE7074',
    skirt: '#B3303A',
    roofUnit: '#C93A42',
    dot: '#D62828',
  );
  static const stale = _Livery(
    body: '#B9B2B6',
    roof: '#D0CACD',
    skirt: '#8D878B',
    roofUnit: '#A39DA1',
    dot: '#8A8A8A',
  );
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