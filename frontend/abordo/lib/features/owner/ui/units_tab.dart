import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tones.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/submit_mixin.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'assign_widgets.dart';
import 'live_labels.dart';
import 'owner_widgets.dart';
import 'route_access.dart';
import 'shift_details.dart';
import 'unit_location_page.dart';
import 'unit_qr_page.dart';

Future<void> _openForm(BuildContext context, {OwnerUnit? unit}) => showFormSheet<void>(
      context,
      title: unit == null ? 'Nueva unidad' : 'Editar unidad',
      builder: (_) => _UnitForm(unit: unit),
    );

class UnitsTab extends ConsumerWidget {
  const UnitsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // En vivo: qué unidades ya llevan chofer manejando y cobrando (se actualiza solo cada pocos segundos).
    final live = ref.watch(liveProvider).valueOrNull ?? LiveBoard.empty;
    final ownerAssigns = ref.watch(settingsProvider).valueOrNull?.ownerAssigns ?? false;
    final routesAsync = ref.watch(ownerRoutesProvider);
    final routes = routesAsync.valueOrNull ?? const <RouteInfo>[];
    final filter = ref.watch(unitsFilterProvider);
    final paged = ref.watch(unitsProvider);
    final state = paged.valueOrNull;
    bool busy(OwnerUnit u) => u.active && live.byUnit(u.id) != null;
    bool free(OwnerUnit u) => u.active && live.byUnit(u.id) == null;
    // Las cifras salen del servidor (toda la lista), no solo de las páginas ya cargadas.
    final total = state?.total ?? 0;
    final on = state?.activeCount ?? 0;
    final running = live.shifts.length.clamp(0, on).toInt();
    final off = (total - on).clamp(0, total).toInt();
    return OwnerList<OwnerUnit>(
      boxed: false,
      hasMore: state?.hasMore ?? false,
      loadingMore: state?.loadingMore ?? false,
      loadMoreFailed: state?.loadMoreFailed ?? false,
      onLoadMore: () => ref.read(unitsProvider.notifier).loadMore(),
      filterBar: (ctx, all) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OwnerFilterChips(
            selected: filter,
            onSelected: (f) => ref.read(unitsFilterProvider.notifier).state = f,
            total: total,
            busy: running,
            free: on - running,
          ),
          if (off > 0)
            Padding(
              padding: const EdgeInsets.only(top: 10, left: 2),
              child: Text(
                off == 1 ? '1 unidad apagada: no está cobrando.' : '$off unidades apagadas: no están cobrando.',
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: ctx.palette.muted),
              ),
            ),
        ],
      ),
      keep: (u) => filter == OwnerFilter.all || (filter == OwnerFilter.busy ? busy(u) : free(u)),
      filteredEmptyMessage: filter == OwnerFilter.busy ? 'Ninguna unidad va en ruta ahora.' : 'No hay unidades libres ahora.',
      value: paged.whenData((s) => s.items),
      onRefresh: () async {
        ref.invalidate(unitsProvider);
        await ref.read(unitsProvider.future);
      },
      emptyIcon: AppIcons.busOutlined,
      emptyMessage: 'Aún no tienes unidades. Agrega la primera para generar su código QR.',
      addLabel: 'Agregar unidad',
      onAdd: () => _openForm(context),
      header: (ctx, items) {
        final loaded = routesAsync.hasValue;
        final n = routes.length;
        final summary = [
          if (loaded) (n == 0 ? 'Aún no trazas ninguna ruta' : '$n ${n == 1 ? 'ruta' : 'rutas'}'),
          ownerAssigns ? 'Tú asignas la unidad' : 'El chofer escoge la unidad',
        ].join(', ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 6),
            // Lo que se configura una vez (rutas y quién escoge la unidad) va cerrado en una sola fila:
            // lo primero que se ve al entrar son las unidades. Si aún no hay rutas, se abre solo.
            SetupPanel(
              icon: AppIcons.path,
              title: 'Rutas y asignación',
              summary: summary,
              openByDefault: loaded && n == 0,
              child: const _SetupContent(),
            ),
          ],
        );
      },
      itemBuilder: (ctx, u) => _UnitCard(unit: u, shift: live.byUnit(u.id), ownerAssigns: ownerAssigns),
    );
  }
}

/// Lo que hay dentro del bloque "Rutas y asignación": las rutas del dueño y quién escoge la unidad.
class _SetupContent extends StatelessWidget {
  const _SetupContent();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _RoutesBlock(),
        const SizedBox(height: 14),
        Container(height: .8, color: context.hairline),
        const SizedBox(height: 14),
        const AssignmentModeCard(bare: true),
      ],
    );
  }
}

/// Las rutas del dueño en una lista horizontal de fichas: cada una con su inicio, paradas y fin.
/// Aquí se crean y se editan.
class _RoutesBlock extends ConsumerWidget {
  const _RoutesBlock();

  Future<void> _edit(BuildContext context, WidgetRef ref, [RouteInfo? route]) async {
    await openRouteEditor(context, ref, route: route);
    ref.invalidate(ownerRoutesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final routes = ref.watch(ownerRoutesProvider).valueOrNull ?? const <RouteInfo>[];
    final onInk = context.inkColor;
    final onInkSoft = context.inkAt(.7);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Mis rutas', style: text.titleSmall?.copyWith(color: onInk)),
            if (routes.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                decoration: BoxDecoration(color: context.inkAt(.1), borderRadius: BorderRadius.circular(99)),
                child: Text('${routes.length}', style: text.labelMedium?.copyWith(color: onInk)),
              ),
            ],
            const Spacer(),
            PillButton(label: 'Nueva ruta', icon: AppIcons.plus, filled: true, dense: true, onPressed: () => _edit(context, ref)),
          ],
        ),
        const SizedBox(height: 6),
        if (routes.isEmpty)
          Text('Marca en el mapa el inicio, las paradas y el fin de tu ruta. Así los pasajeros la ven.', style: text.bodySmall?.copyWith(color: onInkSoft))
        else ...[
          Text('Toca una ruta para ver o cambiar sus paradas.', style: text.bodySmall?.copyWith(color: onInkSoft)),
          const SizedBox(height: 10),
          SizedBox(
            height: 58,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: routes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final r = routes[i];
                final pts = '${r.stops.length} ${r.stops.length == 1 ? 'punto' : 'puntos'}';
                final uds = '${r.units} ${r.units == 1 ? 'unidad' : 'unidades'}';
                return Semantics(
                  button: true,
                  label: '${r.name}, $pts, $uds. Toca para ver o cambiar sus paradas.',
                  excludeSemantics: true,
                  child: Material(
                    color: context.inkAt(.07),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dimens.rMd), side: BorderSide(color: context.inkAt(.32), width: 1)),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _edit(context, ref, r),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 130, maxWidth: 200),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(r.name, style: text.titleSmall?.copyWith(color: onInk), maxLines: 1, overflow: TextOverflow.ellipsis),
                                    const SizedBox(height: 2),
                                    Text('$pts, $uds', style: text.bodySmall?.copyWith(color: onInkSoft), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(AppIcons.caretRight, size: 16, color: onInkSoft),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

/// Una unidad: nombre y estado arriba; ruta, pasaje y código debajo; si va en ruta, una franja oscura con el chofer
/// y lo que lleva cobrado (al tocarla se abren los detalles del turno); y al pie las acciones con su nombre escrito.
/// Si el dueño asigna, entre las dos va el chofer asignado.
class _UnitCard extends StatelessWidget {
  const _UnitCard({required this.unit, this.shift, this.ownerAssigns = false});
  final OwnerUnit unit;

  /// El dueño asigna las unidades: se muestra el chofer asignado y el botón para asignar o cambiar.
  final bool ownerAssigns;

  /// Turno abierto de esta unidad (null: nadie la está manejando ahora).
  final LiveShift? shift;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final s = shift;

    final PillTone tone;
    final String status;
    if (!unit.active) {
      tone = PillTone.off;
      status = 'Apagada';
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
      status = 'En ruta';
    }

    return Semantics(
      container: true,
      label: '${unit.label}, ${unit.route}, pasaje de ${Money.spoken(unit.fareCents)}, ${!unit.active ? 'apagada' : (s == null ? 'libre' : 'en ruta con ${s.driverName}, lleva ${Money.spoken(s.amountCents)}')}',
      child: OwnerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          unit.label,
                          style: text.titleLarge?.copyWith(color: unit.active ? null : muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusPill(label: status, tone: tone),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(AppIcons.path, size: 15, color: muted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${unit.route}, pasaje ${Money.format(unit.fareCents)}',
                          style: text.bodySmall?.copyWith(color: muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(AppIcons.qr, size: 15, color: muted),
                      const SizedBox(width: 6),
                      Text('Código', style: text.bodySmall?.copyWith(color: muted)),
                      const SizedBox(width: 6),
                      Text(unit.spacedCode, style: tabular(text.bodySmall?.copyWith(color: context.inkColor, letterSpacing: 1.2, fontWeight: FontWeight.w700))),
                    ],
                  ),
                ],
              ),
            ),
            if (unit.active && s != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: LiveBand(
                  avatarName: s.driverName,
                  title: s.driverName,
                  subtitle: s.lastPaidAt == null
                      ? 'Sin cobros todavía'
                      : '${s.count} ${s.count == 1 ? 'pasajero' : 'pasajeros'}, último ${liveAgo(s.lastPaidAt!).toLowerCase()}',
                  amount: Money.format(s.amountCents),
                  semanticLabel: 'Ver detalles del turno de ${s.driverName}. Lleva ${Money.spoken(s.amountCents)}.',
                  onTap: () => openShiftDetails(context, s),
                ),
              ),
            if (ownerAssigns && unit.active)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                child: AssignStrip(
                  label: 'Chofer asignado',
                  icon: AppIcons.user,
                  value: unit.assignedDriver == null ? 'Sin chofer asignado' : 'Asignada a ${unit.assignedDriver!.name}',
                  assigned: unit.assignedDriver != null,
                  actionLabel: unit.assignedDriver == null ? 'Asignar' : 'Cambiar',
                  onAction: () => openAssignDriverSheet(context, unit),
                ),
              ),
            const SizedBox(height: 14),
            CardActionBar(
              actions: [
                CardAction(label: 'Ubicación', icon: AppIcons.mapPin, onTap: () => Navigator.of(context).push(UnitLocationPage.route(unit: unit))),
                CardAction(label: 'Código QR', icon: AppIcons.qr, onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => UnitQrPage(unit: unit)))),
                CardAction(label: 'Editar', icon: AppIcons.pencil, onTap: () => _openForm(context, unit: unit)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _UnitForm extends ConsumerStatefulWidget {
  const _UnitForm({this.unit});
  final OwnerUnit? unit;

  @override
  ConsumerState<_UnitForm> createState() => _UnitFormState();
}

class _UnitFormState extends ConsumerState<_UnitForm> with SubmitMixin<_UnitForm> {
  late final _label = TextEditingController(text: widget.unit?.label);
  late final _route = TextEditingController(text: widget.unit?.routeId == null ? widget.unit?.route : null);

  // Ruta: una del mapa (`_routeId`) o escrita a mano (`_manual`).
  static const _kManual = -1;
  static const _kNew = -2;
  late int? _routeId = widget.unit?.routeId;
  late bool _manual = widget.unit != null && widget.unit!.routeId == null;
  late final _fare = TextEditingController(text: widget.unit == null ? '12' : (widget.unit!.fareCents / 100).toStringAsFixed(widget.unit!.fareCents % 100 == 0 ? 0 : 2));
  late bool _active = widget.unit?.active ?? true;

  @override
  void dispose() {
    _label.dispose();
    _route.dispose();
    _fare.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final repo = ref.read(ownerRepositoryProvider);
    final fare = Money.parseToCents(_fare.text)!;
    final ok = await submit(() async {
      final u = widget.unit;
      final route = _manual ? _route.text.trim() : null;
      final routeId = _manual ? null : _routeId;
      if (u == null) {
        await repo.createUnit(label: _label.text.trim(), route: route, routeId: routeId, fareCents: fare);
      } else {
        await repo.updateUnit(u.id, label: _label.text.trim(), route: route, routeId: routeId, clearRoute: _manual && u.routeId != null, fareCents: fare, active: _active);
      }
    });
    if (ok && mounted) {
      ref.invalidate(unitsProvider);
      Navigator.of(context).pop();
    }
  }

  Future<void> _pickRoute(int? v) async {
    if (v == _kNew) {
      final saved = await openRouteEditor(context, ref);
      if (saved != null && mounted) setState(() {
            _routeId = saved.dbId;
            _manual = false;
          });
    } else if (v == _kManual) {
      setState(() {
        _manual = true;
        _routeId = null;
      });
    } else {
      setState(() {
        _manual = false;
        _routeId = v;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final routes = ref.watch(ownerRoutesProvider).valueOrNull ?? const <RouteInfo>[];
    final known = routes.any((r) => r.dbId == _routeId);
    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(label: 'Nombre de la unidad', hint: 'Unidad 14', icon: AppIcons.bus, controller: _label, validator: Validators.notEmpty('el nombre')),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: DropdownButtonFormField<int>(
              value: _manual ? _kManual : (known ? _routeId : null),
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Ruta', prefixIcon: Icon(AppIcons.path)),
              hint: const Text('Elige una ruta'),
              items: [
                for (final r in routes)
                  if (r.dbId != null) DropdownMenuItem(value: r.dbId, child: Text(r.name, overflow: TextOverflow.ellipsis)),
                const DropdownMenuItem(value: _kNew, child: Text('＋ Trazar ruta nueva en el mapa')),
                const DropdownMenuItem(value: _kManual, child: Text('Escribir el nombre a mano')),
              ],
              onChanged: _pickRoute,
              validator: (v) => (!_manual && !known) ? 'Elige una ruta' : null,
            ),
          ),
          if (_manual) LabeledField(label: 'Nombre de la ruta', hint: 'Ruta 52', icon: AppIcons.path, controller: _route, validator: Validators.notEmpty('la ruta')),
          LabeledField(
            label: 'Precio del pasaje (pesos)',
            icon: AppIcons.dollar,
            controller: _fare,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            validator: Validators.money('El precio'),
          ),
          if (widget.unit != null) ...[
            AppCard(
              shadow: false,
              onTap: () => setState(() => _active = !_active),
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Cobrando con CoDi', style: Theme.of(context).textTheme.titleMedium),
                        Text('Apágala si la unidad no está en servicio.', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.palette.muted)),
                      ],
                    ),
                  ),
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
