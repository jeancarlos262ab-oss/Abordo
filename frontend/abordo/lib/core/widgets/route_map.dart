import 'dart:async';
import 'dart:math' as math;

import '../network/network_activity.dart';
import 'big_loader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../network/api_exception.dart';
import '../services/road_router.dart';
import '../state/live_buses_provider.dart';
import '../state/routes_provider.dart';
import '../utils/live_bus.dart';
import '../utils/route_info.dart';
import '../utils/route_path.dart';
import 'bus_layer.dart';
import 'dialogs.dart';
import 'state_views.dart';

/// Vistas del mapa que el usuario puede elegir (como en cualquier app de mapas).
enum MapKind {
  standard('Estándar', Icons.map_outlined, 'https://tiles.openfreemap.org/styles/liberty'),
  light('Claro', Icons.wb_sunny_outlined, 'https://tiles.openfreemap.org/styles/positron'),
  detailed('Detallado', Icons.location_city_outlined, 'https://tiles.openfreemap.org/styles/bright'),
  satellite('Satélite', Icons.satellite_alt_outlined, _satelliteStyle);

  const MapKind(this.label, this.icon, this.style);
  final String label;
  final IconData icon;
  final String style;
}

// Imágenes de satélite de Esri (revisa sus términos de uso antes de publicar la app).
const _satelliteStyle = '{"version":8,"sources":{"sat":{"type":"raster","tiles":["https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"],"tileSize":256,"maxzoom":19,"attribution":"Esri, Maxar, Earthstar Geographics"}},"layers":[{"id":"sat","type":"raster","source":"sat"}]}';

/// Mapa normal (MapLibre + OpenFreeMap, sin llaves) que muestra el recorrido de una ruta.
/// Con [controls] trae lo de cualquier app de mapas: cambiar de vista, zoom, brújula,
/// mi ubicación y volver a centrar la ruta.
class RouteMap extends StatefulWidget {
  const RouteMap({
    super.key,
    this.path,
    this.stops = const [],
    this.height = 260,
    this.interactive = true,
    this.controls = true,
    this.caption,
    this.onTap,
    this.controlsTop = 10,
    this.controlsBottom = 10,
    this.routes = const [],
    this.selectedId,
    this.showLoader = true,
    this.loaderTop = 12,
    this.onReady,
    this.buses = const [],
    this.followBusId,
  });

  /// Recorrido suelto a dibujar. Null = no se dibuja nada (sin rutas de ejemplo).
  final RoutePath? path;

  /// Inicio, paradas y fin del recorrido suelto [path] (las rutas de [routes] ya traen los suyos).
  final List<RouteStop> stops;

  /// Varias rutas a la vez (cada una de su color). Si se da, tiene prioridad sobre [path].
  final List<RouteInfo> routes;

  /// Ruta resaltada (las demás se atenúan y el mapa se centra en ella). Null = todas por igual.
  final String? selectedId;

  /// Gira negro en la esquina superior derecha mientras el mapa carga.
  final bool showLoader;
  final double loaderTop;

  /// Buses en vivo a dibujar en 3D (se deslizan suave entre una posición y la siguiente).
  final List<LiveBus> buses;

  /// Bus que la cámara sigue (y gira con él al dar vueltas). Null = cámara libre.
  final String? followBusId;

  /// Se llama una vez cuando el mapa terminó de cargar.
  final VoidCallback? onReady;

  /// Distancia de los botones laterales al borde de abajo (para dejar sitio a una barra debajo).
  final double controlsBottom;
  final double height;

  /// Mover, hacer zoom, girar e inclinar con los dedos.
  final bool interactive;

  /// Botones del mapa (vista, zoom, 3D, ubicación, centrar).
  final bool controls;

  /// Texto opcional sobre el mapa (p. ej. el nombre de la ruta).
  final String? caption;

  /// Si se da, el mapa es una vista previa: un toque ejecuta esto (p. ej. abrir en pantalla completa).
  final VoidCallback? onTap;

  /// Distancia de los botones laterales al borde de arriba (para dejar sitio a una barra encima).
  final double controlsTop;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  MapLibreMapController? _map;
  MapKind _kind = MapKind.light;
  int _attempt = 0; // cada intento crea el mapa de nuevo (si uno se queda sin cargar, se reintenta solo)
  bool _failed = false; // se agotaron los reintentos: se muestra "Reintentar"
  Timer? _watchdog;
  bool _ready = false;
  bool _styleLoaded = false;
  bool _is3d = true;
  bool _located = false;
  LatLng? _me; // última posición propia conocida (el punto azul): se usa para acercar al tocarlo
  StreamSubscription<Position>? _meSub;
  CameraPosition? _keepCam; // cámara a conservar al cambiar de vista (el mapa se vuelve a crear)

  int _gen = 0; // evita que dos redibujados seguidos se mezclen
  final _bus = BusLayer();
  String? _followId;

  // Dedos sobre el mapa: mientras hay alguno, la cámara de "seguir" se queda quieta para que el zoom y el giro
  // funcionen. Si arrastras con UN dedo (mover el mapa), se deja de seguir, como en cualquier app de mapas.
  int _pointers = 0;
  int _maxPointers = 0;
  Offset? _downAt;
  bool _panned = false;
  bool get _touching => _pointers > 0;

  void _pointerDown(PointerDownEvent e) {
    _bus.pauseFor(const Duration(seconds: 8)); // con los dedos encima no se redibujan los buses (el zoom va fluido)
    _pointers++;
    if (_pointers > _maxPointers) _maxPointers = _pointers;
    if (_pointers == 1) {
      _downAt = e.position;
      _panned = false;
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    final d = _downAt;
    if (_pointers == 1 && d != null && (e.position - d).distance > 14) _panned = true;
    _bus.pauseFor(const Duration(seconds: 8));
  }

  void _pointerUp(PointerEvent e) {
    if (_pointers > 0) _pointers--;
    if (_pointers > 0) return;
    if (_followId != null && _maxPointers == 1 && _panned) setState(() => _followId = null);
    if (_maxPointers > 1) _userRotated = true; // pellizco/giro: la cámara de seguir ya no te gira el mapa
    // La inercia del gesto (el mapa sigue deslizándose un momento) termina sola: la cámara de seguir y el redibujado
    // de los buses esperan a que acabe, en vez de pisarla.
    _holdFollow(const Duration(milliseconds: 1200));
    _bus.pauseFor(const Duration(milliseconds: 1200));
    _maxPointers = 0;
    _downAt = null;
  }

  @override
  void initState() {
    super.initState();
    _followId = widget.followBusId;
    _bus.onFrame = _onBusFrame;
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _meSub?.cancel();
    _bus.dispose();
    super.dispose();
  }

  // Mientras el usuario toca el mapa, o una animación de cámara (zoom al tocar un bus, botones, centrar…) sigue en
  // marcha, la cámara de "seguir" se queda quieta. Antes seguía moviendo la cámara cada cuadro con un zoom ya viejo y
  // eso cancelaba la animación y "regresaba" el mapa a donde estaba.
  DateTime _holdUntil = DateTime.fromMillisecondsSinceEpoch(0);
  bool _userRotated = false; // el usuario giró/pellizcó el mapa: se respeta su giro hasta que vuelva a pulsar "seguir"
  double? _lastBearing;

  void _holdFollow(Duration d) {
    final until = DateTime.now().add(d);
    if (until.isAfter(_holdUntil)) _holdUntil = until;
  }

  bool get _followHeld => _touching || DateTime.now().isBefore(_holdUntil);

  /// Animación de cámara que la cámara de "seguir" no pisa.
  Future<void> _animate(CameraUpdate u) async {
    _holdFollow(const Duration(milliseconds: 1500));
    await _map?.animateCamera(u);
    _holdFollow(const Duration(milliseconds: 400));
  }

  static double _angleDiff(double a, double b) => (((a - b + 540) % 360) - 180).abs();

  void _resetFollowRotation() {
    _userRotated = false;
    _lastBearing = null;
  }

  /// La cámara va pegada al bus seguido (y gira para que el frente del bus apunte hacia arriba).
  /// Solo mueve el centro (y el giro): el zoom y la inclinación son del usuario y no se tocan.
  void _onBusFrame(String id, double lat, double lng, double heading) {
    final c = _map;
    if (c == null || _followId != id || _followHeld) return;
    c.moveCamera(CameraUpdate.newLatLng(LatLng(lat, lng)));
    if (_userRotated) return;
    final last = _lastBearing;
    if (last == null || _angleDiff(last, heading) > 1.5) {
      _lastBearing = heading;
      c.moveCamera(CameraUpdate.bearingTo(heading));
    }
  }

  void _startFollow() {
    _resetFollowRotation();
    final z = _map?.cameraPosition?.zoom ?? 0;
    if (z < 18) _animate(CameraUpdate.zoomTo(19)); // de cerca el bus se ve a su escala real
  }

  void _toggleFollow() {
    if (_followId != null) {
      setState(() => _followId = null);
      return;
    }
    if (widget.buses.isEmpty) return;
    setState(() => _followId = widget.followBusId ?? widget.buses.first.id);
    _startFollow();
  }

  static const _tilt3d = 60.0;
  double get _tilt => _is3d ? _tilt3d : 0;

  /// México completo: lo que se ve mientras aún no hay ninguna ruta que mostrar.
  static const _mexico = LatLng(23.6345, -102.5528);

  /// Rutas con trazo, ya con su color. Sin `routes` se dibuja el [RouteMap.path] suelto.
  List<({RouteInfo? info, List<LatLng> line, Color color, bool selected})> get _lines {
    if (widget.routes.isEmpty) {
      final path = widget.path;
      if (path == null) return const [];
      return [(info: null, line: path.points.map((p) => LatLng(p.lat, p.lng)).toList(), color: AppColors.routeLine, selected: true)];
    }
    final out = <({RouteInfo? info, List<LatLng> line, Color color, bool selected})>[];
    for (var i = 0; i < widget.routes.length; i++) {
      final r = widget.routes[i];
      if (!r.hasPath) continue;
      out.add((
        info: r,
        line: r.path!.points.map((p) => LatLng(p.lat, p.lng)).toList(),
        color: RouteInfo.colorAt(i),
        selected: widget.selectedId == null || widget.selectedId == r.id,
      ));
    }
    return out;
  }

  /// Puntos que debe abarcar la cámara: la ruta elegida o todas.
  List<LatLng> get _focus {
    final lines = _lines;
    final chosen = widget.selectedId == null ? lines : lines.where((l) => l.info?.id == widget.selectedId).toList();
    return [for (final l in (chosen.isEmpty ? lines : chosen)) ...l.line];
  }

  LatLngBounds? get _bounds {
    final pts = _focus;
    if (pts.length < 2) return null;
    final lats = pts.map((e) => e.latitude), lngs = pts.map((e) => e.longitude);
    return LatLngBounds(
      southwest: LatLng(lats.reduce((a, b) => a < b ? a : b), lngs.reduce((a, b) => a < b ? a : b)),
      northeast: LatLng(lats.reduce((a, b) => a > b ? a : b), lngs.reduce((a, b) => a > b ? a : b)),
    );
  }

  LatLng get _center {
    final b = _bounds;
    if (b == null) return widget.buses.isEmpty ? _mexico : LatLng(widget.buses.first.lat, widget.buses.first.lng);
    return LatLng((b.southwest.latitude + b.northeast.latitude) / 2, (b.southwest.longitude + b.northeast.longitude) / 2);
  }

  /// Dibuja todas las rutas. Se llama al cargar un estilo (también al cambiar de vista) y cuando
  /// cambian las rutas o la ruta elegida.
  Future<void> _draw() async {
    final c = _map;
    if (c == null || !_styleLoaded) return;
    final gen = ++_gen;
    // Primero se calcula el camino por calle de cada ruta y recién entonces se dibuja todo junto (sin parpadeos).
    final lines = _lines;
    final roads = await Future.wait([for (final l in lines) _roadGeometry(l.info?.stops ?? widget.stops, l.line)]);
    if (gen != _gen || !mounted) return;
    await c.clearLines();
    await c.clearCircles();
    final multi = widget.routes.isNotEmpty;
    for (var n = 0; n < lines.length; n++) {
      final l = lines[n];
      if (gen != _gen || !mounted) return;
      final hex = RouteInfo.hex(l.color);
      final strong = l.selected;
      final opacity = strong ? 1.0 : .35;
      await c.addLine(LineOptions(geometry: roads[n], lineColor: hex, lineWidth: strong ? 5 : 3, lineJoin: 'round', lineOpacity: opacity));
      // Salida y destino (en el modo de varias rutas, solo de la ruta resaltada).
      if (!multi || (strong && widget.selectedId != null)) {
        // Paradas intermedias que marcó el dueño (círculos chicos); inicio blanco y fin del color de la ruta.
        final stops = l.info?.stops ?? widget.stops;
        for (var i = 1; i < stops.length - 1; i++) {
          await c.addCircle(CircleOptions(geometry: LatLng(stops[i].lat, stops[i].lng), circleRadius: 6, circleColor: hex));
        }
        await c.addCircle(CircleOptions(geometry: l.line.first, circleRadius: 9, circleColor: '#231F20'));
        await c.addCircle(CircleOptions(geometry: l.line.last, circleRadius: 10, circleColor: hex));
      }
    }
  }

  static bool _sameStops(List<RouteStop> a, List<RouteStop> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].lat != b[i].lat || a[i].lng != b[i].lng) return false;
    }
    return true;
  }

  static bool _samePath(RoutePath? a, RoutePath? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    final p = a.points, q = b.points;
    if (p.length != q.length) return false;
    for (var i = 0; i < p.length; i++) {
      if (p[i].lat != q[i].lat || p[i].lng != q[i].lng) return false;
    }
    return true;
  }

  static bool _sameRoutes(List<RouteInfo> a, List<RouteInfo> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || !_samePath(a[i].path, b[i].path) || !_sameStops(a[i].stops, b[i].stops)) return false;
    }
    return true;
  }

  /// Trazos con más puntos que esto ya vienen siguiendo las calles: se dibujan tal cual.
  static const _roadLikePoints = 60;

  /// Camino por calle de una ruta. El servidor suele guardar solo los puntos que marcó el dueño (y unirlos en
  /// línea recta), así que aquí se vuelve a trazar por las calles pasando por esos puntos, igual que en el editor.
  /// Si no hay servicio de calles, se dibuja el trazo original.
  Future<List<LatLng>> _roadGeometry(List<RouteStop> stops, List<LatLng> line) async {
    if (line.length > _roadLikePoints) return line;
    final waypoints = stops.length >= 2 ? [for (final s in stops) LatLng(s.lat, s.lng)] : line;
    if (waypoints.length < 2) return line;
    try {
      return await RoadRouter.instance.through(waypoints);
    } catch (_) {
      return line;
    }
  }

  Future<void> _onStyleLoaded() async {
    _watchdog?.cancel();
    if (!mounted) return;
    // Primero se marca como listo (el mapa ya se ve) y luego se dibuja: el cálculo de calles puede tardar o fallar
    // sin que por eso el mapa se quede "cargando".
    setState(() {
      _styleLoaded = true;
      _failed = false;
    });
    if (!_ready) {
      setState(() => _ready = true);
      widget.onReady?.call();
      _fit(animate: false);
    }
    await _draw();
    final c = _map;
    if (c != null && mounted) await _bus.attach(c, widget.buses);
  }

  @override
  void didUpdateWidget(RouteMap old) {
    super.didUpdateWidget(old);
    if (widget.followBusId != old.followBusId) {
      _followId = widget.followBusId;
      if (_followId != null) _startFollow();
    }
    if (!_styleLoaded) return;
    _bus.update(widget.buses);
    // Se compara el CONTENIDO, no la instancia: cada consulta al servidor (cada pocos segundos) trae objetos nuevos con
    // los mismos datos, y antes eso redibujaba las rutas y reencuadraba la cámara, "regresando" el mapa a cada rato.
    if (!_sameRoutes(old.routes, widget.routes) || old.selectedId != widget.selectedId || !_samePath(old.path, widget.path) || !_sameStops(old.stops, widget.stops)) {
      _draw();
      if (_followId == null) _fit();
    }
  }

  Future<void> _fit({bool animate = true}) async {
    final b = _bounds;
    if (b == null) {
      // Sin rutas dibujadas: si hay buses, se encuadra el primero; si no, se queda la vista general.
      if (widget.buses.isNotEmpty) await _map?.moveCamera(CameraUpdate.newLatLngZoom(LatLng(widget.buses.first.lat, widget.buses.first.lng), 15));
      return;
    }
    final u = CameraUpdate.newLatLngBounds(b, left: 48, top: 56, right: 48, bottom: 48);
    if (animate) {
      await _animate(u);
    } else {
      await _map?.moveCamera(u);
    }
    await _map?.moveCamera(CameraUpdate.tiltTo(_tilt));
  }

  /// Al tocar un bus (su punto o su modelo 3D) o tu punto azul de ubicación, la cámara hace zoom hasta ahí.
  Future<void> _onMapTap(LatLng tap) async {
    final c = _map;
    if (c == null) return;
    final zoom = c.cameraPosition?.zoom ?? 13;
    final cosLat = math.cos(tap.latitude * math.pi / 180);
    // Tolerancia de ~52 px del dedo, convertida a metros según el zoom (el punto es chico y el bus 3D de lejos también).
    final tolM = 52 * 78271.5 * cosLat / math.pow(2, zoom);
    LatLng? target;
    var best = tolM;
    double distTo(double lat, double lng) {
      final dy = (lat - tap.latitude) * 111320;
      final dx = (lng - tap.longitude) * 111320 * cosLat;
      return math.sqrt(dx * dx + dy * dy);
    }

    for (final b in widget.buses) {
      final shown = _bus.positionOf(b.id);
      final lat = shown?.lat ?? b.lat, lng = shown?.lng ?? b.lng;
      final d = distTo(lat, lng);
      if (d <= best) {
        best = d;
        target = LatLng(lat, lng);
      }
    }
    // Mi ubicación (el punto azul), si está activada.
    final me = _located ? _me : null;
    if (me != null) {
      final d = distTo(me.latitude, me.longitude);
      if (d <= best) {
        best = d;
        target = me;
      }
    }
    if (target == null) return;
    await _animate(CameraUpdate.newLatLngZoom(target, math.max(zoom, 18.0)));
  }

  Future<void> _toggle3d() async {
    setState(() => _is3d = !_is3d);
    await _animate(CameraUpdate.tiltTo(_tilt));
  }

  Future<void> _goToMe() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) showMessage(context, 'Activa el permiso de ubicación para verte en el mapa.', error: true);
        return;
      }
      setState(() => _located = true); // muestra el punto azul
      _meSub ??= Geolocator.getPositionStream(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5))
          .listen((p) => _me = LatLng(p.latitude, p.longitude), onError: (_) {});
      final pos = await Geolocator.getCurrentPosition();
      _me = LatLng(pos.latitude, pos.longitude);
      await _animate(CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), 16));
    } catch (_) {
      if (mounted) showMessage(context, 'No pudimos obtener tu ubicación.', error: true);
    }
  }

  /// Si el mapa no termina de cargar su estilo (red lenta, plataforma que no avisó), se vuelve a crear solo en vez de
  /// quedarse cargando para siempre; tras 3 intentos se ofrece "Reintentar".
  void _armWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 12), () {
      if (!mounted || _styleLoaded) return;
      final cam = _map?.cameraPosition;
      setState(() {
        if (cam != null) _keepCam = cam;
        _map = null;
        if (_attempt >= 2) {
          _failed = true;
        } else {
          _attempt++;
          _armWatchdog();
        }
      });
    });
  }

  void _retry() {
    setState(() {
      _failed = false;
      _attempt++;
      _map = null;
      _styleLoaded = false;
    });
    _armWatchdog();
  }

  /// Cambiar de vista vuelve a crear el mapa (en vez de cambiarle el estilo "en caliente", que a veces se quedaba en la
  /// vista anterior o perdía las rutas): se guarda la cámara, se quita el mapa viejo y se crea el nuevo en el mismo sitio.
  Future<void> _pickKind() async {
    final chosen = await pickMapKind(context, _kind);
    if (chosen == null || chosen == _kind || !mounted) return;
    final cam = _map?.cameraPosition;
    setState(() {
      if (cam != null) _keepCam = cam;
      _kind = chosen;
      _attempt = 0;
      _failed = false;
      _map = null;
      _styleLoaded = false;
      _gen++;
    });
    _armWatchdog();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final Widget map = _failed
        ? const SizedBox.shrink()
        : MapLibreMap(
      key: ValueKey('${_kind.name}-$_attempt'),
      styleString: _kind.style,
      initialCameraPosition: _keepCam ??
          CameraPosition(
            target: _center,
            zoom: _bounds == null ? (widget.buses.isEmpty ? 4.5 : 15) : 12,
            tilt: _bounds == null && widget.buses.isEmpty ? 0 : _tilt, // sin rutas se ve el país/planeta: sin inclinar
          ),
      minMaxZoomPreference: const MinMaxZoomPreference(0, 22), // se puede alejar hasta ver el planeta entero
      onMapCreated: (c) {
        _map = c;
        if (!_styleLoaded) _armWatchdog();
      },
      onStyleLoadedCallback: _onStyleLoaded,
      onMapClick: widget.interactive && widget.onTap == null ? (_, ll) => _onMapTap(ll) : null,
      onCameraIdle: () {
        final z = _map?.cameraPosition?.zoom;
        if (z != null) _bus.setZoom(z);
      },
      compassEnabled: false, // la brújula está entre los botones laterales
      myLocationEnabled: _located,
      rotateGesturesEnabled: widget.interactive,
      tiltGesturesEnabled: widget.interactive,
      scrollGesturesEnabled: widget.interactive,
      zoomGesturesEnabled: widget.interactive,
      doubleClickZoomEnabled: widget.interactive,
      gestureRecognizers: widget.interactive ? {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())} : null,
    );

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: p.field),
          Listener(
            onPointerDown: _pointerDown,
            onPointerMove: _pointerMove,
            onPointerUp: _pointerUp,
            onPointerCancel: _pointerUp,
            child: map,
          ),
          if (_failed)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('No pudimos cargar el mapa.', style: text.bodyMedium),
                  TextButton(onPressed: _retry, child: const Text('Reintentar')),
                ],
              ),
            ),
          if (widget.showLoader && !_failed && (!_ready || !_styleLoaded)) Positioned(right: 14, top: widget.loaderTop, child: const MapLoader()),
          if (widget.caption != null)
            Positioned(
              left: 12,
              bottom: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: p.border)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(AppIcons.bus, size: 16, color: AppColors.ink),
                    const SizedBox(width: 6),
                    Text(widget.caption!, style: text.labelMedium?.copyWith(color: AppColors.ink)),
                  ]),
                ),
              ),
            ),
          if (widget.controls && widget.interactive)
            Positioned(
              right: 10,
              top: widget.controlsTop,
              bottom: widget.controlsBottom,
              // Todos los controles del mapa en una sola columna lateral (con scroll si la pantalla es baja).
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MapButton(icon: Icons.layers_outlined, label: 'Vista del mapa', onTap: _pickKind),
                    const SizedBox(height: 8),
                    MapButton(label: _is3d ? 'Cambiar a 2D' : 'Cambiar a 3D', active: _is3d, onTap: _toggle3d, text: _is3d ? '3D' : '2D'),
                    const SizedBox(height: 8),
                    MapButton(icon: Icons.explore_outlined, label: 'Orientar al norte', onTap: () {
                      _userRotated = true; // orientado al norte a propósito: la cámara de seguir no lo gira
                      _animate(CameraUpdate.bearingTo(0));
                    }),
                    const SizedBox(height: 8),
                    MapButton(
                      icon: Icons.route_outlined,
                      label: 'Centrar las rutas',
                      onTap: () {
                        if (_followId != null) setState(() => _followId = null);
                        _fit();
                      },
                    ),
                    if (widget.buses.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      MapButton(icon: Icons.directions_bus, label: _followId == null ? 'Seguir el bus' : 'Dejar de seguir el bus', active: _followId != null, onTap: _toggleFollow),
                    ],
                    const SizedBox(height: 8),
                    MapButton(icon: Icons.my_location, label: 'Mi ubicación', active: _located, onTap: _goToMe),
                    const SizedBox(height: 8),
                    MapButton(icon: Icons.add, label: 'Acercar', onTap: () => _animate(CameraUpdate.zoomIn())),
                    const SizedBox(height: 8),
                    MapButton(icon: Icons.remove, label: 'Alejar', onTap: () => _animate(CameraUpdate.zoomOut())),
                  ],
                ),
              ),
            ),
          if (widget.onTap != null)
            Positioned.fill(
              child: Semantics(
                button: true,
                label: 'Abrir el mapa en pantalla completa',
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap),
              ),
            ),
        ],
      ),
    );
  }
}

/// Hoja para elegir la vista del mapa (Estándar, Claro, Detallado, Satélite). La usan el mapa de los pasajeros y el
/// editor de rutas del dueño, para que se vean y se manejen igual. Cuadrícula de 2×2 compacta, con una miniatura de cada vista.
Future<MapKind?> pickMapKind(BuildContext context, MapKind current) => showFormSheet<MapKind>(
      context,
      title: 'Vista del mapa',
      builder: (ctx) {
        const kinds = MapKind.values;
        Widget tile(MapKind k) => Expanded(child: MapKindTile(kind: k, selected: k == current, onTap: () => Navigator.of(ctx).pop(k)));
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < kinds.length; i += 2) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(children: [
                tile(kinds[i]),
                const SizedBox(width: 10),
                if (i + 1 < kinds.length) tile(kinds[i + 1]) else const Spacer(),
              ]),
            ],
          ],
        );
      },
    );

/// Botón redondo oscuro de los controles laterales del mapa (el mismo en todos los mapas de la app).
class MapButton extends StatelessWidget {
  const MapButton({this.icon, required this.label, required this.onTap, this.active = false, this.text});
  final IconData? icon;
  final String? text;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: AppColors.ink,
        shape: CircleBorder(side: active ? const BorderSide(color: Colors.white, width: 2) : BorderSide.none),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: text != null
                ? Center(child: Text(text!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)))
                : Icon(icon, size: 22, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Opción de la hoja de vistas: miniatura del mapa, nombre y una línea corta; la elegida lleva borde rosa y una marca.
class MapKindTile extends StatelessWidget {
  const MapKindTile({required this.kind, required this.selected, required this.onTap});
  final MapKind kind;
  final bool selected;
  final VoidCallback onTap;

  static String _hint(MapKind k) => switch (k) {
        MapKind.standard => 'Calles y parques',
        MapKind.light => 'Limpio y suave',
        MapKind.detailed => 'Con edificios',
        MapKind.satellite => 'Fotos aéreas',
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final r = BorderRadius.circular(Dimens.rMd);
    return Semantics(
      button: true,
      selected: selected,
      label: '${kind.label}. ${_hint(kind)}',
      excludeSemantics: true,
      child: Material(
        color: selected ? AppColors.roseButton.withOpacity(.2) : p.card,
        borderRadius: r,
        child: InkWell(
          borderRadius: r,
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: r,
              border: Border.all(color: selected ? AppColors.roseButton : p.border, width: selected ? 2 : 1),
            ),
            child: Row(
              children: [
                SizedBox(width: 46, height: 46, child: _MapSwatch(kind: kind)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(kind.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelLarge?.copyWith(color: p.text, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(_hint(kind), maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(color: p.muted)),
                    ],
                  ),
                ),
                if (selected)
                  Container(
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.only(left: 4),
                    decoration: BoxDecoration(color: AppColors.roseButton, shape: BoxShape.circle),
                    child: const Icon(Icons.check_rounded, size: 14, color: AppColors.ink),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Miniatura de una vista del mapa: colores y trazos que recuerdan al estilo real.
class _MapSwatch extends StatelessWidget {
  const _MapSwatch({required this.kind});
  final MapKind kind;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(Dimens.rSm),
        child: CustomPaint(painter: _SwatchPainter(kind)),
      );
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter(this.kind);
  final MapKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    final sat = kind == MapKind.satellite;
    final (Color a, Color b) = switch (kind) {
      MapKind.standard => (const Color(0xFFF3EFE6), const Color(0xFFE7E2D4)),
      MapKind.light => (const Color(0xFFF7F5F6), const Color(0xFFE9E6E8)),
      MapKind.detailed => (const Color(0xFFE6ECF2), const Color(0xFFD5DEE8)),
      MapKind.satellite => (const Color(0xFF2F5A3F), const Color(0xFF16303F)),
    };
    canvas.drawRect(rect, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]).createShader(rect));

    Paint line(Color c, double wd) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = wd
      ..strokeCap = StrokeCap.round;
    if (sat) {
      canvas.drawCircle(Offset(w * .3, h * .7), w * .22, Paint()..color = const Color(0xFF3F7A52).withOpacity(.7));
      canvas.drawPath(Path()..moveTo(-2, h * .35)..quadraticBezierTo(w * .5, h * .2, w + 2, h * .5), line(const Color(0xFF8FB7C9).withOpacity(.8), 5));
    } else {
      if (kind == MapKind.standard) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * .06, h * .08, w * .3, h * .26), const Radius.circular(4)), Paint()..color = const Color(0xFFCFE5C4));
      if (kind == MapKind.detailed) {
        for (final r in [Rect.fromLTWH(w * .1, h * .12, w * .22, h * .2), Rect.fromLTWH(w * .62, h * .62, w * .26, h * .24)]) {
          canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), Paint()..color = const Color(0xFFC3CFDC));
        }
      }
      canvas.drawLine(Offset(-2, h * .62), Offset(w + 2, h * .4), line(Colors.white, 5));
      canvas.drawLine(Offset(w * .55, -2), Offset(w * .4, h + 2), line(Colors.white, 4));
    }
    // La ruta de ABORDO, en rosa, sobre todas las vistas.
    canvas.drawPath(Path()..moveTo(w * .12, h * .86)..quadraticBezierTo(w * .5, h * .7, w * .88, h * .16), line(AppColors.routeLine, 3));
    canvas.drawCircle(Offset(w * .88, h * .16), 3, Paint()..color = AppColors.ink);
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => old.kind != kind;
}

/// Girador de la esquina: solo el icono negro, sin fondo.
///
/// Mientras está en pantalla avisa al indicador global ([NetworkActivity.mapLoaders]) para que no
/// dibuje un segundo girador en la misma esquina.
class MapLoader extends StatefulWidget {
  const MapLoader({super.key});

  @override
  State<MapLoader> createState() => _MapLoaderState();
}

class _MapLoaderState extends State<MapLoader> {
  @override
  void initState() {
    super.initState();
    NetworkActivity.mapLoaderChange(1);
  }

  @override
  void dispose() {
    NetworkActivity.mapLoaderChange(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        label: 'Cargando',
        child: ExcludeSemantics(child: const BigLoader()),
      );
}

/// Mapa en pantalla completa con todos sus controles.
/// Sin [path] muestra **todas las rutas que los dueños han creado** (desde el servidor), cada una de su color,
/// con una tira abajo para elegir una; con [path] muestra solo ese recorrido.
class RouteMapPage extends ConsumerStatefulWidget {
  const RouteMapPage({super.key, this.path, this.title = 'Rutas'});
  final RoutePath? path;
  final String title;

  /// Ruta para abrir el mapa: entra con un desvanecido corto y la pantalla de abajo no se desliza ni se
  /// encima (con el deslizamiento global, el mapa nativo y la pantalla anterior se veían a la vez).
  static Route<void> route({RoutePath? path, String title = 'Rutas'}) => PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 200),
        reverseTransitionDuration: const Duration(milliseconds: 150),
        pageBuilder: (_, __, ___) => RouteMapPage(path: path, title: title),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
      );

  @override
  ConsumerState<RouteMapPage> createState() => _RouteMapPageState();
}

class _RouteMapPageState extends ConsumerState<RouteMapPage> {
  String? _selected;
  bool _mapReady = false;

  /// El mapa nativo se crea cuando la pantalla ya terminó de entrar: crearlo a media transición es lo
  /// más caro (y es cuando se notaba encimado y trabado).
  bool _mapOn = false;
  Animation<double>? _anim;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_mapOn || _anim != null) return;
    final a = ModalRoute.of(context)?.animation;
    if (a == null || a.status == AnimationStatus.completed) {
      _mapOn = true;
    } else {
      _anim = a..addStatusListener(_onAnim);
    }
  }

  void _onAnim(AnimationStatus st) {
    if (st != AnimationStatus.completed) return;
    _anim?.removeStatusListener(_onAnim);
    if (mounted) setState(() => _mapOn = true);
  }

  @override
  void dispose() {
    _anim?.removeStatusListener(_onAnim);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final all = widget.path == null;
    final async = all ? ref.watch(routesProvider) : null;
    final routes = async?.valueOrNull ?? const <RouteInfo>[];
    final drawable = routes.where((r) => r.hasPath).length;
    // Error o sin rutas: se muestra un aviso a pantalla completa (sin mapa detrás) en lugar de un mapa vacío.
    final blocked = all && async != null && (async.hasError || (!async.isLoading && drawable == 0));
    final loading = !blocked && (!_mapOn || !_mapReady || (async?.isLoading ?? false));
    const chipsH = 44.0;
    final showChips = all && routes.isNotEmpty;
    final selectedRoute = _selected == null ? null : routes.where((r) => r.id == _selected).firstOrNull;
    // Unidades en servicio ahora (de la ruta elegida, o de todas).
    final allBuses = all ? (ref.watch(liveBusesProvider).valueOrNull ?? const <LiveBus>[]) : const <LiveBus>[];
    final buses = _selected == null ? allBuses : [for (final b in allBuses) if ('${b.routeId}' == _selected) b];
    final bottomInset = media.padding.bottom + 10 + (showChips ? chipsH + 10 : 0);

    return Scaffold(
      // Equivale a una barra rosa escondida: nadie la ve, pero fija los iconos del celular en negro
      // (y no heredan el blanco del inicio).
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // El mapa ocupa toda la pantalla, hasta los bordes.
            if (blocked)
              const SizedBox.shrink()
            else if (!_mapOn)
              ColoredBox(color: p.field)
            else
            LayoutBuilder(
              builder: (context, c) => RouteMap(
                path: widget.path,
                routes: routes,
                selectedId: _selected,
                height: c.maxHeight,
                controlsTop: media.padding.top + 64 + 12,
                controlsBottom: bottomInset,
                showLoader: false, // el girador va en la cabecera, encima del degradado
                buses: buses,
                onReady: () => setState(() => _mapReady = true),
              ),
            ),
            if (blocked)
              // Aviso a todo el ancho y alto, debajo de la cabecera.
              Positioned.fill(
                child: ColoredBox(
                  color: p.background,
                  child: Padding(
                    padding: EdgeInsets.only(top: media.padding.top + 64, bottom: media.padding.bottom),
                    child: SizedBox.expand(
                      child: async!.hasError
                          ? MessageView(
                              icon: AppIcons.mapPin,
                              message: _errorText(async.error),
                              actionLabel: 'Reintentar',
                              onAction: () => ref.invalidate(routesProvider),
                            )
                          : const MessageView(icon: AppIcons.mapPin, message: 'Aún no hay rutas con recorrido. Aparecerán aquí cuando los dueños las registren.'),
                    ),
                  ),
                ),
              ),
            // Botón de regreso y título encima del mapa, sobre un degradado suave para que se lean.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [p.background.withOpacity(.95), p.background.withOpacity(0)],
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: SizedBox(
                    height: 64,
                    child: Row(
                      children: [
                        const SizedBox(width: 4),
                        IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          tooltip: 'Regresar',
                          style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: AppColors.ink, fixedSize: const Size.square(48)),
                          icon: const Icon(AppIcons.back, size: 24),
                        ),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(widget.title, textAlign: TextAlign.center, style: text.titleLarge?.copyWith(color: AppColors.ink), overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        // Esquina superior derecha: girador negro mientras carga el mapa o las rutas.
                        SizedBox(width: 52, child: loading ? const Center(child: MapLoader()) : null),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (selectedRoute != null)
              Positioned(
                left: 12,
                right: 68, // deja libres los botones laterales del mapa
                bottom: media.padding.bottom + 10 + chipsH + 10,
                child: _RouteCard(route: selectedRoute, color: RouteInfo.colorAt(routes.indexOf(selectedRoute)), live: buses.length),
              ),
            if (showChips)
              Positioned(
                left: 0,
                right: 0,
                bottom: media.padding.bottom + 10,
                height: chipsH,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    _RouteChip(label: 'Todas', color: AppColors.ink, selected: _selected == null, onTap: () => setState(() => _selected = null)),
                    for (var i = 0; i < routes.length; i++)
                      if (routes[i].hasPath)
                        _RouteChip(
                          label: routes[i].name,
                          color: RouteInfo.colorAt(i),
                          selected: _selected == routes[i].id,
                          onTap: () => setState(() => _selected = _selected == routes[i].id ? null : routes[i].id),
                        ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Mensaje claro según el fallo: el 404 significa que el servidor aún no tiene el listado de rutas.
String _errorText(Object? e) {
  if (e is ApiException) {
    if (e.status == 404) return 'El servidor aún no tiene el listado de rutas (GET /public/routes).';
    return e.message;
  }
  return 'No pudimos cargar las rutas.';
}

/// Ficha de la ruta elegida: cuántas unidades la hacen y su inicio, paradas y fin.
class _RouteCard extends StatelessWidget {
  const _RouteCard({required this.route, required this.color, this.live = 0});
  final RouteInfo route;
  final Color color;

  /// Unidades de esta ruta en servicio ahora.
  final int live;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final stops = route.stops;
    String nameOf(int i, String fallback) => stops[i].name.isEmpty ? fallback : stops[i].name;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: p.background, borderRadius: BorderRadius.circular(Dimens.rLg), border: Border.all(color: p.border)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: AppColors.ink, width: 1.5))),
            const SizedBox(width: 8),
            Expanded(child: Text(route.name, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text(
              live > 0 ? '$live en ruta, ${route.units} ${route.units == 1 ? 'unidad' : 'unidades'}' : '${route.units} ${route.units == 1 ? 'unidad' : 'unidades'}',
              style: text.bodySmall?.copyWith(color: p.muted),
            ),
          ]),
          if (stops.length >= 2) ...[
            const SizedBox(height: 6),
            Text('${nameOf(0, 'Inicio')}  →  ${nameOf(stops.length - 1, 'Fin')}', style: text.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (stops.length > 2)
              Text(
                '${stops.length - 2} ${stops.length - 2 == 1 ? 'parada' : 'paradas'}: ${[for (var i = 1; i < stops.length - 1; i++) nameOf(i, 'Parada $i')].join(', ')}',
                style: text.bodySmall?.copyWith(color: p.muted),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ],
      ),
    );
  }
}

class _RouteChip extends StatelessWidget {
  const _RouteChip({required this.label, required this.color, required this.selected, required this.onTap});
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: selected ? AppColors.ink : Colors.white,
          shape: StadiumBorder(side: BorderSide(color: AppColors.ink, width: selected ? 0 : 1.5)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: selected ? Colors.white : AppColors.ink, width: 1.5))),
                  const SizedBox(width: 8),
                  Text(label, style: text.labelLarge?.copyWith(color: selected ? Colors.white : AppColors.ink)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
