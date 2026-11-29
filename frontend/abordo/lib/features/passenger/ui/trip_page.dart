import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/bottom_action_bar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/pulse_dot.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ticket_card.dart';
import '../domain/passenger_models.dart';
import '../state/passenger_providers.dart';
import 'route_card.dart';

String _folio(Charge c) => (c.id.length > 8 ? c.id.substring(0, 8) : c.id).toUpperCase();

/// Estado del viaje ya pagado: mapa en vivo de la unidad mientras el viaje siga en curso.
/// No se vuelve a cobrar nada. El viaje sigue "en curso" hasta que el pasajero lo marca como
/// finalizado o hasta que el chofer termina su turno (entonces se cierra solo y aquí se avisa);
/// después queda en su historial (cuenta) solo como resumen.
class TripStatusPage extends ConsumerStatefulWidget {
  const TripStatusPage({super.key, required this.chargeId});
  final String chargeId;

  @override
  ConsumerState<TripStatusPage> createState() => _TripStatusPageState();
}

class _TripStatusPageState extends ConsumerState<TripStatusPage> {
  bool _finishing = false;

  Future<void> _finish() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirm(
      context,
      title: '¿Ya terminó tu viaje?',
      message: 'Al finalizarlo dejarás de ver el mapa de esta unidad. Para tu siguiente viaje tendrás que pagar de nuevo.',
      confirmLabel: 'Sí, finalizar',
      cancelLabel: 'Todavía no',
    );
    if (!ok || !mounted) return;
    setState(() => _finishing = true);
    try {
      await ref.read(passengerRepositoryProvider).finishTrip(widget.chargeId);
      HapticFeedback.mediumImpact();
      ref.invalidate(tripProvider(widget.chargeId));
      ref.invalidate(activeTripProvider); // vuelve a aparecer "Pagar mi pasaje"
      ref.invalidate(paymentsProvider);
      showMessageOn(messenger, 'Viaje finalizado. ¡Gracias!');
    } on ApiException catch (e) {
      showMessageOn(messenger, e.message, error: true);
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // El estado se consulta cada pocos segundos mientras el viaje sigue en curso. Si pasa a finalizado sin que
    // el pasajero lo haya marcado (el chofer terminó su turno), la pantalla de inicio vuelve a la normalidad:
    // desaparece "Ver estado del viaje" y regresa "Pagar mi pasaje".
    ref.listen<AsyncValue<Charge>>(tripProvider(widget.chargeId), (prev, next) {
      final wasActive = prev?.valueOrNull?.tripActive ?? false;
      final now = next.valueOrNull;
      if (wasActive && now != null && !now.tripActive) {
        ref.invalidate(activeTripProvider);
        ref.invalidate(paymentsProvider);
        if (now.endedByDriver) HapticFeedback.mediumImpact();
      }
    });
    final trip = ref.watch(tripProvider(widget.chargeId));
    final c = trip.valueOrNull;
    final text = Theme.of(context).textTheme;
    final active = c?.tripActive ?? false;
    return PageScaffold(
      overlap: false,
      title: 'Estado de mi viaje',
      bottomBar: active
          ? BottomActionBar(children: [
              AppButton(label: 'Marcar como finalizado', icon: AppIcons.check, loading: _finishing, onPressed: _finish),
            ])
          : null,
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c == null ? 'Tu viaje' : (active ? 'Viaje en curso' : 'Viaje finalizado'), style: text.headlineMedium?.copyWith(color: AppColors.ink)),
          if (c != null) ...[
            const SizedBox(height: 2),
            Text('${c.unitLabel} · ${c.route}', style: text.bodyLarge?.copyWith(color: AppColors.graphite)),
          ],
        ],
      ),
      child: AsyncValueView<Charge>(
        value: trip,
        onRetry: () => ref.invalidate(tripProvider(widget.chargeId)),
        data: (c) {
          if (c.status != ChargeStatus.paid) {
            return const MessageView(icon: AppIcons.warningCircle, message: 'Este viaje no se pagó, así que no hay estado que mostrar.');
          }
          return _Body(charge: c);
        },
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.charge});
  final Charge charge;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final active = charge.tripActive;
    final byDriver = charge.endedByDriver;
    final paidAt = charge.paidAt;
    final finishedAt = charge.tripFinishedAt == null ? '' : ' el ${AppDates.dayTime(charge.tripFinishedAt!)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: AppCard(
            color: active ? p.accentSoft : null,
            shadow: false,
            radius: Dimens.rXl,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (active) PulseDot(color: p.accent) else Icon(AppIcons.checkCircle, color: p.success),
                SizedBox(width: active ? 10 : 12),
                Expanded(
                  child: Text(
                    active
                        ? 'Tu pasaje está pagado. Cuando llegues, marca el viaje como finalizado.'
                        : byDriver
                            ? 'El chofer ha terminado su turno$finishedAt. Tu viaje se dio por finalizado; para tu siguiente viaje tendrás que pagar de nuevo.'
                            : 'Terminaste este viaje$finishedAt.',
                    style: text.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
        // El mapa en vivo solo mientras el viaje sigue en curso; ya pagado, no se cobra por verlo.
        if (active) ...[
          const SizedBox(height: 16),
          PassengerRouteCard(charge: charge),
        ],
        const SizedBox(height: 16),
        TicketCard(
          top: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(charge.unitLabel, style: text.titleLarge),
                    Text(charge.route, style: text.bodyMedium?.copyWith(color: p.muted)),
                  ],
                ),
              ),
              Text(Money.format(charge.amountCents), style: tabular(text.headlineSmall)),
            ],
          ),
          details: TicketInfoGrid(items: [
            TicketInfo('FOLIO', _folio(charge), icon: AppIcons.receipt),
            TicketInfo('PAGADO', paidAt == null ? '—' : AppDates.dayTime(paidAt), icon: AppIcons.calendar),
            const TicketInfo('MÉTODO', 'CoDi · app de tu banco', icon: AppIcons.bank),
            TicketInfo('ESTADO', active ? 'En viaje' : (byDriver ? 'Turno terminado' : 'Finalizado'), icon: active ? AppIcons.bus : AppIcons.checkCircle),
          ]),
          bottom: Row(
            children: [
              Expanded(child: Text('Total pagado', style: text.bodyLarge?.copyWith(color: p.muted))),
              Text(Money.format(charge.amountCents), style: tabular(text.headlineSmall)),
            ],
          ),
          footer: TicketBarcode(seed: _folio(charge)),
        ),
      ],
    );
  }
}
