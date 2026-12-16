import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../core/state/paged.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/stale_refresh.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import '../../../core/widgets/mascot.dart';
import '../../../core/widgets/shine.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/tab_shell.dart';
import '../../auth/state/session_controller.dart';
import '../../owner/ui/owner_widgets.dart';
import '../domain/passenger_models.dart';
import '../state/passenger_providers.dart';
import 'passenger_account_tab.dart';
import 'trip_page.dart';
import 'unit_entry_page.dart';
import '../../../core/theme/app_tones.dart';

const _tabs = [
  NavTab('Pagar', AppIcons.scan),
  NavTab('Historial', AppIcons.receiptOutlined, AppIcons.receipt),
  NavTab('Cuenta', AppIcons.user),
];

/// Estructura del pasajero con sesión: igual que la del dueño (título arriba y barra flotante
/// oscura abajo con la pestaña activa en una píldora rosa). Pagar, Historial y Cuenta.
class PassengerShell extends ConsumerStatefulWidget {
  const PassengerShell({super.key});

  @override
  ConsumerState<PassengerShell> createState() => _PassengerShellState();
}

class _PassengerShellState extends ConsumerState<PassengerShell> {
  int _index = 0;

  void _go(int i) {
    if (i == 0) StaleRefresh.touch(ref, activeTripProvider);
    if (i == 1) StaleRefresh.touch(ref, paymentsProvider);
    if (i == 2) StaleRefresh.touch(ref, passengerProfileProvider);
    setState(() => _index = i);
  }

  Widget _body() => switch (_index) {
        0 => _PayTab(onAccount: () => _go(2)),
        1 => _HistoryTab(onPay: () => _go(0)),
        _ => const PassengerAccountTab(),
      };

  @override
  Widget build(BuildContext context) =>
      TabShell(tabs: _tabs, index: _index, onSelect: _go, selectedFraction: .42, bare: _index == 2, body: _body());
}

// ───────────────────────────── Pagar ─────────────────────────────

/// Pestaña "Pagar": una sola cosa dominante (la acción de pagar o el viaje en curso), el resumen del mes
/// y, solo si hace falta, un aviso para vincular el banco. Nada se repite: Historial y Cuenta ya están en la barra.
class _PayTab extends ConsumerWidget {
  const _PayTab({required this.onAccount});
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull?.user;
    final profile = ref.watch(passengerProfileProvider).valueOrNull;
    final history = ref.watch(paymentsProvider).valueOrNull;
    final trip = ref.watch(activeTripProvider).valueOrNull; // viaje pagado y sin finalizar

    final account = profile?.account;
    final trust = account != null ? 'Pagas con ${account.bank} ${account.phoneHint}' : 'Pagas desde la app de tu banco';
    final firstTime = trip == null && history != null && history.items.isEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(Dimens.pagePadding, 0, Dimens.pagePadding, 32),
      children: [
        _PayHero(greeting: 'Hola, ${user?.firstName ?? ''}', trip: trip, trust: trust),
        if (history != null && history.items.isNotEmpty) ...[
          const SizedBox(height: 14),
          _MonthSummary(cents: history.monthCents, count: history.monthCount),
        ],
        if (profile != null && !profile.linked) ...[
          const SizedBox(height: 14),
          _LinkNudge(onTap: onAccount),
        ],
        if (firstTime) ...[
          const SizedBox(height: 28),
          const _HowItWorks(),
        ],
      ],
    );
  }
}

/// Bloque principal: panel oscuro con la mascota asomándose por detrás del botón.
/// Sin viaje: invita a pagar. Con viaje en curso: muestra la unidad y lleva a su estado.
class _PayHero extends StatelessWidget {
  const _PayHero({required this.greeting, required this.trip, required this.trust});
  final String greeting;
  final Charge? trip;
  final String trust;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final soft = Colors.white.withOpacity(.72);
    final inTrip = trip != null;
    final route = trip?.route ?? '';

    final title = inTrip ? 'Viaje en curso' : '¿Subes a la unidad?';
    final body = inTrip ? '${trip!.unitLabel}${route.isEmpty ? '' : '\n$route'}' : 'Escanea su código y paga con CoDi.';

    void go() => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => inTrip ? TripStatusPage(chargeId: trip!.id) : const UnitEntryPage(),
        ));

    // La mascota va DETRÁS del panel: solo se le ve la cabeza y los hombros asomándose por arriba.
    const peek = 84.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Saludo a la izquierda; la mascota, a su altura y a la derecha.
        Positioned(
          left: 0,
          right: 96,
          top: 10,
          child: Semantics(header: true, child: Text(greeting, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.displaySmall)),
        ),
        const Positioned(
          right: 24,
          top: 0,
          width: 74,
          height: 104,
          child: IgnorePointer(child: Mascot(height: 104, shadow: false)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: peek),
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            decoration: BoxDecoration(color: context.panelColor, borderRadius: BorderRadius.circular(Dimens.rXl)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: text.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodyMedium?.copyWith(color: soft)),
                const SizedBox(height: 14),
                _HeroButton(
                  icon: inTrip ? AppIcons.bus : AppIcons.scan,
                  label: inTrip ? 'Ver estado del viaje' : 'Pagar mi pasaje',
                  onTap: go,
                ),
                if (!inTrip) ...[
                  const SizedBox(height: 12),
                  ExcludeSemantics(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(AppIcons.lock, size: 13, color: soft),
                        const SizedBox(width: 6),
                        Flexible(child: Text(trust, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(color: soft))),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Botón de la acción principal: píldora rosa sobre el panel oscuro, con destello suave cada cierto tiempo.
class _HeroButton extends StatelessWidget {
  const _HeroButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: ShineSweep(
        radius: 99,
        period: const Duration(seconds: 5),
        active: .18,
        color: Colors.white,
        opacity: .35,
        child: Material(
          color: AppColors.rose,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.lightImpact();
              onTap();
            },
            child: SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  children: [
                    Icon(icon, size: 24, color: AppColors.ink),
                    const SizedBox(width: 12),
                    Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium?.copyWith(color: AppColors.ink, fontWeight: FontWeight.w800))),
                    Icon(AppIcons.arrowRight, size: 22, color: AppColors.ink),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Resumen del mes en una sola línea: lo gastado a la izquierda y el número de pasajes a la derecha.
class _MonthSummary extends StatelessWidget {
  const _MonthSummary({required this.cents, required this.count});
  final int cents;
  final int count;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final trips = '$count ${count == 1 ? 'pasaje' : 'pasajes'}';
    return Semantics(
      container: true,
      label: 'Este mes llevas ${Money.spoken(cents)} en $trips',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(Dimens.rLg), border: Border.all(color: context.inkAt(.32))),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('ESTE MES', style: text.labelSmall?.copyWith(color: muted, letterSpacing: 1)),
                    const SizedBox(height: 2),
                    FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(Money.format(cents), style: tabular(text.headlineSmall))),
                  ],
                ),
              ),
              Container(width: 1, height: 36, color: context.hairline),
              const SizedBox(width: 18),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('PAGADOS', style: text.labelSmall?.copyWith(color: muted, letterSpacing: 1)),
                  const SizedBox(height: 2),
                  Text(trips, style: text.titleMedium),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Aviso discreto para vincular el banco (solo si aún no está vinculado).
class _LinkNudge extends StatelessWidget {
  const _LinkNudge({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: 'Vincula tu banco. Así pagas más rápido y guardamos tu historial.',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: context.inkAt(.06),
        borderRadius: BorderRadius.circular(Dimens.rLg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: context.inkAt(.1)),
                    child: Icon(AppIcons.bank, size: 20, color: context.inkColor),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Vincula tu banco', style: text.titleSmall),
                        Text('Paga más rápido y guarda tu historial', style: text.bodySmall?.copyWith(color: context.palette.muted)),
                      ],
                    ),
                  ),
                  Icon(AppIcons.caretRight, size: 18, color: context.palette.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Los tres pasos, solo para quien aún no ha pagado ningún pasaje.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    const steps = [
      (AppIcons.qr, 'Escanea', 'el código de la unidad'),
      (AppIcons.checkCircle, 'Confirma', 'la ruta y el precio'),
      (AppIcons.bank, 'Paga', 'en la app de tu banco'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Así de fácil', style: text.titleMedium),
        const SizedBox(height: 12),
        for (var i = 0; i < steps.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          Semantics(
            container: true,
            label: 'Paso ${i + 1}: ${steps[i].$2} ${steps[i].$3}',
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: context.inkAt(.08)),
                    child: Icon(steps[i].$1, size: 20, color: context.inkColor),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '${steps[i].$2} ', style: text.titleSmall),
                      TextSpan(text: steps[i].$3, style: text.bodyMedium?.copyWith(color: muted)),
                    ])),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ──────────────────────────── Historial ────────────────────────────

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab({required this.onPay});
  final VoidCallback onPay;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(paymentsProvider);
    await ref.read(paymentsProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return OwnerAsync<PagedState<PaymentItem>>(
      value: ref.watch(paymentsProvider),
      onRetry: () => ref.invalidate(paymentsProvider),
      loading: const Padding(padding: EdgeInsets.symmetric(horizontal: Dimens.pagePadding), child: OwnerSkeleton()),
      data: (h) {
        if (h.items.isEmpty) {
          return MessageView(face: AjoloteVariant.pasajero, icon: AppIcons.receiptOutlined, message: 'Aún no tienes pagos. Cuando pagues un pasaje aparecerá aquí.', actionLabel: 'Pagar mi pasaje', onAction: onPay, shine: true);
        }
        return RefreshIndicator(
          color: AppColors.rose,
          backgroundColor: context.panelColor,
          onRefresh: () => _refresh(ref),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              // A 400 px del final se pide la siguiente página (sin interrumpir el scroll).
              if (h.hasMore && !h.loadingMore && !h.loadMoreFailed && n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 400) {
                ref.read(paymentsProvider.notifier).loadMore();
              }
              return false;
            },
            child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(Dimens.pagePadding, 0, Dimens.pagePadding, 32),
            children: [
              OwnerListHeader(title: '${h.monthCount} ${h.monthCount == 1 ? 'pasaje' : 'pasajes'} este mes', subtitle: 'Este mes llevas ${Money.format(h.monthCents)}.'),
              const SizedBox(height: 10),
              // Igual que "Cobros del día" del dueño: filas abiertas separadas solo por una línea fina.
              for (var i = 0; i < h.items.length; i++) ...[
                if (i > 0) const OwnerDivider(),
                InkWell(
                  onTap: h.items[i].status == ChargeStatus.paid
                      ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TripStatusPage(chargeId: h.items[i].id)))
                      : null,
                  child: _PaymentRow(item: h.items[i], text: text, muted: p.muted),
                ),
              ],
              if (h.hasMore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: h.loadingMore
                        ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : TextButton.icon(
                            onPressed: () => ref.read(paymentsProvider.notifier).loadMore(),
                            icon: Icon(h.loadMoreFailed ? AppIcons.refresh : AppIcons.caretDown, size: 20),
                            label: Text(h.loadMoreFailed ? 'No se pudo cargar. Reintentar' : 'Cargar más'),
                          ),
                  ),
                ),
            ],
            ),
          ),
        );
      },
    );
  }
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow({required this.item, required this.text, required this.muted});
  final PaymentItem item;
  final TextTheme text;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (icon, color, label) = switch (item.status) {
      ChargeStatus.paid when item.tripActive => (AppIcons.bus, p.success, 'En viaje'),
      ChargeStatus.paid => (AppIcons.check, p.success, 'Pagado'),
      ChargeStatus.pending => (AppIcons.hourglass, muted, 'Pendiente'),
      ChargeStatus.expired => (AppIcons.timer, p.danger, 'Venció'),
      ChargeStatus.failed => (AppIcons.close, p.danger, 'No se pagó'),
    };
    return Semantics(
      container: true,
      label: '${Money.spoken(item.amountCents)}, ${item.unitLabel}, $label, ${AppDates.dayTime(item.createdAt)}',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: color.withOpacity(.16), shape: BoxShape.circle),
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Money.format(item.amountCents), style: tabular(text.titleLarge)),
                    Text(item.route.isEmpty ? item.unitLabel : '${item.unitLabel}, ${item.route}', style: text.bodyMedium?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(label, style: text.labelMedium?.copyWith(color: color)),
                  Text(AppDates.dayTime(item.createdAt), style: text.labelSmall?.copyWith(color: muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
