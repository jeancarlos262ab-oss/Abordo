import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/bus_image.dart';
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
      message: '${unit.label} · ${unit.route}\nPasaje ${Money.format(unit.fareCents)}',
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
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final units = ref.watch(driverUnitsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('¿En qué unidad vas hoy?', style: text.headlineMedium),
        const SizedBox(height: 6),
        Text('Toca tu unidad para empezar el turno.', style: text.bodyLarge?.copyWith(color: p.muted)),
        const SizedBox(height: 18),
        AsyncValueView<List<ShiftUnit>>(
          value: units,
          onRetry: () => ref.invalidate(driverUnitsProvider),
          data: (list) => list.isEmpty
              ? const MessageView(icon: AppIcons.busOutlined, message: 'Tu dueño todavía no registra unidades. Avísale para que las agregue.')
              : Column(
                  children: [
                    for (final u in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _UnitTicket(unit: u, onTap: _busy ? () {} : () => _start(u)),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Unidad como boleto compacto de dos columnas: datos y EMPEZAR a la izquierda, el bus a la derecha,
/// separados por una línea vertical punteada con muescas.
class _UnitTicket extends StatelessWidget {
  const _UnitTicket({required this.unit, required this.onTap});
  final ShiftUnit unit;
  final VoidCallback onTap;

  static const _busW = 88.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    return Semantics(
      button: true,
      label: '${unit.label}, ${unit.route}, pasaje ${Money.spoken(unit.fareCents)}. Toca para empezar el turno.',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: ClipPath(
          clipper: const _SplitClipper(rightWidth: _busW),
          child: Container(
            color: p.card,
            child: Stack(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
                        child: LayoutBuilder(
                          builder: (context, box) => IntrinsicHeight(
                            child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Texto: título arriba, ruta y precio abajo. Ocupa solo lo que mide (máx. 60 %).
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
                              child: IntrinsicWidth(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(unit.label, style: text.titleLarge, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 2),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(AppIcons.path, size: 16, color: p.muted),
                                      const SizedBox(width: 5),
                                      Flexible(child: Text(unit.route, style: text.bodyMedium?.copyWith(color: p.muted), overflow: TextOverflow.ellipsis)),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(Money.format(unit.fareCents), style: tabular(text.titleLarge)),
                                ],
                              ),
                              ),
                            ),
                            // Bus chico: nunca más alto que el bloque de título, ruta y precio; centrado en el espacio libre.
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 8),
                                      child: FittedBox(fit: BoxFit.contain, child: BusImage(width: 150)),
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
                    const SizedBox(width: _busW),
                  ],
                ),
                Positioned(
                  right: _busW,
                  top: 14,
                  bottom: 14,
                  child: SizedBox(width: 2, child: CustomPaint(painter: _VDashPainter(p.text.withOpacity(.25)))),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: _busW,
                  child: Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
                      child: const Icon(AppIcons.play, size: 30, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tarjeta redondeada con dos muescas semicirculares (arriba y abajo) sobre la línea que separa las columnas.
class _SplitClipper extends CustomClipper<Path> {
  const _SplitClipper({required this.rightWidth});
  final double rightWidth;

  @override
  Path getClip(Size size) {
    const n = 10.0;
    final x = size.width - rightWidth + 1;
    final shape = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(Dimens.rLg)));
    final holes = Path()
      ..addOval(Rect.fromCircle(center: Offset(x, 0), radius: n))
      ..addOval(Rect.fromCircle(center: Offset(x, size.height), radius: n));
    return Path.combine(PathOperation.difference, shape, holes);
  }

  @override
  bool shouldReclip(_SplitClipper old) => old.rightWidth != rightWidth;
}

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
