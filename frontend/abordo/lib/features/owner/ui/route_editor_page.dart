import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/route_map.dart' show MapKind, MapLoader;
import '../state/owner_providers.dart';

/// Pantalla donde el dueño traza su ruta tocando el mapa: el **primer punto es el inicio**, el **último el fin**
/// y los de en medio son las **paradas**. Devuelve la [RouteInfo] guardada (o null si se cierra sin guardar).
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
  static const _color = '#E63946';

  late final _name = TextEditingController(text: widget.route?.name);
  late List<RouteStop> _stops = List.of(widget.route?.stops ?? const []);

  MapLibreMapController? _map;
  MapKind _kind = MapKind.light;
  bool _styleLoaded = false;
  bool _mapOn = false; // el mapa nativo se crea al terminar la transición de entrada
  bool _ready = false;
  bool _busy = false;
  bool _located = false;
  int _gen = 0;
  Animation<double>? _anim;

  bool get _editing => widget.route != null;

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

  String _label(int i) => i == 0 ? 'Inicio' : (i == _stops.length - 1 ? 'Fin' : 'Parada $i');

  // ───────────────────────────── mapa ─────────────────────────────

  Future<void> _draw() async {
    final c = _map;
    if (c == null || !_styleLoaded) return;
    final gen = ++_gen;
    await c.clearLines();
    await c.clearCircles();
    if (gen != _gen || !mounted) return;
    if (_stops.length >= 2) {
      final line = _stops.map(_ll).toList();
      await c.addLine(LineOptions(geometry: line, lineColor: '#231F20', lineWidth: 9, lineJoin: 'round'));
      await c.addLine(LineOptions(geometry: line, lineColor: _color, lineWidth: 5, lineJoin: 'round'));
    }
    for (var i = 0; i < _stops.length; i++) {
      if (gen != _gen || !mounted) return;
      final isStart = i == 0;
      final isEnd = i == _stops.length - 1 && _stops.length > 1;
      await c.addCircle(CircleOptions(
        geometry: _ll(_stops[i]),
        circleRadius: isStart || isEnd ? 11 : 7,
        circleColor: isEnd ? _color : '#FFFFFF',
        circleStrokeColor: '#231F20',
        circleStrokeWidth: isStart || isEnd ? 4 : 3,
      ));
    }
  }

  Future<void> _onStyleLoaded() async {
    _styleLoaded = true;
    await _draw();
    if (!mounted || _ready) return;
    setState(() => _ready = true);
    final b = _bounds;
    if (b != null) {
      await _map?.moveCamera(CameraUpdate.newLatLngBounds(b, left: 48, top: 120, right: 48, bottom: 48));
    } else {
      // Sin puntos todavía: se abre donde está la persona (sin pedir permiso; si no hay posición, vista de México).
      try {
        final pos = await Geolocator.getLastKnownPosition();
        if (pos != null) await _map?.moveCamera(CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), 14));
      } catch (_) {}
    }
  }

  void _set(List<RouteStop> next) {
    setState(() => _stops = next);
    _draw();
  }

  void _addAt(double lat, double lng) {
    if (_stops.length >= _maxPoints) {
      showMessage(context, 'Máximo $_maxPoints puntos por ruta.', error: true);
      return;
    }
    _set([..._stops, RouteStop(lat: lat, lng: lng)]);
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
      if (addPoint) _addAt(pos.latitude, pos.longitude);
    } catch (_) {
      if (mounted) showMessage(context, 'No pudimos obtener tu ubicación.', error: true);
    }
  }

  Future<void> _toggleKind() async {
    setState(() => _kind = _kind == MapKind.light ? MapKind.satellite : MapKind.light);
  }

  // ───────────────────────────── puntos ─────────────────────────────

  Future<void> _rename(int i) async {
    final c = TextEditingController(text: _stops[i].name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        icon: i == 0 ? AppIcons.locate : AppIcons.mapPin,
        title: _label(i),
        message: 'Nombre del lugar (opcional), por ejemplo "Mercado" o "Parque Central".',
        child: TextField(controller: c, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Nombre de la parada')),
        actions: [AppButton(label: 'Guardar', onPressed: () => Navigator.pop(ctx, c.text.trim()))],
      ),
    );
    c.dispose();
    if (name == null || !mounted) return;
    setState(() => _stops = [for (var k = 0; k < _stops.length; k++) k == i ? _stops[k].named(name) : _stops[k]]);
  }

  void _remove(int i) => _set([..._stops]..removeAt(i));

  Future<void> _clear() async {
    if (_stops.isEmpty) return;
    final ok = await confirm(context, title: '¿Borrar todos los puntos?', message: 'Tendrás que marcar la ruta otra vez.', confirmLabel: 'Borrar', danger: true);
    if (ok) _set([]);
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
    if (_stops.length < 2) return showMessage(context, 'Marca al menos el inicio y el fin tocando el mapa.', error: true);
    setState(() => _busy = true);
    try {
      final repo = ref.read(ownerRepositoryProvider);
      final saved = _editing ? await repo.updateRoute(widget.route!.dbId!, name: name, stops: _stops) : await repo.createRoute(name: name, stops: _stops);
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

    final hint = _stops.isEmpty
        ? 'Toca el mapa para marcar el INICIO de la ruta.'
        : _stops.length == 1
            ? 'Ahora toca el mapa para agregar paradas. El último punto será el FIN.'
            : 'Sigue tocando para agregar paradas. El último punto es el FIN.';

    return Scaffold(
      backgroundColor: p.background,
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: p.field),
                if (_mapOn)
                  MapLibreMap(
                    styleString: _kind.style,
                    initialCameraPosition: CameraPosition(
                      target: _bounds == null ? (_stops.isEmpty ? _mexico : _ll(_stops.first)) : LatLng((_bounds!.southwest.latitude + _bounds!.northeast.latitude) / 2, (_bounds!.southwest.longitude + _bounds!.northeast.longitude) / 2),
                      zoom: _stops.isEmpty ? 4.5 : 12,
                    ),
                    onMapCreated: (c) => _map = c,
                    onStyleLoadedCallback: _onStyleLoaded,
                    onMapClick: (_, ll) => _addAt(ll.latitude, ll.longitude),
                    compassEnabled: false,
                    myLocationEnabled: _located,
                    tiltGesturesEnabled: false,
                    gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
                  ),
                // Barra de arriba: regresar, nombre de la ruta y girador de carga.
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [p.background.withOpacity(.95), p.background.withOpacity(0)])),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(4, top + 6, 8, 14),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                            tooltip: 'Regresar',
                            style: IconButton.styleFrom(foregroundColor: AppColors.ink, fixedSize: const Size.square(48)),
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
                          const SizedBox(width: 8),
                          SizedBox(width: 36, child: (!_mapOn || !_ready) ? const MapLoader() : null),
                          if (_editing)
                            IconButton(
                              onPressed: _busy ? null : _delete,
                              tooltip: 'Eliminar ruta',
                              style: IconButton.styleFrom(foregroundColor: AppColors.ink),
                              icon: const Icon(AppIcons.trash, size: 22),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Botones laterales del mapa.
                Positioned(
                  right: 10,
                  bottom: 12,
                  child: Column(
                    children: [
                      _RoundButton(icon: Icons.layers_outlined, label: _kind == MapKind.light ? 'Ver satélite' : 'Ver mapa claro', onTap: _toggleKind),
                      const SizedBox(height: 8),
                      _RoundButton(icon: Icons.my_location, label: 'Mi ubicación', active: _located, onTap: () => _myPosition(addPoint: false)),
                      const SizedBox(height: 8),
                      _RoundButton(icon: Icons.add_location_alt_outlined, label: 'Marcar un punto donde estoy', onTap: () => _myPosition(addPoint: true)),
                      const SizedBox(height: 8),
                      _RoundButton(icon: Icons.add, label: 'Acercar', onTap: () => _map?.animateCamera(CameraUpdate.zoomIn())),
                      const SizedBox(height: 8),
                      _RoundButton(icon: Icons.remove, label: 'Alejar', onTap: () => _map?.animateCamera(CameraUpdate.zoomOut())),
                    ],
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
                        _MiniAction(icon: Icons.undo, label: 'Deshacer', onTap: _stops.isEmpty ? null : () => _set([..._stops]..removeLast())),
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
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.active = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: AppColors.ink,
          shape: CircleBorder(side: active ? const BorderSide(color: Colors.white, width: 2) : BorderSide.none),
          child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 22, color: Colors.white))),
        ),
      );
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
                color: isEnd ? const Color(0xFFE63946) : (special ? AppColors.ink : Colors.white),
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
