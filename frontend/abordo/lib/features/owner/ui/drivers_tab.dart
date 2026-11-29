import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/submit_mixin.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'assign_widgets.dart';
import 'live_board.dart';
import 'owner_widgets.dart';
import 'unit_location_page.dart';

Future<void> _openForm(BuildContext context, {DriverItem? driver}) => showFormSheet<void>(
      context,
      title: driver == null ? 'Nuevo chofer' : 'Editar chofer',
      builder: (_) => _DriverForm(driver: driver),
    );

class DriversTab extends ConsumerWidget {
  const DriversTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // En vivo: quién ya está manejando y cobrando (se actualiza solo cada pocos segundos).
    final live = ref.watch(liveProvider).valueOrNull ?? LiveBoard.empty;
    final ownerAssigns = ref.watch(settingsProvider).valueOrNull?.ownerAssigns ?? false;
    final filter = ref.watch(driversFilterProvider);
    bool busy(DriverItem d) => live.byDriver(d.id) != null;
    bool free(DriverItem d) => d.active && live.byDriver(d.id) == null;
    return OwnerList<DriverItem>(
        filterBar: (ctx, all) => OwnerFilterChips(
          selected: filter,
          onSelected: (f) => ref.read(driversFilterProvider.notifier).state = f,
          total: all.length,
          busy: all.where(busy).length,
          free: all.where(free).length,
        ),
        keep: (d) => filter == OwnerFilter.all || (filter == OwnerFilter.busy ? busy(d) : free(d)),
        filteredEmptyMessage: filter == OwnerFilter.busy ? 'Ningún chofer está en ruta ahora.' : 'No hay choferes libres ahora.',
        value: ref.watch(driversProvider),
        onRefresh: () async => ref.invalidate(driversProvider),
        emptyIcon: AppIcons.groupsOutlined,
        emptyMessage: 'Aún no tienes choferes. Agrega uno para que pueda entrar y ver sus cobros.',
        addLabel: 'Agregar chofer',
        onAdd: () => _openForm(context),
        header: (ctx, items) {
          final on = items.where((d) => d.active).length;
          final off = items.length - on;
          final driving = live.shifts.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OwnerListHeader(
                title: '${items.length} ${items.length == 1 ? 'chofer' : 'choferes'}',
                subtitle: [
                  driving == 0 ? 'Nadie en turno' : (driving == 1 ? '1 en turno ahora' : '$driving en turno ahora'),
                  if (off > 0) '$off sin acceso',
                ].join(' · '),
              ),
              const SizedBox(height: 12),
              const AssignmentModeCard(),
            ],
          );
        },
        itemBuilder: (ctx, d) => _DriverRow(driver: d, shift: live.byDriver(d.id), ownerAssigns: ownerAssigns),
      );
  }
}

/// Tarjeta de chofer (el contorno lo pone [OwnerList]): arriba avatar, nombre, usuario e interruptor de
/// acceso; luego su estado (y lo cobrado si está en turno), la unidad asignada y, tras una línea fina,
/// las acciones a todo el ancho.
class _DriverRow extends ConsumerStatefulWidget {
  const _DriverRow({required this.driver, this.shift, this.ownerAssigns = false});
  final DriverItem driver;

  /// El dueño asigna las unidades: se muestra su unidad asignada y el botón para asignar o cambiar.
  final bool ownerAssigns;

  /// Turno abierto del chofer (null: no está manejando ahora).
  final LiveShift? shift;

  @override
  ConsumerState<_DriverRow> createState() => _DriverRowState();
}

class _DriverRowState extends ConsumerState<_DriverRow> {
  bool _busy = false;

  Future<void> _toggle(bool on) async {
    setState(() => _busy = true);
    try {
      await ref.read(ownerRepositoryProvider).updateDriver(widget.driver.id, active: on);
      ref.invalidate(driversProvider);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final d = widget.driver;

    return Semantics(
      container: true,
      label: '${d.name}, usuario ${d.login}, ${!d.active ? 'sin acceso' : (widget.shift == null ? 'con acceso' : 'en turno en ${widget.shift!.unitLabel}, lleva ${Money.spoken(widget.shift!.amountCents)}')}.${widget.ownerAssigns && d.active ? (d.assignedUnit == null ? ' Sin unidad asignada.' : ' Unidad asignada: ${d.assignedUnit!.label}, ${d.assignedUnit!.route}.') : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Quién es: avatar, nombre y usuario; el acceso a la app se enciende o apaga a la derecha.
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                InitialsAvatar(name: d.name, size: 52, active: d.active),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.name, style: text.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text('@${d.login}', style: text.bodyMedium?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  label: 'Acceso a la app de ${d.name}',
                  child: Switch(value: d.active, onChanged: _busy ? null : _toggle),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Estado de hoy: etiqueta a la izquierda y, si está en turno, lo que lleva cobrado a la derecha.
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: StateTag(
                      label: !d.active ? 'Sin acceso' : (widget.shift == null ? 'Puede cobrar' : 'En turno · ${widget.shift!.unitLabel}'),
                      on: d.active && widget.shift != null,
                    ),
                  ),
                ),
                if (widget.shift != null) ...[
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(Money.format(widget.shift!.amountCents), style: tabular(text.titleLarge)),
                      Text('cobrado en el turno', style: text.labelSmall?.copyWith(color: muted)),
                    ],
                  ),
                ],
              ],
            ),
            if (widget.ownerAssigns && d.active) ...[
              const SizedBox(height: 14),
              AssignStrip(
                label: 'UNIDAD ASIGNADA',
                value: d.assignedUnit == null ? 'Sin unidad asignada' : '${d.assignedUnit!.label} · ${d.assignedUnit!.route}',
                assigned: d.assignedUnit != null,
                actionLabel: d.assignedUnit == null ? 'Asignar unidad' : 'Cambiar unidad',
                onAction: () => openAssignUnitSheet(context, d),
              ),
            ],
            const SizedBox(height: 14),
            const OwnerDivider(),
            const SizedBox(height: 14),
            // Dónde va ahora: la misma pantalla de ubicación que ve el pasajero en su viaje (si no está en turno, ahí mismo se avisa).
            SizedBox(
              width: double.infinity,
              child: PillButton(
                label: widget.shift == null ? 'Ver ubicación' : 'Ver dónde va ahora',
                icon: AppIcons.mapPin,
                filled: widget.shift != null,
                onPressed: () => Navigator.of(context).push(UnitLocationPage.route(driver: d)),
              ),
            ),
            const SizedBox(height: 10),
            // Dos botones de contorno que se reparten todo el ancho.
            Row(
              children: [
                Expanded(child: PillButton(label: 'Editar', icon: AppIcons.pencil, onPressed: () => _openForm(context, driver: d))),
                const SizedBox(width: 10),
                Expanded(child: PillButton(label: 'Nuevo PIN', icon: AppIcons.hash, onPressed: () => _openForm(context, driver: d))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DriverForm extends ConsumerStatefulWidget {
  const _DriverForm({this.driver});
  final DriverItem? driver;

  @override
  ConsumerState<_DriverForm> createState() => _DriverFormState();
}

class _DriverFormState extends ConsumerState<_DriverForm> with SubmitMixin<_DriverForm> {
  late final _name = TextEditingController(text: widget.driver?.name);
  final _login = TextEditingController();
  final _pin = TextEditingController();
  late bool _active = widget.driver?.active ?? true;

  bool get _editing => widget.driver != null;

  @override
  void dispose() {
    _name.dispose();
    _login.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final repo = ref.read(ownerRepositoryProvider);
    String? finalLogin; // el usuario con el que quedó (puede ser una variante del que se escribió)
    final ok = await submit(() async {
      final d = widget.driver;
      if (d == null) {
        finalLogin = (await repo.createDriver(name: _name.text.trim(), login: _login.text.trim(), pin: _pin.text)).login;
      } else {
        await repo.updateDriver(d.id, name: _name.text.trim(), pin: _pin.text, active: _active);
      }
    });
    if (ok && mounted) {
      ref.invalidate(driversProvider);
      final asked = _login.text.trim();
      final login = finalLogin ?? asked;
      final changed = login.toLowerCase() != asked.toLowerCase();
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      if (!_editing) {
        showMessageOn(
          messenger,
          changed
              ? 'Chofer creado. Ese usuario ya lo usa otra cuenta, así que el suyo es "$login". Dale ese usuario y su PIN.'
              : 'Chofer creado. Dale su usuario "$login" y su PIN.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(label: 'Nombre del chofer', icon: AppIcons.badge, controller: _name, validator: Validators.minLength(2, 'El nombre')),
          if (!_editing)
            LabeledField(
              label: 'Usuario',
              helper: 'Con este usuario entrará a la app.',
              icon: AppIcons.user,
              controller: _login,
              validator: Validators.all([
                Validators.minLength(3, 'El usuario'),
                (v) => RegExp(r'^[\w.@-]+$').hasMatch(v!.trim()) ? null : 'Usa letras, números, punto o guion, sin espacios.',
                // Solo importan tus propios choferes (sin importar mayúsculas o minúsculas): si otra cuenta ya usa
                // ese usuario, el servidor le asigna una variante y te dice cuál quedó.
                (v) {
                  final taken = ref.read(driversProvider).valueOrNull ?? const <DriverItem>[];
                  final wanted = v!.trim().toLowerCase();
                  return taken.any((d) => d.login.trim().toLowerCase() == wanted) ? 'Ya tienes un chofer con ese usuario. Elige otro.' : null;
                },
              ]),
            ),
          LabeledField(
            label: _editing ? 'PIN nuevo (opcional)' : 'PIN',
            helper: _editing ? 'Déjalo vacío para conservar el actual.' : 'De 4 a 6 números.',
            icon: AppIcons.hash,
            controller: _pin,
            digitsOnly: true,
            obscure: true,
            maxLength: 6,
            textInputAction: TextInputAction.done,
            validator: _editing ? Validators.optional(Validators.digits(4, 6, 'El PIN')) : Validators.digits(4, 6, 'El PIN'),
          ),
          if (_editing) ...[
            AppCard(
              shadow: false,
              onTap: () => setState(() => _active = !_active),
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(child: Text('Puede entrar a la app', style: Theme.of(context).textTheme.titleMedium)),
                  ExcludeSemantics(child: Switch(value: _active, onChanged: (v) => setState(() => _active = v))),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          const SizedBox(height: 8),
          AppButton(label: 'Guardar', icon: AppIcons.check, loading: busy, onPressed: _save),
        ],
      ),
    );
  }
}
