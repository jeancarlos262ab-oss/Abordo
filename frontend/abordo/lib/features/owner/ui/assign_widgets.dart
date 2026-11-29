import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/dialogs.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'owner_widgets.dart';

// ───────────────────────── Quién escoge la unidad ─────────────────────────

/// Interruptor de dos opciones: los choferes escogen su unidad al empezar turno, o el dueño se la asigna
/// (y entonces el chofer ya no puede escoger: solo ve su unidad y el botón de empezar).
class AssignmentModeCard extends ConsumerStatefulWidget {
  const AssignmentModeCard({super.key});

  @override
  ConsumerState<AssignmentModeCard> createState() => _AssignmentModeCardState();
}

class _AssignmentModeCardState extends ConsumerState<AssignmentModeCard> {
  /// Opción recién tocada, para que se vea al instante mientras el servidor responde.
  String? _pending;

  Future<void> _set(String mode) async {
    if (_pending != null) return;
    setState(() => _pending = mode);
    try {
      await ref.read(ownerRepositoryProvider).setAssignmentMode(mode);
      ref.invalidate(settingsProvider);
      await ref.read(settingsProvider.future);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final settings = ref.watch(settingsProvider).valueOrNull;
    final current = _pending ?? settings?.assignmentMode ?? 'driver_choice';
    final assigns = current == 'owner_assigns';
    return _FullWidthStrip(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('¿Quién escoge la unidad?', style: text.titleMedium),
          const SizedBox(height: 2),
          Text(
            assigns
                ? 'Tú asignas la unidad de cada chofer. Ellos ya no pueden escoger: solo ven su unidad y empiezan el turno.'
                : 'Cada chofer escoge su unidad al empezar el turno.',
            style: text.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 12),
          // Selector de dos opciones pegadas en el centro, dentro de un mismo contorno negro; la activa va en negro.
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: context.inkColor, width: 1.5),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _ModeOption(label: 'El chofer escoge', icon: AppIcons.user, selected: !assigns, onTap: () => _set('driver_choice'))),
                  Expanded(child: _ModeOption(label: 'Yo la asigno', icon: AppIcons.bus, selected: assigns, onTap: () => _set('owner_assigns'))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final fg = selected ? context.buttonFg : context.inkColor;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? context.buttonBg : Colors.transparent,
        child: InkWell(
          onTap: selected
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(selected ? AppIcons.checkCircle : icon, size: 18, color: fg),
                  const SizedBox(width: 7),
                  Flexible(child: Text(label, style: text.labelLarge?.copyWith(color: fg), textAlign: TextAlign.center, maxLines: 2)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Franja rosa (un poco más oscura que el fondo), sin esquinas redondeadas ni borde, pegada a los lados de la ventana (se sale del margen
/// de la pantalla). El contenido queda alineado con el margen normal de la página.
class _FullWidthStrip extends StatelessWidget {
  const _FullWidthStrip({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).width;
    // Rosa un poco más oscuro que el fondo de la pantalla (a medio camino hacia el rosa de los botones).
    final fill = context.isDarkTheme ? context.palette.card : Color.lerp(context.palette.background, AppColors.roseButton, .5)!;
    final strip = ColoredBox(
      color: fill,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Dimens.pagePadding, vertical: 16),
        child: child,
      ),
    );
    return LayoutBuilder(
      builder: (context, c) {
        if (!c.hasBoundedWidth || c.maxWidth <= 0 || c.maxWidth >= screen) return strip;
        return FractionallySizedBox(widthFactor: screen / c.maxWidth, child: strip);
      },
    );
  }
}

// ───────────────────────── Franja "asignado" dentro de las tarjetas ─────────────────────────

/// Lo que ya está asignado (la unidad de un chofer o el chofer de una unidad) y el botón para asignar o cambiar.
class AssignStrip extends StatelessWidget {
  const AssignStrip({super.key, required this.label, required this.value, required this.assigned, required this.actionLabel, required this.onAction, this.icon = AppIcons.bus});

  /// Rótulo pequeño: "UNIDAD ASIGNADA" o "CHOFER ASIGNADO".
  final String label;

  /// Qué tiene asignado, o el aviso de que no tiene nada.
  final String value;
  final bool assigned;
  final String actionLabel;
  final VoidCallback onAction;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: context.inkAt(.06), borderRadius: BorderRadius.circular(Dimens.rMd)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: '$label: $value',
            excludeSemantics: true,
            child: Row(
              children: [
                Icon(icon, size: 20, color: assigned ? context.inkColor : muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: text.labelSmall?.copyWith(color: muted)),
                      const SizedBox(height: 1),
                      Text(
                        value,
                        style: assigned ? text.titleSmall : text.bodyMedium?.copyWith(color: muted),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          PillButton(label: actionLabel, icon: assigned ? AppIcons.refresh : AppIcons.plus, filled: !assigned, onPressed: onAction),
        ],
      ),
    );
  }
}

// ───────────────────────── Hojas para escoger ─────────────────────────

/// Desde un chofer: la lista de unidades (con su ruta) para asignarle una.
Future<void> openAssignUnitSheet(BuildContext context, DriverItem driver) => showFormSheet<void>(
      context,
      title: 'Asignar unidad',
      builder: (_) => _AssignUnitList(driverId: driver.id),
    );

/// Desde una unidad: la lista de choferes para asignarle uno.
Future<void> openAssignDriverSheet(BuildContext context, OwnerUnit unit) => showFormSheet<void>(
      context,
      title: 'Asignar chofer',
      builder: (_) => _AssignDriverList(unitId: unit.id),
    );

/// Asigna (o quita con [unitId] null), refresca las dos listas y cierra la hoja.
Future<void> _assign(BuildContext context, WidgetRef ref, {required int driverId, required int? unitId, required String done, required void Function(bool) setBusy}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  setBusy(true);
  try {
    await ref.read(ownerRepositoryProvider).assignUnit(driverId, unitId);
    ref.invalidate(driversProvider);
    ref.invalidate(unitsProvider);
    HapticFeedback.mediumImpact();
    navigator.pop();
    showMessageOn(messenger, done);
  } catch (e) {
    showMessageOn(messenger, friendlyError(e), error: true);
    setBusy(false);
  }
}

class _AssignUnitList extends ConsumerStatefulWidget {
  const _AssignUnitList({required this.driverId});
  final int driverId;

  @override
  ConsumerState<_AssignUnitList> createState() => _AssignUnitListState();
}

class _AssignUnitListState extends ConsumerState<_AssignUnitList> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final drivers = ref.watch(driversProvider).valueOrNull ?? const <DriverItem>[];
    final units = (ref.watch(unitsProvider).valueOrNull ?? const <OwnerUnit>[]).where((u) => u.active).toList();
    final driver = drivers.where((d) => d.id == widget.driverId).firstOrNull;
    if (driver == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Elige la unidad que va a manejar ${driver.name}.', style: text.bodyMedium?.copyWith(color: muted)),
        const SizedBox(height: 12),
        if (units.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('No tienes unidades activas. Agrega o enciende una en la pestaña Unidades.', style: text.bodyMedium?.copyWith(color: muted), textAlign: TextAlign.center),
          ),
        for (final u in units)
          _PickRow(
            leading: const _IconBubble(icon: AppIcons.bus),
            title: u.label,
            subtitle: '${u.route} · ${Money.format(u.fareCents)}',
            note: driver.assignedUnit?.id == u.id
                ? 'Asignada a ${driver.name}'
                : (u.assignedDriver == null ? null : 'La tiene ${u.assignedDriver!.name}; pasará a ${driver.name}'),
            selected: driver.assignedUnit?.id == u.id,
            enabled: !_busy,
            onTap: () => _assign(context, ref, driverId: driver.id, unitId: u.id, done: '${u.label} asignada a ${driver.name}.', setBusy: (b) {
              if (mounted) setState(() => _busy = b);
            }),
          ),
        if (driver.assignedUnit != null) ...[
          const SizedBox(height: 12),
          PillButton(
            label: 'Quitar unidad',
            icon: AppIcons.close,
            onPressed: _busy ? null : () => _assign(context, ref, driverId: driver.id, unitId: null, done: 'Ya no tiene unidad asignada.', setBusy: (b) {
              if (mounted) setState(() => _busy = b);
            }),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

class _AssignDriverList extends ConsumerStatefulWidget {
  const _AssignDriverList({required this.unitId});
  final int unitId;

  @override
  ConsumerState<_AssignDriverList> createState() => _AssignDriverListState();
}

class _AssignDriverListState extends ConsumerState<_AssignDriverList> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final units = ref.watch(unitsProvider).valueOrNull ?? const <OwnerUnit>[];
    final drivers = (ref.watch(driversProvider).valueOrNull ?? const <DriverItem>[]).where((d) => d.active).toList();
    final unit = units.where((u) => u.id == widget.unitId).firstOrNull;
    if (unit == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Elige quién va a manejar ${unit.label} (${unit.route}).', style: text.bodyMedium?.copyWith(color: muted)),
        const SizedBox(height: 12),
        if (drivers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('No tienes choferes con acceso. Agrega uno en la pestaña Choferes.', style: text.bodyMedium?.copyWith(color: muted), textAlign: TextAlign.center),
          ),
        for (final d in drivers)
          _PickRow(
            leading: InitialsAvatar(name: d.name, size: 44, active: true),
            title: d.name,
            subtitle: '@${d.login}',
            note: unit.assignedDriver?.id == d.id
                ? 'Chofer de ${unit.label}'
                : (d.assignedUnit == null ? 'Sin unidad asignada' : 'Tiene ${d.assignedUnit!.label} · ${d.assignedUnit!.route}; pasará a ${unit.label}'),
            selected: unit.assignedDriver?.id == d.id,
            enabled: !_busy,
            onTap: () => _assign(context, ref, driverId: d.id, unitId: unit.id, done: '${d.name} ahora maneja ${unit.label}.', setBusy: (b) {
              if (mounted) setState(() => _busy = b);
            }),
          ),
        if (unit.assignedDriver != null) ...[
          const SizedBox(height: 12),
          PillButton(
            label: 'Quitar chofer',
            icon: AppIcons.close,
            onPressed: _busy ? null : () => _assign(context, ref, driverId: unit.assignedDriver!.id, unitId: null, done: '${unit.label} quedó sin chofer asignado.', setBusy: (b) {
              if (mounted) setState(() => _busy = b);
            }),
          ),
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Fila de la lista de la hoja: quién o qué es, un dato corto y, si ya es la asignada, una palomita.
class _PickRow extends StatelessWidget {
  const _PickRow({required this.leading, required this.title, required this.subtitle, required this.selected, required this.enabled, required this.onTap, this.note});
  final Widget leading;
  final String title;
  final String subtitle;
  final String? note;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    return Semantics(
      button: true,
      selected: selected,
      label: '$title, $subtitle${note == null ? '' : ', $note'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: selected ? context.inkAt(.08) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Dimens.rMd),
            side: BorderSide(color: selected ? context.inkColor : context.inkAt(.2), width: selected ? 1.6 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled && !selected ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              child: Row(
                children: [
                  leading,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(subtitle, style: text.bodyMedium?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                        if (note != null) Text(note!, style: text.bodySmall?.copyWith(color: muted), maxLines: 2, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(selected ? AppIcons.checkCircle : AppIcons.caretRight, size: selected ? 24 : 18, color: selected ? context.inkColor : muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IconBubble extends StatelessWidget {
  const _IconBubble({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: context.inkAt(.08), shape: BoxShape.circle),
        child: Icon(icon, size: 22, color: context.inkColor),
      );
}
