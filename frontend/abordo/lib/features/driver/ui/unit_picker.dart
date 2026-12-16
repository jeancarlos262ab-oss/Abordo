import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/ajolote_pattern.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart' show SectionLabel;
import '../../../core/widgets/bus_image.dart';
import '../../../core/widgets/fade_slide_in.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/ticket_card.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/driver_models.dart';
import '../state/driver_providers.dart';
import '../../../core/theme/app_icons.dart';

/// Elegir unidad = empezar turno. Una tarjeta por unidad y una confirmación.
class UnitPicker extends ConsumerStatefulWidget {
  const UnitPicker({super.key});

  @override
  ConsumerState<UnitPicker> createState() => _UnitPickerState();
}

class _UnitPickerState extends ConsumerState<UnitPicker> {
  bool _busy = false;

  Future<void> _start(ShiftUnit unit) async {
    final ok = await confirm(
      context,
      title: '¿Empezar turno?',
      message: '${unit.label}\n${unit.route}\nPasaje ${Money.format(unit.fareCents)}',
      confirmLabel: 'Sí, empezar',
      icon: AppIcons.playCircle,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(shiftProvider.notifier).start(unit.id);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Si el dueño asigna las unidades, el chofer no escoge: ve su unidad y el botón de empezar.
    // Si no, escoge de la lista como siempre.
    return AsyncValueView<DriverAssignment>(
      value: ref.watch(driverAssignmentProvider),
      onRetry: () => ref.invalidate(driverAssignmentProvider),
      data: (a) => a.ownerAssigns ? _assigned(context, a) : _choice(context),
    );
  }

  /// El dueño asignó la unidad: resumen de sus datos y un solo botón centrado para empezar el turno.
  Widget _assigned(BuildContext context, DriverAssignment a) {
    final unit = a.unit;
    if (unit == null) {
      return const MessageView(
        face: AjoloteVariant.chofer,
        icon: AppIcons.busOutlined,
        message: 'Cuando te asigne una unidad, aparecerá aquí para que empieces tu turno.',
      );
    }
    return _AssignedUnit(unit: unit, busy: _busy, onStart: () => _start(unit));
  }

  /// El chofer escoge su unidad.
  Widget _choice(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final units = ref.watch(driverUnitsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Tus unidades'),
        AsyncValueView<List<ShiftUnit>>(
          value: units,
          onRetry: () => ref.invalidate(driverUnitsProvider),
          data: (list) => list.isEmpty
              ? const MessageView(face: AjoloteVariant.chofer, icon: AppIcons.busOutlined, message: 'Tu dueño todavía no registra unidades. Avísale para que las agregue.')
              : Column(
                  children: [
                    for (var i = 0; i < list.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: FadeSlideIn(
                          delay: Duration(milliseconds: 60 * i.clamp(0, 6)),
                          child: _UnitTicket(unit: list[i], onTap: _busy ? () {} : () => _start(list[i])),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Unidad asignada por el dueño: resumen de sus datos (nombre, ruta y pasaje) y el botón de empezar, centrado.
class _AssignedUnit extends StatelessWidget {
  const _AssignedUnit({required this.unit, required this.busy, required this.onStart});
  final ShiftUnit unit;
  final bool busy;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FadeSlideIn(
          child: Semantics(
            container: true,
            label: '${unit.label}, ruta ${unit.route}, pasaje ${Money.spoken(unit.fareCents)}.',
            excludeSemantics: true,
            child: TicketCard(
              compact: true,
              top: Row(
                children: [
                  Container(
                    width: 84,
                    height: 72,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(Dimens.rMd)),
                    child: const FittedBox(fit: BoxFit.contain, child: BusImage(width: 150)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(unit.label, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800), maxLines: 2, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(AppIcons.path, size: 15, color: p.muted),
                            const SizedBox(width: 5),
                            Expanded(child: Text(unit.route, style: text.bodyMedium?.copyWith(color: p.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              bottom: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PASAJE', style: text.labelSmall?.copyWith(color: p.muted)),
                      Text(Money.format(unit.fareCents), style: tabular(text.headlineSmall)),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: AppButton(label: 'Empezar turno', icon: AppIcons.playCircle, loading: busy, onPressed: busy ? null : onStart)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Unidad como boleto en barra: a la izquierda el bus en un recuadro, el nombre y la ruta;
/// a la derecha el precio y, separado por una línea punteada con muescas, el talón blanco con el botón de play.
class _UnitTicket extends StatelessWidget {
  const _UnitTicket({required this.unit, required this.onTap});
  final ShiftUnit unit;
  final VoidCallback onTap;

  static const _stubW = 92.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Botón de play: círculo tinta con icono blanco en claro; rosa con icono tinta en oscuro.
    final playBg = dark ? AppColors.rose : AppColors.ink;
    final playIcon = dark ? AppColors.ink : Colors.white;
    const clipper = _TicketClipper(stubWidth: _stubW);

    return Semantics(
      button: true,
      label: '${unit.label}, ${unit.route}, pasaje ${Money.spoken(unit.fareCents)}. Toca para empezar el turno.',
      excludeSemantics: true,
      child: CustomPaint(
        foregroundPainter: _TicketBorderPainter(clipper: clipper, color: p.text.withOpacity(dark ? .16 : .12)),
        child: ClipPath(
          clipper: clipper,
          child: Material(
            color: p.card,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onTap();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 116),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Cuerpo del boleto.
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
                          child: Row(
                            children: [
                              // Bus en un recuadro suave.
                              Container(
                                width: 68,
                                height: 68,
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(Dimens.rMd)),
                                child: const FittedBox(fit: BoxFit.contain, child: BusImage(width: 150)),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(unit.label, style: text.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Icon(AppIcons.path, size: 15, color: p.muted),
                                        const SizedBox(width: 5),
                                        Expanded(child: Text(unit.route, style: text.bodyMedium?.copyWith(color: p.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              // Pasaje a la derecha, con su etiqueta.
                              const SizedBox(width: 8),
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('PASAJE', style: text.labelSmall?.copyWith(color: p.muted)),
                                  Text(Money.format(unit.fareCents), style: tabular(text.titleLarge)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Talón blanco con la acción.
                      SizedBox(
                        width: _stubW,
                        child: Stack(
                          children: [
                            Positioned(
                              left: 0,
                              top: 14,
                              bottom: 14,
                              width: 2,
                              child: CustomPaint(painter: _VDashPainter(p.text.withOpacity(.25))),
                            ),
                            Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(color: playBg, shape: BoxShape.circle),
                                    child: Icon(AppIcons.play, size: 26, color: playIcon),
                                  ),
                                  const SizedBox(height: 6),
                                  Text('Empezar', style: text.labelSmall?.copyWith(fontWeight: FontWeight.w800)),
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
            ),
          ),
        ),
      ),
    );
  }
}

/// Contorno del boleto: rectángulo redondeado con dos muescas semicirculares (arriba y abajo) sobre la línea del talón.
Path _ticketPath(Size size, double stubWidth) {
  const n = 10.0;
  final x = size.width - stubWidth;
  final shape = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Dimens.rLg)));
  final holes = Path()
    ..addOval(Rect.fromCircle(center: Offset(x, 0), radius: n))
    ..addOval(Rect.fromCircle(center: Offset(x, size.height), radius: n));
  return Path.combine(PathOperation.difference, shape, holes);
}

class _TicketClipper extends CustomClipper<Path> {
  const _TicketClipper({required this.stubWidth});
  final double stubWidth;

  @override
  Path getClip(Size size) => _ticketPath(size, stubWidth);

  @override
  bool shouldReclip(_TicketClipper old) => old.stubWidth != stubWidth;
}

/// Línea fina que sigue el contorno recortado (con las muescas), para que el boleto no se pierda con el fondo.
class _TicketBorderPainter extends CustomPainter {
  const _TicketBorderPainter({required this.clipper, required this.color});
  final _TicketClipper clipper;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      clipper.getClip(size),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_TicketBorderPainter old) => old.color != color || old.clipper.stubWidth != clipper.stubWidth;
}

/// Línea vertical punteada que separa el talón.
class _VDashPainter extends CustomPainter {
  const _VDashPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var y = 0.0; y < size.height; y += 10) {
      canvas.drawLine(Offset(1, y), Offset(1, (y + 5).clamp(0, size.height)), paint);
    }
  }

  @override
  bool shouldRepaint(_VDashPainter old) => old.color != color;
}
