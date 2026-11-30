import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/services/road_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/route_map.dart' show MapButton, MapKind, MapLoader, pickMapKind;
import '../state/owner_providers.dart';

/// Pantalla donde el dueño traza su ruta tocando el mapa: el **primer punto es el inicio**, el **último el fin**
/// y los de en medio son las **paradas**. Devuelve la [RouteInfo] guardada (o null si se cierra sin guardar).
///
/// Cada toque se **ajusta a la calle más cercana** (si toca una casa, un terreno o cualquier cosa que no sea
/// calle, el punto se mueve a la calle de al lado) y el trazo entre puntos **sigue las calles**, como al marcar
/// un destino en GTA.
class RouteEditorPage extends ConsumerStatefulWidget {
  const RouteEditorPage({super.key, this.route});

  /// Ruta que se edita; null para crear una nueva.
  final RouteInfo? route;

  static Route<RouteInfo?> open({RouteInfo? route}) => MaterialPageRoute<RouteInfo?>(builder: (_) => RouteEditorPage(route: route));

  @override
  ConsumerState<RouteEditorPage> createState() => _RouteEditorPageState();
}

class _RouteEditorPageState extends ConsumerState<RouteEditorPage> {
  static const _maxPoints = 60;
  static const _mexico = LatLng(23.6345, -102.5528);
  /// Mismo color que el recorrido en el mapa del pasajero.
  static final _color = RouteInfo.hex(AppColors.rose);
  static const _tilt3d = 60.0;

  /// Si la calle más cercana está más lejos que esto, se rechaza el toque (p. ej. en medio del campo o del mar).
  static const _maxSnapMeters = 300.0;
  final _router = RoadRouter.instance;

  late final _name = TextEditingController(text: widget.route?.name);
  late List<RouteStop> _stops = List.of(widget.route?.stops ?? const []);

  /// `_legs[i]` es el camino por calle entre `_stops[i]` y `_stops[i + 1]`.
  List<List<LatLng>> _legs = [];

  /// Dónde tocó la persona mientras se ajusta a la calle (se muestra como un punto gris).
  LatLng? _pending;

  /// Los cambios se hacen de uno en uno y en orden, aunque la persona toque rápido.
  Future<void> _queue = Future.value();
  int _working = 0;

  MapLibreMapController? _map;
  MapKind _kind = MapKind.light;
  int _attempt = 0; // cada intento crea el mapa de nuevo (si uno se queda sin cargar, se reintenta solo)
  bool _failed = false;
  Timer? _watchdog;
  bool _styleLoaded = false;
  bool _mapOn = false; // el mapa nativo se crea al terminar la transición de entrada
  bool _ready = false;
  bool _busy = false;
  bool _located = false;
  CameraPosition? _keepCam; // cámara a conservar al cambiar de vista (el mapa se vuelve a crear)
  bool _is3d = false; // como en el mapa del pasajero se puede inclinar; empieza plano para marcar con precisión
  double get _tilt => _is3d ? _tilt3d : 0;
  int _gen = 0;
  Animation<double>? _anim;

  bool get _editing => widget.route != null;

  @override
  void initState() {
    super.initState();
  }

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

  void _onAnim(AnimationStatus s) {
    if (s != AnimationStatus.completed) return;
    _anim?.removeStatusListener(_onAnim);
    if (mounted) setState(() => _mapOn = true);
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _anim?.removeStatusListener(_onAnim);
    _name.dispose();
    super.dispose();
  }

  LatLng _ll(RouteStop s) => LatLng(s.lat, s.lng);

  LatLngBounds? get _bounds {
    if (_stops.length < 2) return null;
    final lats = _stops.map((e) => e.lat), lngs = _stops.map((e) => e.lng);
    return LatLngBounds(
      southwest: LatLng(lats.reduce((a, b) => a < b ? a : b), lngs.reduce((a, b) => a < b ? a : b)),
      northeast: LatLng(lats.reduce((a, b) => a > b ? a : b), lngs.reduce((a, b) => a > b ? a : b)),
    );
  }

  /// Todo el camino por calle, de inicio a fin, en una sola lista.
  List<LatLng> get _line {
    final out = <LatLng>[];
    for (final l in _legs) {
      out.addAll(out.isEmpty ? l : l.skip(1));
    }
    return out;
  }

  String _label(int i) => i == 0 ? 'Inicio' : (i == _stops.length - 1 ? 'Fin' : 'Parada $i');

  // ───────────────────────────── mapa ─────────────────────────────

  Future<void> _draw() async {
    final c = _map;
    if (c == null || !_styleLoaded) return;
    final gen = ++_gen;
    await c.clearLines();
    await c.clearCircles();
    if (gen != _gen || !mounted) return;
    final line = _line;
    if (line.length >= 2) {
      await c.addLine(LineOptions(geometry: line, lineColor: _color, lineWidth: 5, lineJoin: 'round'));
    }
    final pending = _pending;
    if (pending != null) {
      await c.addCircle(CircleOptions(geometry: pending, circleRadius: 6, circleColor: '#9E9E9E', circleOpacity: .8));
    }
    for (var i = 0; i < _stops.length; i++) {
      if (gen != _gen || !mounted) return;
      final isStart = i == 0;
      final isEnd = i == _stops.length - 1 && _stops.length > 1;
      await c.addCircle(CircleOptions(
        geometry: _ll(_stops[i]),
        circleRadius: isStart || isEnd ? 11 : 7,
        circleColor: isStart ? '#231F20' : _color,
      ));
    }
  }

  Future<void> _onStyleLoaded() async {
    _watchdog?.cancel();
    if (!mounted) return;
    setState(() {
      _styleLoaded = true;
      _failed = false;
    });
    await _draw();
    if (!mounted || _ready) return;
    setState(() => _ready = true);
    final b = _bounds;
    if (b != null) {
      await _map?.moveCamera(CameraUpdate.newLatLngBounds(b, left: 48, top: 120, right: 48, bottom: 48));
      // Ruta que ya existía: sus puntos se ajustan a la calle y se le traza el camino por calles.
      _enqueue(_loadExisting);
    } else {
      // Sin puntos todavía: se abre donde está la persona (sin pedir permiso; si no hay posición, vista de México).
      try {
        final pos = await Geolocator.getLastKnownPosition();
        if (pos != null) await _map?.moveCamera(CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), 14));
      } catch (_) {}
    }
  }

  /// Pone en cola un cambio para que se apliquen en orden y se vea el girador mientras se calculan las calles.
  void _enqueue(Future<void> Function() job) {
    if (mounted) setState(() => _working++);
    _queue = _queue.then((_) => job()).catchError((_) {}).whenComplete(() {
      if (mounted) setState(() => _working--);
    });
  }

  /// Calcula el camino por calle entre cada par de puntos. Los tramos ya calculados salen de la memoria.
  Future<List<List<LatLng>>> _buildLegs(List<RouteStop> stops) async {
    final out = <List<LatLng>>[];
    for (var k = 0; k < stops.length - 1; k++) {
      final a = _ll(stops[k]), b = _ll(stops[k + 1]);
      try {
        out.add(await _router.leg(a, b));
      } catch (_) {
        out.add([a, b]); // sin servicio: línea recta solo en ese tramo, no se pierde el resto
      }
    }
    return out;
  }

  Future<void> _setStops(List<RouteStop> stops) async {
    final legs = await _buildLegs(stops);
    if (!mounted) return;
    setState(() {
      _stops = stops;
      _legs = legs;
    });
    await _draw();
  }

  Future<void> _loadExisting() async {
    final snapped = <RouteStop>[];
    for (final s in _stops) {
      try {
        final r = await _router.snap(LatLng(s.lat, s.lng));
        snapped.add(RouteStop(lat: r.point.latitude, lng: r.point.longitude, name: s.name));
      } catch (_) {
        snapped.add(s);
      }
    }
    await _setStops(snapped);
  }

  /// Un toque en el mapa: se mueve a la calle más cercana y se traza el camino desde el punto anterior.
  void _addAt(double lat, double lng) {
    _enqueue(() async {
      if (_stops.length >= _maxPoints) {
        if (mounted) showMessage(context, 'Máximo $_maxPoints puntos por ruta.', error: true);
        return;
      }
      final tapped = LatLng(lat, lng);
      setState(() => _pending = tapped);
      _draw();
      try {
        final snap = await _router.snap(tapped);
        if (snap.distanceM > _maxSnapMeters) {
          if (mounted) showMessage(context, 'No hay calles cerca de ese punto. Toca más cerca de una calle.', error: true);
          return;
        }
        var leg = const <LatLng>[];
        if (_stops.isNotEmpty) {
          final prev = _ll(_stops.last);
          if (RoadRouter.meters(prev, snap.point) < 5) {
            if (mounted) showMessage(context, 'Ese punto ya está marcado.', error: true);
            return;
          }
          leg = await _router.leg(prev, snap.point);
        }
        if (!mounted) return;
        setState(() {
          _stops = [..._stops, RouteStop(lat: snap.point.latitude, lng: snap.point.longitude)];
          if (leg.isNotEmpty) _legs = [..._legs, leg];
        });
      } on RoadRouterException catch (e) {
        if (mounted) showMessage(context, e.message, error: true);
      } catch (_) {
        if (mounted) showMessage(context, 'No pudimos ajustar el punto a la calle. Intenta de nuevo.', error: true);
      } finally {
        if (mounted) setState(() => _pending = null);
        await _draw();
      }
    });
  }

  Future<void> _myPosition({required bool addPoint}) async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) showMessage(context, 'Activa el permiso de ubicación para usar tu posición.', error: true);
        return;
      }
      setState(() => _located = true);
      final pos = await Geolocator.getCurrentPosition();
      await _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), 17));
      if (addPoint) _addAt(pos.latitude, pos.longitude); // también se ajusta a la calle
    } catch (_) {
      if (mounted) showMessage(context, 'No pudimos obtener tu ubicación.', error: true);
    }
  }

  /// Si el mapa no termina de cargar su estilo, se vuelve a crear solo en vez de quedarse cargando; tras 3 intentos se
  /// ofrece "Reintentar".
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

  void _retryMap() {
    setState(() {
      _failed = false;
      _attempt++;
      _map = null;
      _styleLoaded = false;
    });
    _armWatchdog();
  }

  Future<void> _pickKind() async {
    final chosen = await pickMapKind(context, _kind);
    if (chosen == null || chosen == _kind || !mounted) return;
    // El mapa se vuelve a crear con la vista nueva (cambiarle el estilo en caliente a veces no cambiaba la vista).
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

  Future<void> _toggle3d() async {
    setState(() => _is3d = !_is3d);
    await _map?.animateCamera(CameraUpdate.tiltTo(_tilt));
  }

  Future<void> _fitRoute() async {
    final b = _bounds;
    if (b == null) return;
    await _map?.animateCamera(CameraUpdate.newLatLngBounds(b, left: 48, top: 120, right: 48, bottom: 48));
    await _map?.moveCamera(CameraUpdate.tiltTo(_tilt));
  }

  // ───────────────────────────── puntos ─────────────────────────────

  Future<void> _rename(int i) async {
    if (i >= _stops.length) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(icon: i == 0 ? AppIcons.locate : AppIcons.mapPin, title: _label(i), initial: _stops[i].name),
    );
    if (name == null || !mounted || i >= _stops.length) return;
    setState(() => _stops = [for (var k = 0; k < _stops.length; k++) k == i ? _stops[k].named(name) : _stops[k]]);
  }

  void _remove(int i) => _enqueue(() async {
        if (i >= _stops.length) return;
        await _setStops([..._stops]..removeAt(i));
      });

  Future<void> _clear() async {
    if (_stops.isEmpty) return;
    final ok = await confirm(context, title: '¿Borrar todos los puntos?', message: 'Tendrás que marcar la ruta otra vez.', confirmLabel: 'Borrar', danger: true);
    if (ok) _enqueue(() => _setStops(const []));
  }

  Future<void> _delete() async {
    final r = widget.route!;
    final ok = await confirm(
      context,
      title: '¿Eliminar "${r.name}"?',
      message: 'Desaparece del mapa. Las unidades que la usan conservan su nombre de ruta.',
      confirmLabel: 'Eliminar',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(ownerRepositoryProvider).deleteRoute(r.dbId!);
      ref.invalidate(ownerRoutesProvider);
      ref.invalidate(unitsProvider);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return showMessage(context, 'Ponle un nombre a la ruta.', error: true);
    if (_working > 0) return showMessage(context, 'Espera un momento, estamos ajustando los puntos a la calle.', error: true);
    if (_stops.length < 2) return showMessage(context, 'Marca al menos el inicio y el fin tocando el mapa.', error: true);
    setState(() => _busy = true);
    try {
      final repo = ref.read(ownerRepositoryProvider);
      // Además de los puntos se manda el camino por calle (simplificado) para que los pasajeros lo vean igual.
      final path = [for (final p in RoadRouter.compact(_line)) [double.parse(p.latitude.toStringAsFixed(6)), double.parse(p.longitude.toStringAsFixed(6))]];
      final saved = _editing
          ? await repo.updateRoute(widget.route!.dbId!, name: name, stops: _stops, routePath: path)
          : await repo.createRoute(name: name, stops: _stops, routePath: path);
      ref.invalidate(ownerRoutesProvider);
      ref.invalidate(unitsProvider);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───────────────────────────── interfaz ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final hint = _stops.isEmpty
        ? 'Toca el mapa para marcar el INICIO. El punto se pega solo a la calle más cercana.'
        : _stops.length == 1
            ? 'Ahora toca más adelante: la ruta seguirá las calles. El último punto será el FIN.'
            : 'Sigue tocando para agregar paradas. El último punto es el FIN.';

    return Scaffold(
      backgroundColor: p.background,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent),
        child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: p.field),
                if (_mapOn && !_failed)
                  MapLibreMap(
                    key: ValueKey('${_kind.name}-$_attempt'),
                    styleString: _kind.style,
                    minMaxZoomPreference: const MinMaxZoomPreference(0, 22), // se puede alejar hasta ver el planeta entero
                    initialCameraPosition: _keepCam ?? CameraPosition(
                      target: _bounds == null ? (_stops.isEmpty ? _mexico : _ll(_stops.first)) : LatLng((_bounds!.southwest.latitude + _bounds!.northeast.latitude) / 2, (_bounds!.southwest.longitude + _bounds!.northeast.longitude) / 2),
                      zoom: _stops.isEmpty ? 4.5 : 12,
                      tilt: _stops.isEmpty ? 0 : _tilt,
                    ),
                    onMapCreated: (c) {
                      _map = c;
                      if (!_styleLoaded) _armWatchdog();
                    },
                    onStyleLoadedCallback: _onStyleLoaded,
                    onMapClick: (_, ll) => _addAt(ll.latitude, ll.longitude),
                    compassEnabled: false,
                    myLocationEnabled: _located,
                    gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
                  ),
                if (_failed)
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('No pudimos cargar el mapa.', style: Theme.of(context).textTheme.bodyMedium),
                        TextButton(onPressed: _retryMap, child: const Text('Reintentar')),
                      ],
                    ),
                  ),
                // Cabecera igual a la del mapa del pasajero: botones sin fondo sobre un degradado suave.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [p.background.withOpacity(.95), p.background.withOpacity(0)]),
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
                              child: TextField(
                                controller: _name,
                                maxLength: 40,
                                textCapitalization: TextCapitalization.sentences,
                                style: text.titleMedium?.copyWith(color: AppColors.ink),
                                decoration: InputDecoration(
                                  counterText: '',
                                  hintText: 'Nombre de la ruta (Ruta 52)',
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide(color: p.border)),
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide(color: p.border)),
                                ),
                              ),
                            ),
                            if (_editing)
                              IconButton(
                                onPressed: _busy ? null : _delete,
                                tooltip: 'Eliminar ruta',
                                style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: AppColors.ink, fixedSize: const Size.square(48)),
                                icon: const Icon(AppIcons.trash, size: 22),
                              ),
                            // Esquina superior derecha: girador negro mientras carga el mapa o se ajustan los puntos a la calle.
                            SizedBox(width: 52, child: (!_mapOn || !_ready || _working > 0) ? const Center(child: MapLoader()) : null),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Controles laterales: los mismos del mapa del pasajero (más "marcar donde estoy").
                Positioned(
                  right: 10,
                  top: top + 64 + 12,
                  bottom: 12,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        MapButton(icon: Icons.layers_outlined, label: 'Vista del mapa', onTap: _pickKind),
                        const SizedBox(height: 8),
                        MapButton(label: _is3d ? 'Cambiar a 2D' : 'Cambiar a 3D', active: _is3d, onTap: _toggle3d, text: _is3d ? '3D' : '2D'),
                        const SizedBox(height: 8),
                        MapButton(icon: Icons.explore_outlined, label: 'Orientar al norte', onTap: () => _map?.animateCamera(CameraUpdate.bearingTo(0))),
                        const SizedBox(height: 8),
                        MapButton(icon: Icons.route_outlined, label: 'Centrar la ruta', onTap: _fitRoute),
                        const SizedBox(height: 8),
                        MapButton(icon: Icons.my_location, label: 'Mi ubicación', active: _located, onTap: () => _myPosition(addPoint: false)),
                        const SizedBox(height: 8),
                        MapButton(icon: Icons.add_location_alt_outlined, label: 'Marcar un punto donde estoy', onTap: () => _myPosition(addPoint: true)),
                        const SizedBox(height: 8),
                        MapButton(icon: Icons.add, label: 'Acercar', onTap: () => _map?.animateCamera(CameraUpdate.zoomIn())),
                        const SizedBox(height: 8),
                        MapButton(icon: Icons.remove, label: 'Alejar', onTap: () => _map?.animateCamera(CameraUpdate.zoomOut())),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Panel de abajo: instrucciones, lista de puntos y acciones.
          Material(
            color: p.background,
            elevation: 8,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(hint, style: text.bodyMedium?.copyWith(color: p.muted)),
                    if (_stops.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 150),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: _stops.length,
                          itemBuilder: (_, i) => _PointRow(
                            index: i,
                            total: _stops.length,
                            label: _label(i),
                            name: _stops[i].name,
                            onTap: () => _rename(i),
                            onLocate: () => _map?.animateCamera(CameraUpdate.newLatLng(_ll(_stops[i]))),
                            onDelete: () => _remove(i),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _MiniAction(icon: Icons.undo, label: 'Deshacer', onTap: _stops.isEmpty ? null : () => _remove(_stops.length - 1)),
                        const SizedBox(width: 8),
                        _MiniAction(icon: AppIcons.trash, label: 'Borrar todo', onTap: _stops.isEmpty ? null : _clear),
                        const SizedBox(width: 12),
                        Expanded(child: AppButton(label: _editing ? 'Guardar cambios' : 'Guardar ruta', icon: AppIcons.check, loading: _busy, onPressed: _save)),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: AppColors.ink.withOpacity(onTap == null ? .25 : 1),
          shape: const CircleBorder(),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 48, height: 48, child: Icon(icon, size: 22, color: Colors.white))),
        ),
      );
}

class _PointRow extends StatelessWidget {
  const _PointRow({required this.index, required this.total, required this.label, required this.name, required this.onTap, required this.onLocate, required this.onDelete});
  final int index;
  final int total;
  final String label;
  final String name;
  final VoidCallback onTap;
  final VoidCallback onLocate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final isEnd = index == total - 1 && total > 1;
    final special = index == 0 || isEnd;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Dimens.rMd),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isEnd ? AppColors.rose : (special ? AppColors.ink : Colors.white),
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.ink, width: 2),
              ),
              child: Text(
                index == 0 ? 'I' : (isEnd ? 'F' : '$index'),
                style: text.labelMedium?.copyWith(color: special ? Colors.white : AppColors.ink, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: label, style: text.titleSmall),
                  TextSpan(text: name.isEmpty ? '  · toca para ponerle nombre' : '  · $name', style: text.bodyMedium?.copyWith(color: p.muted)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(onPressed: onLocate, tooltip: 'Ver en el mapa', visualDensity: VisualDensity.compact, icon: const Icon(AppIcons.mapPin, size: 20)),
            IconButton(onPressed: onDelete, tooltip: 'Quitar punto', visualDensity: VisualDensity.compact, icon: const Icon(AppIcons.close, size: 20)),
          ],
        ),
      ),
    );
  }
}

/// Diálogo para ponerle nombre a un punto. El controlador vive dentro del propio diálogo y se libera cuando este
/// ya desapareció del todo (liberarlo justo al cerrar, mientras el diálogo aún se anima, causaba el error).
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.icon, required this.title, required this.initial});
  final IconData icon;
  final String title;
  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
        icon: widget.icon,
        title: widget.title,
        message: 'Nombre del lugar (opcional), por ejemplo "Mercado" o "Parque Central".',
        child: TextField(
          controller: _c,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Nombre de la parada'),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
        actions: [AppButton(label: 'Guardar', onPressed: () => Navigator.pop(context, _c.text.trim()))],
      );
}
