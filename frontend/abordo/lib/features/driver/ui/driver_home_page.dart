import 'package:flutter/material.dart';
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
      // Perfil y salir: abajo a la derecha, solo icono sobre fondo negro. No aparecen mientras se cobra.
      floatingActionButton: cobrando
          ? null
          : Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RoundAction(
            icon: AppIcons.user,
            tooltip: 'Mi perfil',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DriverProfilePage())),
          ),
          const SizedBox(width: 12),
          _RoundAction(icon: AppIcons.signOut, tooltip: 'Salir', onTap: () => confirmLogout(context, ref)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AsyncValueView<ShiftState>(
            value: shift,
            onRetry: () => ref.invalidate(shiftProvider),
            data: (s) => s.isActive ? ActiveShiftView(shift: s) : const UnitPicker(),
          ),
          if (!cobrando) const SizedBox(height: 72), // sitio para los botones flotantes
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
          Text('Listo para\nempezar', style: text.headlineMedium?.copyWith(color: AppColors.ink)),
          const SizedBox(height: 6),
          Text(
            assignment == null || !assignment!.ownerAssigns
                ? 'Elige tu unidad para abrir turno.'
                : (assignment!.unit == null ? 'Tu dueño aún no te asigna una unidad.' : 'Tu dueño ya te asignó tu unidad.'),
            style: text.bodyLarge?.copyWith(color: AppColors.graphite),
          ),
        ],
      );
    }
    return Semantics(
      label: 'En turno ${s.unit!.label}. Cobrado ${Money.format(s.amountCents)}, ${s.count} pasajeros.',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(2, 4, 14, 4),
            decoration: BoxDecoration(color: Colors.black.withOpacity(.08), borderRadius: BorderRadius.circular(99)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PulseDot(size: 9),
                Flexible(
                  child: Text(
                    'EN TURNO · ${s.unit!.label} · ${s.unit!.route}',
                    style: text.labelSmall?.copyWith(color: AppColors.ink),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text('Cobrado hoy', style: text.bodyLarge?.copyWith(color: AppColors.graphite)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(Money.format(s.amountCents), style: text.displayLarge?.copyWith(color: AppColors.ink)),
          ),
          const SizedBox(height: 4),
          Text(
            '${s.count} ${s.count == 1 ? 'pasajero' : 'pasajeros'} · desde las ${AppDates.time(s.startedAt!)}',
            style: text.bodyLarge?.copyWith(color: AppColors.graphite),
          ),
        ],
      ),
    );
  }
}

/// Botón redondo negro con solo el icono en blanco.
class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: AppColors.ink,
          foregroundColor: Colors.white,
          fixedSize: const Size.square(56),
          shape: const CircleBorder(),
        ),
        icon: Icon(icon, size: 26),
      );
}
