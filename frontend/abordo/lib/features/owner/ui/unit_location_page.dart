import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/pulse_dot.dart';
import '../../../core/widgets/route_map.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'live_board.dart';
import 'owner_widgets.dart';

/// Dónde va ahora mismo UNA unidad (con su chofer): el bus en 3D sobre el mapa, con la cámara siguiéndolo,
/// y debajo quién la maneja, cuánto lleva cobrado y cómo viene la señal.
///
/// Usa el mismo sondeo en vivo del panel (`liveProvider`, cada pocos segundos): no pide nada nuevo al servidor.
class UnitLocationPage extends ConsumerStatefulWidget {
  const UnitLocationPage({super.key, required this.unit});
  final OwnerUnit unit;

  @override
  ConsumerState<UnitLocationPage> createState() => _UnitLocationPageState();
}

class _UnitLocationPageState extends ConsumerState<UnitLocationPage> {
  Timer? _tick;

  /// La cámara sigue al bus solo cuando el mapa ya cargó (así el acercamiento inicial se ve bien).
  bool _follow = false;

  @override
  void initState() {
    super.initState();
    // Refresca los "hace X min" aunque no llegue una posición nueva.
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final board = ref.watch(liveProvider);
    final shift = board.valueOrNull?.byUnit(unit.id);
    final routes = ref.watch(ownerRoutesProvider).valueOrNull ?? const <RouteInfo>[];

    final Widget body;
    if (board.valueOrNull == null) {
      body = board.hasError
          ? MessageView(
              icon: AppIcons.warning,
              message: 'No pudimos consultar la ubicación. Revisa tu conexión e intenta de nuevo.',
              onAction: () => ref.invalidate(liveProvider),
            )
          : const LoadingView(message: 'Buscando la unidad…');
    } else if (shift == null) {
      body = MessageView(
        icon: AppIcons.mapPin,
        message: unit.active
            ? '${unit.label} no está en servicio ahora. Cuando un chofer inicie su turno en ella, aquí verás dónde va.'
            : '${unit.label} está apagada. Enciéndela desde Editar para que un chofer pueda usarla.',
      );
    } else if (!shift.hasGps) {
      body = MessageView(
        icon: AppIcons.mapPin,
        message: '${shift.driverName} ya inició su turno en ${unit.label}, pero su teléfono todavía no manda la ubicación. Pídele que active el GPS y abra la app.',
      );
    } else {
      final bus = shift.bus!;
      final p = context.palette;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Dimens.rXl),
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border.all(color: p.border), borderRadius: BorderRadius.circular(Dimens.rXl)),
                child: LayoutBuilder(
                  builder: (context, c) => RouteMap(
                    routes: routes,
                    selectedId: shift.routeId?.toString(),
                    buses: [bus],
                    followBusId: _follow ? bus.id : null,
                    height: c.maxHeight,
                    showLoader: false,
                    caption: 'Siguiendo ${unit.label}',
                    onReady: () {
                      if (mounted) setState(() => _follow = true);
                    },
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _StatusCard(shift: shift),
        ],
      );
    }

    return PageScaffold(title: unit.label, scroll: false, child: body);
  }
}

/// Quién la maneja, cuánto lleva y cómo viene: en ruta, fuera de ruta o sin señal.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.shift});
  final LiveShift shift;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final muted = p.muted;
    final s = shift;
    final bus = s.bus!;
    final updated = bus.updatedAt;
    final kmh = bus.speed == null ? null : (bus.speed! * 3.6).round();
    final detail = [
      if (updated != null) 'Actualizado ${liveAgo(updated).toLowerCase()}',
      if (kmh != null) (kmh < 2 ? 'Detenido' : '$kmh km/h'),
    ].join(' · ');
    final passengers = '${s.count} ${s.count == 1 ? 'pasajero' : 'pasajeros'}';

    return Semantics(
      container: true,
      liveRegion: true,
      label: '${s.driverName} va en ${s.unitLabel}, ${s.route}. ${s.offRoute ? 'Se salió de su ruta. ' : (s.noSignal ? 'Sin señal de GPS. ' : '')}'
          'Lleva ${Money.spoken(s.amountCents)}, $passengers.${detail.isEmpty ? '' : ' $detail.'}',
      excludeSemantics: true,
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                InitialsAvatar(name: s.driverName, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.driverName, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Row(
                        children: [
                          Icon(AppIcons.bus, size: 14, color: muted),
                          const SizedBox(width: 5),
                          Expanded(child: Text('${s.unitLabel} · ${s.route}', style: text.bodySmall?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                      Text('Lleva ${Money.format(s.amountCents)} · $passengers', style: text.bodySmall?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (s.offRoute)
              _Notice(icon: AppIcons.warning, text: 'Se salió de su ruta.', background: p.dangerSoft, color: p.danger)
            else if (s.noSignal)
              _Notice(icon: AppIcons.warning, text: 'Sin señal de GPS desde hace un rato. Lo que ves es su última ubicación.', background: p.field, color: muted)
            else
              Row(
                children: [
                  PulseDot(size: 6, color: context.inkColor),
                  const SizedBox(width: 8),
                  Expanded(child: Text(detail.isEmpty ? 'En ruta' : 'En ruta · $detail', style: text.labelLarge)),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, required this.background, required this.color});
  final IconData icon;
  final String text;
  final Color background;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(Dimens.rMd)),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color))),
        ],
      ),
    );
  }
}
