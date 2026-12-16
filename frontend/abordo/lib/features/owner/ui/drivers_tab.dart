import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tones.dart';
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
import 'owner_widgets.dart';
import 'shift_details.dart';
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
    final paged = ref.watch(driversProvider);
    final state = paged.valueOrNull;
    bool busy(DriverItem d) => live.byDriver(d.id) != null;
    bool free(DriverItem d) => d.active && live.byDriver(d.id) == null;
    // Las cifras salen del servidor (toda la lista), no solo de las páginas ya cargadas.
    final total = state?.total ?? 0;
    final on = state?.activeCount ?? 0;
    final driving = live.shifts.length;
    final off = (total - on).clamp(0, total).toInt();
    return OwnerList<DriverItem>(
      boxed: false,
      hasMore: state?.hasMore ?? false,
      loadingMore: state?.loadingMore ?? false,
      loadMoreFailed: state?.loadMoreFailed ?? false,
      onLoadMore: () => ref.read(driversProvider.notifier).loadMore(),
      filterBar: (ctx, all) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OwnerFilterChips(
            selected: filter,
            onSelected: (f) => ref.read(driversFilterProvider.notifier).state = f,
            total: total,
            busy: driving,
            free: (on - driving).clamp(0, on).toInt(),
          ),
          if (off > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10, left: 2),
              child: Text(
                off == 1 ? '1 chofer sin acceso a la app.' : '$off choferes sin acceso a la app.',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: ctx.palette.muted),
              ),
            ),
        ],
      ),
      keep: (d) => filter == OwnerFilter.all || (filter == OwnerFilter.busy ? busy(d) : free(d)),
      filteredEmptyMessage: filter == OwnerFilter.busy ? 'Ningún chofer está en ruta ahora.' : 'No hay choferes libres ahora.',
      value: paged.whenData((s) => s.items),
      onRefresh: () async {
        ref.invalidate(driversProvider);
        await ref.read(driversProvider.future);
      },
      emptyIcon: AppIcons.groupsOutlined,
      emptyMessage: 'Aún no tienes choferes. Agrega uno para que pueda entrar y ver sus cobros.',
      addLabel: 'Agregar chofer',
      onAdd: () => _openForm(context),
      header: (ctx, items) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 6),
            // Igual que en Unidades: lo que se configura una vez va cerrado en una sola fila y lo primero
            // que se ve son los choferes.
            SetupPanel(
              icon: AppIcons.bus,
              title: '¿Quién escoge la unidad?',
              summary: ownerAssigns ? 'Tú asignas la unidad de cada chofer' : 'Cada chofer escoge su unidad al empezar el turno',
              child: const AssignmentModeCard(bare: true, showTitle: false),
            ),
          ],
        );
      },
      itemBuilder: (ctx, d) => _DriverRow(driver: d, shift: live.byDriver(d.id), ownerAssigns: ownerAssigns),
    );
  }
}

/// Un chofer: avatar, nombre y estado arriba; si va en turno, una franja oscura con su unidad y lo que lleva
/// cobrado (al tocarla se abren los detalles del turno); y al pie las acciones con su nombre escrito.
/// Si el dueño asigna, entre las dos va su unidad asignada. El acceso a la app ya no es un interruptor suelto
/// en la lista (se movía por error): es una acción con confirmación.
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

  Future<void> _setAccess(bool on) async {
    final d = widget.driver;
    if (!on) {
      final shift = widget.shift;
      final ok = await confirm(
        context,
        title: 'Quitar acceso a ${d.name}',
        message: 'Ya no podrá entrar a la app ni cobrar.${shift == null ? '' : ' Ahora mismo va en turno en ${shift.unitLabel}.'} Puedes devolverle el acceso cuando quieras.',
        confirmLabel: 'Quitar acceso',
        danger: true,
        icon: AppIcons.lock,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(ownerRepositoryProvider).updateDriver(d.id, active: on);
      ref.invalidate(driversProvider);
      if (mounted) showMessage(context, on ? '${d.name} ya puede entrar a la app.' : '${d.name} ya no puede entrar a la app.');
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
    final s = widget.shift;

    final PillTone tone;
    final String status;
    if (!d.active) {
      tone = PillTone.off;
      status = 'Sin acceso';
    } else if (s == null) {
      tone = PillTone.idle;
      status = 'Libre';
    } else if (s.offRoute) {
      tone = PillTone.warn;
      status = 'Fuera de ruta';
    } else if (s.noSignal) {
      tone = PillTone.warn;
      status = 'Sin señal';
    } else {
      tone = PillTone.live;
      status = 'En turno';
    }

    return Semantics(
      container: true,
      label: '${d.name}, usuario ${d.login}, ${!d.active ? 'sin acceso' : (s == null ? 'con acceso' : 'en turno en ${s.unitLabel}, lleva ${Money.spoken(s.amountCents)}')}.${widget.ownerAssigns && d.active ? (d.assignedUnit == null ? ' Sin unidad asignada.' : ' Unidad asignada: ${d.assignedUnit!.label}, ${d.assignedUnit!.route}.') : ''}',
      child: OwnerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  InitialsAvatar(name: d.name, size: 48, active: d.active),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.name, style: text.titleLarge?.copyWith(color: d.active ? null : muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text('@${d.login}', style: text.bodySmall?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusPill(label: status, tone: tone),
                ],
              ),
            ),
            if (d.active && s != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: LiveBand(
                  icon: AppIcons.bus,
                  title: s.unitLabel,
                  subtitle: '${s.route}, ${s.count} ${s.count == 1 ? 'pasajero' : 'pasajeros'}',
                  amount: Money.format(s.amountCents),
                  semanticLabel: 'Ver detalles del turno en ${s.unitLabel}. Lleva ${Money.spoken(s.amountCents)}.',
                  onTap: () => openShiftDetails(context, s),
                ),
              ),
            if (widget.ownerAssigns && d.active)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: AssignStrip(
                  label: 'Unidad asignada',
                  value: d.assignedUnit == null ? 'Sin unidad asignada' : '${d.assignedUnit!.label}, ${d.assignedUnit!.route}',
                  assigned: d.assignedUnit != null,
                  actionLabel: d.assignedUnit == null ? 'Asignar' : 'Cambiar',
                  onAction: () => openAssignUnitSheet(context, d),
                ),
              ),
            const SizedBox(height: 14),
            CardActionBar(
              actions: [
                if (d.active)
                  CardAction(
                    label: s == null ? 'Ubicación' : 'Dónde va',
                    icon: AppIcons.mapPin,
                    onTap: () => Navigator.of(context).push(UnitLocationPage.route(driver: d)),
                  )
                else
                  CardAction(label: 'Dar acceso', icon: AppIcons.key, loading: _busy, onTap: () => _setAccess(true)),
                CardAction(label: 'Editar', icon: AppIcons.pencil, onTap: () => _openForm(context, driver: d)),
              ],
              menu: [
                RowMenuItem(label: 'Cambiar PIN', icon: AppIcons.hash, onTap: () => _openForm(context, driver: d)),
                if (d.active) RowMenuItem(label: 'Quitar acceso', icon: AppIcons.lock, onTap: () => _setAccess(false)),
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
                  final taken = ref.read(driversProvider).valueOrNull?.items ?? const <DriverItem>[];
                  final wanted = v!.trim().toLowerCase();
                  return taken.any((d) => d.login.trim().toLowerCase() == wanted) ? 'Ya tienes un chofer con ese usuario. Elige otro.' : null;
                },
              ]),
            ),
          LabeledField(
            label: _editing ? 'PIN nuevo (opcional)' : 'PIN',
            helper: _editing ? 'Déjalo vacío para conservar el actual.' : '6 números, sin repetidos ni secuencias (como 123456).',
            icon: AppIcons.hash,
            controller: _pin,
            digitsOnly: true,
            obscure: true,
            maxLength: 6,
            textInputAction: TextInputAction.done,
            validator: _editing ? Validators.optional(Validators.newPin()) : Validators.newPin(),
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
