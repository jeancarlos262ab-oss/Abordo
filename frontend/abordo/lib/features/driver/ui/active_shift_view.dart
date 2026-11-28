import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/bus_image.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/pulse_dot.dart';
import '../../../core/widgets/stat_tile.dart';
import '../domain/driver_models.dart';
import '../state/driver_providers.dart';
import '../../../core/theme/app_icons.dart';

/// Turno en marcha: último cobro, aviso de voz y lista de cobros recientes.
/// Mantiene la pantalla encendida para que el aviso nunca se pierda.
class ActiveShiftView extends ConsumerStatefulWidget {
  const ActiveShiftView({super.key, required this.shift});
  final ShiftState shift;

  @override
  ConsumerState<ActiveShiftView> createState() => _ActiveShiftViewState();
}

class _ActiveShiftViewState extends ConsumerState<ActiveShiftView> {
  bool _ending = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    // Refresca "hace X min" y el tiempo en turno.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> _end() async {
    final s = widget.shift;
    final ok = await confirm(
      context,
      title: '¿Terminar el turno?',
      message: 'Llevas ${Money.format(s.amountCents)} en ${s.count} ${s.count == 1 ? 'cobro' : 'cobros'}.',
      confirmLabel: 'Sí, terminar',
      danger: true,
      icon: AppIcons.stopCircle,
    );
    if (!ok || !mounted) return;
    setState(() => _ending = true);
    try {
      final summary = await ref.read(shiftProvider.notifier).end();
      if (mounted) await _showSummary(summary);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _ending = false);
    }
  }

  Future<void> _showSummary(ShiftState summary) => showDialog<void>(
        context: context,
        builder: (ctx) => AppDialog(
          icon: AppIcons.check,
          iconColor: Colors.white,
          iconBackground: AppColors.success,
          title: 'Turno terminado',
          message: 'Tu dueño ya ve este cuadre.',
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
            decoration: BoxDecoration(color: ctx.palette.field, borderRadius: BorderRadius.circular(Dimens.rMd)),
            child: Center(child: StatTile(label: 'Cobraste', value: Money.format(summary.amountCents), caption: '${summary.count} ${summary.count == 1 ? 'pasajero' : 'pasajeros'}')),
          ),
          actions: [AppButton(label: 'Listo', onPressed: () => Navigator.pop(ctx))],
        ),
      );

  static String _duration(String? startedIso) {
    if (startedIso == null) return '—';
    final d = DateTime.now().toUtc().difference(DateTime.parse(startedIso).toUtc());
    final m = d.inMinutes < 0 ? 0 : d.inMinutes;
    if (m < 60) return '$m min';
    final mm = m % 60;
    return mm == 0 ? '${m ~/ 60} h' : '${m ~/ 60} h $mm min';
  }

  static String _ago(String iso) {
    final m = DateTime.now().toUtc().difference(DateTime.parse(iso).toUtc()).inMinutes;
    if (m < 1) return 'Ahora';
    if (m < 60) return 'Hace $m min';
    return 'Hace ${m ~/ 60} h';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.shift;
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final voice = ref.watch(voiceEnabledProvider);
    final last = s.recent.isEmpty ? null : s.recent.first;
    final older = s.recent.skip(1).toList();
    final unit = s.unit!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Último cobro: lo primero y lo más grande.
        AppCard(
          radius: Dimens.rXl,
          color: last == null ? null : p.successSoft,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Column(
              key: ValueKey(last?.seq ?? 0),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const PulseDot(size: 10, color: AppColors.success),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        last == null ? 'ESCUCHANDO COBROS' : 'ÚLTIMO COBRO',
                        style: text.labelSmall?.copyWith(color: last == null ? p.muted : p.success),
                      ),
                    ),
                    if (last != null) Text(_ago(last.paidAt), style: text.labelMedium?.copyWith(color: p.muted)),
                  ],
                ),
                const SizedBox(height: 14),
                Semantics(
                  liveRegion: true,
                  child: last == null
                      ? Row(
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: p.field),
                              child: Icon(AppIcons.hourglass, size: 32, color: p.muted),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Esperando al primer pasajero…', style: text.titleLarge),
                                  const SizedBox(height: 2),
                                  Text('Cada cobro aparece aquí al instante.', style: text.bodyMedium?.copyWith(color: p.muted)),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Container(
                              width: 76,
                              height: 76,
                              decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.success),
                              child: const Icon(AppIcons.check, size: 40, color: Colors.white),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(Money.format(last.amountCents), style: tabular(text.displayLarge)),
                                  ),
                                  Text('Hoy a las ${AppDates.time(last.paidAt)}', style: text.bodyMedium?.copyWith(color: p.muted)),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        // Cifras del turno.
        Row(
          children: [
            Expanded(child: MiniStat(icon: AppIcons.groups, label: s.count == 1 ? 'Pasajero' : 'Pasajeros', value: '${s.count}')),
            const SizedBox(width: 12),
            Expanded(child: MiniStat(icon: AppIcons.timer, label: 'En turno', value: _duration(s.startedAt))),
          ],
        ),
        const SizedBox(height: 14),
        // Unidad del turno.
        AppCard(
          radius: Dimens.rXl,
          padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
          semanticLabel: 'Unidad ${unit.label}, ${unit.route}, pasaje ${Money.spoken(unit.fareCents)}.',
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TU UNIDAD', style: text.labelSmall?.copyWith(color: p.muted)),
                    const SizedBox(height: 2),
                    Text(unit.label, style: text.titleLarge, overflow: TextOverflow.ellipsis),
                    Text(unit.route, style: text.bodyMedium?.copyWith(color: p.muted), overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    Text('Pasaje ${Money.format(unit.fareCents)}', style: text.labelLarge),
                  ],
                ),
              ),
              const BusImage(width: 110),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Ubicación: es lo que permite que el dueño y los pasajeros vean la unidad en el mapa.
        _GpsCard(onRetry: () => ref.read(shiftProvider.notifier).startGps()),
        const SizedBox(height: 14),
        // Aviso de voz.
        AppCard(
          radius: Dimens.rXl,
          onTap: () => ref.read(voiceEnabledProvider.notifier).set(!voice),
          semanticLabel: 'Aviso de voz ${voice ? 'encendido' : 'apagado'}. Toca para cambiar.',
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              IconTile(icon: voice ? AppIcons.speakerOn : AppIcons.speakerOff, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Aviso de voz', style: text.titleMedium),
                    Text(voice ? 'Dice cada cobro en voz alta' : 'Apagado', style: text.bodySmall?.copyWith(color: p.muted)),
                  ],
                ),
              ),
              ExcludeSemantics(child: Switch(value: voice, onChanged: (v) => ref.read(voiceEnabledProvider.notifier).set(v))),
            ],
          ),
        ),
        if (older.isNotEmpty) ...[
          const SizedBox(height: 24),
          const SectionLabel('Cobros anteriores'),
          AppCard(
            radius: Dimens.rXl,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: Column(
              children: [
                for (var i = 0; i < older.length; i++) ...[
                  if (i > 0) Divider(color: p.border, height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: p.successSoft, shape: BoxShape.circle),
                          child: Icon(AppIcons.check, size: 22, color: p.success),
                        ),
                        const SizedBox(width: 14),
                        Expanded(child: Text(Money.format(older[i].amountCents), style: tabular(text.titleLarge))),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(AppDates.time(older[i].paidAt), style: text.labelLarge),
                            Text(_ago(older[i].paidAt), style: text.bodySmall?.copyWith(color: p.muted)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 28),
        AppButton(label: 'Terminar turno', icon: AppIcons.stopCircle, kind: ButtonKind.dangerSoft, loading: _ending, onPressed: _end),
      ],
    );
  }
}

/// Estado de la ubicación del chofer: todo bien (discreto) o qué hacer para activarla.
class _GpsCard extends ConsumerWidget {
  const _GpsCard({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(gpsStatusProvider);
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final ok = status == GpsStatus.ok || status == GpsStatus.starting || status == GpsStatus.off;
    if (ok) {
      return Row(
        children: [
          Icon(Icons.my_location, size: 16, color: p.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              status == GpsStatus.ok ? 'Tu ubicación se comparte: tu dueño y los pasajeros ven por dónde vas.' : 'Buscando tu ubicación…',
              style: text.bodySmall?.copyWith(color: p.muted),
            ),
          ),
        ],
      );
    }
    final (String msg, String action, VoidCallback tap) = switch (status) {
      GpsStatus.deniedForever => ('El permiso de ubicación está bloqueado. Actívalo en los ajustes para que te vean en el mapa.', 'Abrir ajustes', () => Geolocator.openAppSettings()),
      GpsStatus.serviceOff => ('Tu GPS está apagado. Préndelo para que tu dueño y los pasajeros te vean en el mapa.', 'Prender GPS', () => Geolocator.openLocationSettings()),
      _ => ('Permite la ubicación para que tu dueño y los pasajeros te vean en el mapa.', 'Permitir ubicación', onRetry),
    };
    return AppCard(
      radius: Dimens.rXl,
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
      child: Row(
        children: [
          const Icon(Icons.location_off_outlined, size: 28),
          const SizedBox(width: 14),
          Expanded(child: Text(msg, style: text.bodyMedium)),
          const SizedBox(width: 8),
          TextButton(onPressed: tap, child: Text(action)),
        ],
      ),
    );
  }
}
