import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/widgets/pulse_dot.dart';
import '../../../core/widgets/route_map.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'live_board.dart';
import 'owner_widgets.dart';

/// Dónde va ahora mismo un chofer (o una unidad), con la misma pantalla de "Ver rutas": el mapa ocupa toda la
/// pantalla, con un degradado arriba para el regreso y el título, los botones del mapa a un lado y, abajo, una ficha
/// con quién maneja, cuánto lleva cobrado y cómo viene la señal. La cámara sigue al bus; si lo mueves con el dedo se
/// suelta (con el botón del bus lo vuelves a seguir) y el zoom se puede cambiar libremente.
///
/// Se abre con [UnitLocationPage.route]. Usa el mismo sondeo en vivo del panel (`liveProvider`).
class UnitLocationPage extends ConsumerStatefulWidget {
  const UnitLocationPage({super.key, required OwnerUnit this.unit}) : driver = null;

  /// Desde la lista de choferes: se busca la unidad en la que está en turno.
  const UnitLocationPage.driver({super.key, required DriverItem this.driver}) : unit = null;

  final OwnerUnit? unit;
  final DriverItem? driver;

  /// Ruta para abrirla: entra con un desvanecido corto, igual que el mapa de rutas (el mapa nativo y la pantalla
  /// anterior no se deslizan encimados).
  static Route<void> route({OwnerUnit? unit, DriverItem? driver}) {
    assert((unit == null) != (driver == null), 'Da una unidad o un chofer');
    return PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 200),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, __, ___) => unit != null ? UnitLocationPage(unit: unit) : UnitLocationPage.driver(driver: driver!),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
    );
  }

  @override
  ConsumerState<UnitLocationPage> createState() => _UnitLocationPageState();
}

class _UnitLocationPageState extends ConsumerState<UnitLocationPage> {
  Timer? _tick;

  /// La cámara sigue al bus solo cuando el mapa ya cargó (así el acercamiento inicial se ve bien).
  bool _follow = false;
  bool _mapReady = false;

  /// El mapa nativo se crea cuando la pantalla ya terminó de entrar (crearlo a media transición es lo más caro).
  bool _mapOn = false;
  Animation<double>? _anim;

  @override
  void initState() {
    super.initState();
    // Refresca los "hace X min" aunque no llegue una posición nueva.
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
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

  void _onAnim(AnimationStatus st) {
    if (st != AnimationStatus.completed) return;
    _anim?.removeStatusListener(_onAnim);
    if (mounted) setState(() => _mapOn = true);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _anim?.removeStatusListener(_onAnim);
    super.dispose();
  }

  String _blockedMessage(AsyncValue<LiveBoard> board, LiveShift? shift) {
    final unit = widget.unit;
    final driver = widget.driver;
    if (board.valueOrNull == null) return 'No pudimos consultar la ubicación. Revisa tu conexión e intenta de nuevo.';
    if (shift == null) {
      return unit != null
          ? (unit.active
              ? '${unit.label} no está en servicio ahora. Cuando un chofer inicie su turno en ella, aquí verás dónde va.'
              : '${unit.label} está apagada. Enciéndela desde Editar para que un chofer pueda usarla.')
          : '${driver!.name} no está en turno ahora. Cuando inicie su turno, aquí verás dónde va.';
    }
    return '${shift.driverName} ya inició su turno en ${shift.unitLabel}, pero su teléfono todavía no manda la ubicación. Pídele que active el GPS y abra la app.';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final unit = widget.unit;
    final driver = widget.driver;

    final board = ref.watch(liveProvider);
    final shift = unit != null ? board.valueOrNull?.byUnit(unit.id) : board.valueOrNull?.byDriver(driver!.id);
    final routes = ref.watch(ownerRoutesProvider).valueOrNull ?? const <RouteInfo>[];
    final bus = shift?.bus;

    final loading = board.valueOrNull == null && !board.hasError;
    final blocked = !loading && bus == null;
    final title = shift?.unitLabel ?? unit?.label ?? driver!.name;
    final showMap = !blocked && !loading && shift != null && bus != null;

    return Scaffold(
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // El mapa ocupa toda la pantalla, hasta los bordes.
            if (!showMap || !_mapOn)
              ColoredBox(color: p.field)
            else
              LayoutBuilder(
                builder: (context, c) => RouteMap(
                  routes: routes,
                  selectedId: shift!.routeId?.toString(),
                  height: c.maxHeight,
                  controlsTop: media.padding.top + 64 + 12,
                  controlsBottom: media.padding.bottom + 150 + 10, // deja sitio a la ficha de abajo
                  showLoader: false, // el girador va en la cabecera, encima del degradado
                  buses: [bus!],
                  followBusId: _follow ? bus!.id : null,
                  onReady: () {
                    if (mounted) setState(() {
                      _mapReady = true;
                      _follow = true;
                    });
                  },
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
                      child: MessageView(
                        icon: board.valueOrNull == null ? AppIcons.warning : AppIcons.mapPin,
                        message: _blockedMessage(board, shift),
                        actionLabel: board.valueOrNull == null ? 'Reintentar' : null,
                        onAction: board.valueOrNull == null ? () => ref.invalidate(liveProvider) : null,
                      ),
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
                            child: Text(title, textAlign: TextAlign.center, style: text.titleLarge?.copyWith(color: AppColors.ink), overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        // Esquina superior derecha: girador negro mientras carga el mapa o la ubicación.
                        SizedBox(width: 52, child: (loading || (showMap && (!_mapOn || !_mapReady))) ? const Center(child: MapLoader()) : null),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (showMap)
              // Pegada al borde de abajo, de lado a lado, sin márgenes ni esquinas redondeadas.
              Positioned(left: 0, right: 0, bottom: 0, child: _DriverCard(shift: shift!)),
          ],
        ),
      ),
    );
  }
}

/// Ficha de abajo (como la de la ruta elegida en "Ver rutas"): quién maneja, en qué unidad, lo cobrado y cómo viene.
class _DriverCard extends StatelessWidget {
  const _DriverCard({required this.shift});
  final LiveShift shift;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final s = shift;
    final bus = s.bus!;
    final updated = bus.updatedAt;
    final kmh = bus.speed == null ? null : (bus.speed! * 3.6).round();
    final detail = [
      if (kmh != null) (kmh < 2 ? 'Detenido' : '$kmh km/h'),
      if (updated != null) 'Actualizado ${liveAgo(updated).toLowerCase()}',
    ].join(' · ');
    final passengers = '${s.count} ${s.count == 1 ? 'pasajero' : 'pasajeros'}';
    final problem = s.offRoute || s.noSignal;
    final status = s.offRoute ? 'Fuera de ruta' : (s.noSignal ? 'Sin señal de GPS' : 'En ruta');

    return Semantics(
      container: true,
      liveRegion: true,
      label: '${s.driverName} va en ${s.unitLabel}, ${s.route}. ${s.offRoute ? 'Se salió de su ruta. ' : (s.noSignal ? 'Sin señal de GPS. ' : '')}'
          'Lleva ${Money.spoken(s.amountCents)}, $passengers.${detail.isEmpty ? '' : ' $detail.'}',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 14 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: p.background, border: Border(top: BorderSide(color: p.border))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                InitialsAvatar(name: s.driverName, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.driverName, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Row(
                        children: [
                          Icon(AppIcons.bus, size: 14, color: p.muted),
                          const SizedBox(width: 5),
                          Expanded(child: Text('${s.unitLabel} · ${s.route}', style: text.bodySmall?.copyWith(color: p.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(Money.format(s.amountCents), style: tabular(text.titleLarge)),
                    Text(passengers, style: text.labelSmall?.copyWith(color: p.muted)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: s.offRoute ? p.dangerSoft : (s.noSignal ? p.field : p.accentSoft),
                borderRadius: BorderRadius.circular(Dimens.rMd),
              ),
              child: Row(
                children: [
                  if (problem) Icon(AppIcons.warning, size: 18, color: s.offRoute ? p.danger : p.muted) else PulseDot(size: 7, color: p.accent),
                  SizedBox(width: problem ? 8 : 4),
                  Expanded(
                    child: Text(
                      detail.isEmpty ? status : '$status · $detail',
                      style: text.labelLarge?.copyWith(color: s.offRoute ? p.danger : null),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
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
