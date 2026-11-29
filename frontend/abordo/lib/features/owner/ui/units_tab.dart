import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/services/qr_pdf.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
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
import 'live_board.dart';
import 'owner_widgets.dart';
import 'route_access.dart';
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
    final filter = ref.watch(unitsFilterProvider);
    bool busy(OwnerUnit u) => u.active && live.byUnit(u.id) != null;
    bool free(OwnerUnit u) => u.active && live.byUnit(u.id) == null;
    return OwnerList<OwnerUnit>(
        filterBar: (ctx, all) => OwnerFilterChips(
          selected: filter,
          onSelected: (f) => ref.read(unitsFilterProvider.notifier).state = f,
          total: all.length,
          busy: all.where(busy).length,
          free: all.where(free).length,
        ),
        keep: (u) => filter == OwnerFilter.all || (filter == OwnerFilter.busy ? busy(u) : free(u)),
        filteredEmptyMessage: filter == OwnerFilter.busy ? 'Ninguna unidad va en ruta ahora.' : 'No hay unidades libres ahora.',
        value: ref.watch(unitsProvider),
        onRefresh: () async => ref.invalidate(unitsProvider),
        emptyIcon: AppIcons.busOutlined,
        emptyMessage: 'Aún no tienes unidades. Agrega la primera para generar su código QR.',
        addLabel: 'Agregar unidad',
        onAdd: () => _openForm(context),
        header: (ctx, items) {
          final on = items.where((u) => u.active).length;
          final off = items.length - on;
          final running = items.where((u) => u.active && live.byUnit(u.id) != null).length;
          final free = on - running;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OwnerListHeader(
                title: '${items.length} ${items.length == 1 ? 'unidad' : 'unidades'}',
                subtitle: [
                  running == 0 ? 'Ninguna en ruta' : (running == 1 ? '1 en ruta ahora' : '$running en ruta ahora'),
                  if (free > 0) '$free ${free == 1 ? 'libre' : 'libres'}',
                  if (off > 0) '$off ${off == 1 ? 'apagada' : 'apagadas'}',
                ].join(' · '),
              ),
              const SizedBox(height: 12),
              const AssignmentModeCard(),
              const SizedBox(height: 12),
              const _RoutesBlock(),
            ],
          );
        },
        itemBuilder: (ctx, u) => _UnitCard(unit: u, shift: live.byUnit(u.id), ownerAssigns: ownerAssigns),
      );
  }
}

/// Las rutas del dueño en el mapa: cada una con su inicio, paradas y fin. Aquí se crean y se editan.
class _RoutesBlock extends ConsumerWidget {
  const _RoutesBlock();

  Future<void> _edit(BuildContext context, WidgetRef ref, [RouteInfo? route]) async {
    await openRouteEditor(context, ref, route: route);
    ref.invalidate(ownerRoutesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final routes = ref.watch(ownerRoutesProvider).valueOrNull ?? const <RouteInfo>[];
    return AppCard(
      shadow: false,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Mis rutas', style: text.titleMedium),
          const SizedBox(height: 2),
          Text(
            routes.isEmpty ? 'Marca en el mapa el inicio, las paradas y el fin de tu ruta. Así los pasajeros la ven.' : 'Toca una para ver o cambiar sus paradas.',
            style: text.bodySmall?.copyWith(color: muted),
          ),
          for (final r in routes)
            InkWell(
              onTap: () => _edit(context, ref, r),
              borderRadius: BorderRadius.circular(Dimens.rMd),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Icon(AppIcons.path, size: 18, color: muted),
                    const SizedBox(width: 10),
                    Expanded(child: Text(r.name, style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text(
                      '${r.stops.length} ${r.stops.length == 1 ? 'punto' : 'puntos'} · ${r.units} ${r.units == 1 ? 'unidad' : 'unidades'}',
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                    const SizedBox(width: 4),
                    Icon(AppIcons.caretRight, size: 18, color: muted),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          AppButton(label: 'Trazar ruta en el mapa', icon: AppIcons.mapPin, kind: ButtonKind.secondary, onPressed: () => _edit(context, ref)),
        ],
      ),
    );
  }
}

/// Una unidad como fila abierta: el vehículo con su nombre y ruta, el QR con el número y el precio,
/// y cuatro acciones rápidas (imprimir, ver QR, editar y ver su ubicación). Todo directo sobre el fondo.
class _UnitCard extends StatefulWidget {
  const _UnitCard({required this.unit, this.shift, this.ownerAssigns = false});
  final OwnerUnit unit;

  /// El dueño asigna las unidades: se muestra el chofer asignado y el botón para asignar o cambiar.
  final bool ownerAssigns;

  /// Turno abierto de esta unidad (null: nadie la está manejando ahora).
  final LiveShift? shift;

  @override
  State<_UnitCard> createState() => _UnitCardState();
}

class _UnitCardState extends State<_UnitCard> {
  bool _printing = false;

  Future<void> _print() async {
    setState(() => _printing = true);
    try {
      await QrPdf.printOrSave(widget.unit);
    } catch (_) {
      if (mounted) showMessage(context, 'No pudimos preparar el PDF. Intenta de nuevo.', error: true);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    return Semantics(
      container: true,
      label: '${unit.label}, ${unit.route}, pasaje de ${Money.spoken(unit.fareCents)}, ${!unit.active ? 'apagada' : (widget.shift == null ? 'libre' : 'en ruta con ${widget.shift!.driverName}, lleva ${Money.spoken(widget.shift!.amountCents)}')}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StateTag(label: !unit.active ? 'Apagada' : (widget.shift == null ? 'Libre' : liveTagForUnit(widget.shift)), on: unit.active && widget.shift != null),
                      const SizedBox(height: 8),
                      Text(unit.label, style: text.headlineSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(AppIcons.path, size: 15, color: muted),
                          const SizedBox(width: 6),
                          Expanded(child: Text(unit.route, style: text.bodyMedium?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                      if (widget.shift != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Lleva ${Money.format(widget.shift!.amountCents)} · ${widget.shift!.count} ${widget.shift!.count == 1 ? 'pasajero' : 'pasajeros'}',
                          style: text.labelLarge,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Acciones rápidas en la esquina superior derecha, junto al estado.
                Align(
                  alignment: Alignment.topRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QuickAction(compact: true, icon: AppIcons.printer, label: 'Imprimir', semanticLabel: 'Imprimir QR en PDF', primary: true, loading: _printing, onTap: _print),
                      const SizedBox(width: 8),
                      QuickAction(
                        compact: true,
                        icon: AppIcons.qr,
                        label: 'Ver QR',
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => UnitQrPage(unit: unit))),
                      ),
                      const SizedBox(width: 8),
                      QuickAction(compact: true, icon: AppIcons.pencil, label: 'Editar', onTap: () => _openForm(context, unit: unit)),
                      const SizedBox(width: 8),
                      QuickAction(
                        compact: true,
                        icon: AppIcons.mapPin,
                        label: 'Ubicación',
                        semanticLabel: 'Ver dónde va ${unit.label} en el mapa',
                        onTap: () => Navigator.of(context).push(UnitLocationPage.route(unit: unit)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // El QR sí lleva fondo blanco: es lo que permite que la cámara lo lea.
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(color: Colors.white), // cuadrado, sin esquinas redondeadas
                  child: ExcludeSemantics(child: QrImageView(data: unit.qrContent, size: 84, backgroundColor: Colors.white, padding: EdgeInsets.zero)),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PASAJE', style: text.labelSmall?.copyWith(color: muted)),
                      Text(Money.format(unit.fareCents), style: tabular(text.headlineMedium)),
                      const SizedBox(height: 8),
                      Text('NÚMERO DE LA UNIDAD', style: text.labelSmall?.copyWith(color: muted)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(unit.spacedCode, style: tabular(text.titleLarge?.copyWith(fontSize: 20, letterSpacing: 2.5))),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (widget.ownerAssigns && unit.active) ...[
              const SizedBox(height: 16),
              AssignStrip(
                label: 'CHOFER ASIGNADO',
                icon: AppIcons.user,
                value: unit.assignedDriver?.name ?? 'Sin chofer asignado',
                assigned: unit.assignedDriver != null,
                actionLabel: unit.assignedDriver == null ? 'Asignar chofer' : 'Cambiar chofer',
                onAction: () => openAssignDriverSheet(context, unit),
              ),
            ],
            const SizedBox(height: 4),
            Text('Los pasajeros escanean el QR o escriben este número para pagar.', style: text.bodySmall?.copyWith(color: muted)),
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
