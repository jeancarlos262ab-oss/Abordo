import 'package:flutter/material.dart';
import '../../../core/theme/app_tones.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/pulse_dot.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/state/session_controller.dart';
import '../../auth/ui/logout_button.dart';
import '../domain/driver_models.dart';
import '../state/driver_providers.dart';
import '../../../core/theme/app_icons.dart';
import 'active_shift_view.dart';
import 'driver_profile_page.dart';
import 'unit_picker.dart';

/// Pantalla del chofer: o elige unidad para empezar, o ve su turno en marcha.
class DriverHomePage extends ConsumerWidget {
  const DriverHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(sessionProvider).valueOrNull?.user.firstName ?? '';
    final shift = ref.watch(shiftProvider);
    final cobrando = shift.valueOrNull?.isActive ?? false;
    return PageScaffold(
      overlap: false,
      cover: true,
      title: 'Hola, $name',
      showBack: false,
      hero: _ShiftHero(shift: shift.valueOrNull, assignment: cobrando ? null : ref.watch(driverAssignmentProvider).valueOrNull),
      // Perfil y salir: menú de tres puntos arriba a la izquierda. No aparece mientras se cobra.
      leading: cobrando ? null : _DriverMenu(ref: ref),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AsyncValueView<ShiftState>(
            value: shift,
            onRetry: () => ref.invalidate(shiftProvider),
            data: (s) => s.isActive ? ActiveShiftView(shift: s) : const UnitPicker(),
          ),
        ],
      ),
    );
  }
}

/// Cifra principal del turno en la cabecera: es lo único que el chofer necesita de un vistazo.
class _ShiftHero extends StatelessWidget {
  const _ShiftHero({required this.shift, this.assignment});
  final ShiftState? shift;

  /// Cómo elige unidad el chofer (para decirle qué hacer); null mientras se consulta.
  final DriverAssignment? assignment;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final s = shift;
    if (s == null || !s.isActive) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Listo para\nempezar', style: text.headlineMedium?.copyWith(color: context.inkColor)),
          const SizedBox(height: 6),
          Text(
            switch (assignment) {
              null => 'Elige tu unidad para abrir turno.',
              DriverAssignment(ownerAssigns: true, unit: null) => 'Tu dueño aún no te asigna una unidad.',
              DriverAssignment(ownerAssigns: true) => 'Tu dueño te asignó tu unidad. Revísala y empieza.',
              _ => 'Toca tu unidad para abrir turno.',
            },
            style: text.bodyLarge?.copyWith(color: context.palette.muted),
          ),
        ],
      );
    }
    return Semantics(
      label: 'En turno ${s.unit!.label}, ${s.unit!.route}. Cobrado ${Money.format(s.amountCents)}, ${s.count} pasajeros.',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(2, 4, 14, 4),
            decoration: BoxDecoration(color: context.inkAt(.1), borderRadius: BorderRadius.circular(99)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PulseDot(size: 9),
                Text('EN TURNO', style: text.labelSmall?.copyWith(color: context.inkColor)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(s.unit!.label, style: text.titleLarge?.copyWith(color: context.inkColor), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(s.unit!.route, style: text.bodyMedium?.copyWith(color: context.palette.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 16),
          Text('Cobrado hoy', style: text.bodyLarge?.copyWith(color: context.palette.muted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Money.format(s.amountCents), style: text.displayLarge?.copyWith(color: context.inkColor)),
          ),
          const SizedBox(height: 4),
          Text(
            '${s.count} ${s.count == 1 ? 'pasajero' : 'pasajeros'} desde las ${AppDates.time(s.startedAt!)}',
            style: text.bodyLarge?.copyWith(color: context.palette.muted),
          ),
        ],
      ),
    );
  }
}

/// Menú expandible de tres puntos (esquina superior izquierda): Mi perfil y Cerrar sesión.
class _DriverMenu extends StatelessWidget {
  const _DriverMenu({required this.ref});
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    PopupMenuItem<String> item(String value, IconData icon, String label) => PopupMenuItem<String>(
          value: value,
          height: 52,
          child: Row(
            children: [
              Icon(icon, size: 22, color: AppColors.ink),
              const SizedBox(width: 12),
              Text(label, style: text.labelLarge?.copyWith(color: AppColors.ink)),
            ],
          ),
        );
    return PopupMenuButton<String>(
      tooltip: 'Menú',
      offset: const Offset(0, 48),
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      // Solo el icono, sin fondo (el tema pinta de negro los IconButton).
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: context.inkColor, padding: EdgeInsets.zero, alignment: Alignment.centerLeft), // pegado al borde izquierdo
      icon: const Icon(Icons.more_vert_rounded, size: 28),
      onSelected: (v) {
        if (v == 'perfil') {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DriverProfilePage()));
        } else if (v == 'salir') {
          confirmLogout(context, ref);
        }
      },
      itemBuilder: (_) => [
        item('perfil', AppIcons.user, 'Mi perfil'),
        item('salir', AppIcons.signOut, 'Cerrar sesión'),
      ],
    );
  }
}
