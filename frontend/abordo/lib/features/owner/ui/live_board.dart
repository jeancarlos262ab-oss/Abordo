import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/pulse_dot.dart';
import '../../../core/widgets/route_map.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'owner_widgets.dart';

/// "Hace 3 min", "Hace 2 h". Menos de un minuto: "Ahora".
String liveAgo(String isoUtc) {
  final m = DateTime.now().toUtc().difference(DateTime.parse(isoUtc).toUtc()).inMinutes;
  if (m < 1) return 'Ahora';
  if (m < 60) return 'Hace $m min';
  return 'Hace ${m ~/ 60} h';
}

/// "45 min", "2 h 10 min".
String liveSince(String isoUtc) {
  final m = DateTime.now().toUtc().difference(DateTime.parse(isoUtc).toUtc()).inMinutes;
  final mins = m < 0 ? 0 : m;
  if (mins < 60) return '$mins min';
  final r = mins % 60;
  return r == 0 ? '${mins ~/ 60} h' : '${mins ~/ 60} h $r min';
}

/// Etiqueta corta para chips: "En ruta · Juan" (o "Fuera de ruta · Juan") y "Libre".
String liveTagForUnit(LiveShift? s) {
  if (s == null) return 'Libre';
  final who = s.driverName.split(' ').first;
  return s.offRoute ? 'Fuera de ruta · $who' : 'En ruta · $who';
}

/// Choferes que ya están manejando y cobrando, con lo que llevan en su turno y un mapa con su bus en 3D.
/// Se actualiza solo (cada pocos segundos); el bus se desliza suave y gira en las curvas. Al tocar a un chofer
/// la cámara lo sigue (y gira con él); si se sale de su ruta, aparece un aviso.
class LiveSection extends ConsumerStatefulWidget {
  const LiveSection({super.key});

  @override
  ConsumerState<LiveSection> createState() => _LiveSectionState();
}

class _LiveSectionState extends ConsumerState<LiveSection> {
  Timer? _tick;

  /// Unidad cuyo bus sigue la cámara (null = vista general).
  String? _followId;

  @override
  void initState() {
    super.initState();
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
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final board = ref.watch(liveProvider).valueOrNull;
    if (board == null) return const SizedBox.shrink(); // primera carga o sin señal: no estorba al resto del panel

    final n = board.shifts.length;
    final buses = board.buses;
    final routes = ref.watch(ownerRoutesProvider).valueOrNull ?? const <RouteInfo>[];
    final followed = _followId == null ? null : board.byUnit(int.parse(_followId!));
    // Si el bus seguido terminó su turno, se suelta solo.
    final followId = followed?.bus == null ? null : _followId;
    final off = board.shifts.where((s) => s.offRoute).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          'En vivo',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (n > 0) PulseDot(size: 6, color: context.inkColor),
              const SizedBox(width: 2),
              Text(
                n == 0 ? 'Nadie en turno' : (n == 1 ? '1 en ruta' : '$n en ruta'),
                style: text.labelMedium?.copyWith(color: muted),
              ),
            ],
          ),
        ),
        for (final s in off)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _OffRouteBanner(shift: s, onTap: () => setState(() => _followId = '${s.unitId}')),
          ),
        if (buses.isNotEmpty) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(Dimens.rXl),
            child: DecoratedBox(
              decoration: BoxDecoration(border: Border.all(color: context.palette.border), borderRadius: BorderRadius.circular(Dimens.rXl)),
              child: RouteMap(
                routes: routes,
                selectedId: followed?.routeId?.toString(),
                buses: buses,
                followBusId: followId,
                height: 320,
                showLoader: false,
                caption: followed == null ? 'Toca un chofer para seguirlo' : 'Siguiendo ${followed.unitLabel}',
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (n == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              'Cuando un chofer inicie su turno aparecerá aquí, con lo que va cobrando.',
              style: text.bodyMedium?.copyWith(color: muted),
            ),
          )
        else
          for (var i = 0; i < n; i++) ...[
            if (i > 0) const OwnerDivider(),
            _LiveRow(
              shift: board.shifts[i],
              following: followId == '${board.shifts[i].unitId}',
              onTap: board.shifts[i].hasGps
                  ? () => setState(() => _followId = followId == '${board.shifts[i].unitId}' ? null : '${board.shifts[i].unitId}')
                  : null,
            ),
          ],
      ],
    );
  }
}

class _OffRouteBanner extends StatelessWidget {
  const _OffRouteBanner({required this.shift, required this.onTap});
  final LiveShift shift;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      liveRegion: true,
      label: '${shift.unitLabel}, de ${shift.driverName}, se salió de su ruta. Toca para seguirla en el mapa.',
      excludeSemantics: true,
      child: Material(
        color: p.dangerSoft,
        borderRadius: BorderRadius.circular(Dimens.rMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(Dimens.rMd),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Icon(AppIcons.warning, size: 22, color: p.danger),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${shift.unitLabel} (${shift.driverName.split(' ').first}) se salió de su ruta.',
                    style: text.labelLarge?.copyWith(color: p.danger),
                  ),
                ),
                Text('Seguir', style: text.labelLarge?.copyWith(color: p.danger)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveRow extends StatelessWidget {
  const _LiveRow({required this.shift, required this.following, this.onTap});
  final LiveShift shift;
  final bool following;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final muted = p.muted;
    final s = shift;
    final last = s.lastPaidAt;
    final detail = last == null ? 'Sin cobros todavía' : '${s.count} ${s.count == 1 ? 'pasajero' : 'pasajeros'} · último ${liveAgo(last).toLowerCase()}';
    final gps = !s.hasGps ? 'Sin GPS todavía' : (s.noSignal ? 'Sin señal de GPS' : (s.offRoute ? 'Fuera de ruta' : null));
    final gpsColor = s.offRoute ? p.danger : muted;
    return Semantics(
      container: true,
      button: onTap != null,
      selected: following,
      label: '${s.driverName} va en ${s.unitLabel}, ${s.route}. Lleva ${Money.spoken(s.amountCents)}, $detail. En turno desde las ${AppDates.time(s.startedAt)}.${gps == null ? '' : ' $gps.'}${onTap != null ? ' Toca para seguirlo en el mapa.' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Dimens.rMd),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  InitialsAvatar(name: s.driverName, size: 48),
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: s.offRoute ? p.danger : AppColors.success,
                        shape: BoxShape.circle,
                        border: Border.all(color: p.background, width: 2),
                      ),
                    ),
                  ),
                ],
              ),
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
                    Text('$detail · en turno ${liveSince(s.startedAt)}', style: text.bodySmall?.copyWith(color: muted), maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (gps != null) Text(gps, style: text.labelMedium?.copyWith(color: gpsColor)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Money.format(s.amountCents), style: tabular(text.titleLarge)),
                  if (onTap != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(following ? Icons.gps_fixed : Icons.gps_not_fixed, size: 18, color: following ? context.inkColor : muted),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
