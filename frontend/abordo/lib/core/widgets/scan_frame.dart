import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/looping_animation.dart';

/// Esquinas redondeadas tipo visor + barrido de escaneo animado. Enmarca un QR (o la cámara).
///
/// El barrido es una línea delgada y sólida que sube y baja. Con [locked] el visor "se cierra" un poco
/// sobre el código y el barrido se detiene (código leído).
class ScanFrame extends StatefulWidget {
  const ScanFrame({
    super.key,
    this.child,
    this.size,
    this.scanning = true,
    this.locked = false,
    this.color,
    this.rounded = false,
  });
  final Widget? child;
  final double? size;
  final bool scanning;

  /// Código leído: el visor se encoge un poco y el barrido desaparece.
  final bool locked;
  final Color? color;

  /// Esquinas redondeadas. Por defecto no: esquinas en ángulo recto y el barrido ocupa todo el ancho.
  final bool rounded;

  @override
  State<ScanFrame> createState() => _ScanFrameState();
}

class _ScanFrameState extends State<ScanFrame> with SingleTickerProviderStateMixin<ScanFrame>, LoopingAnimation<ScanFrame> {
  @override
  Duration get loopPeriod => const Duration(milliseconds: 2200);
  @override
  bool get loopReverse => true;
  @override
  bool get loopEnabled => widget.scanning && !widget.locked;
  @override
  double get loopRestValue => .5;

  @override
  Widget build(BuildContext context) {
    final frame = AnimatedScale(
      scale: widget.locked ? .9 : 1,
      duration: const Duration(milliseconds: 240),
      curve: widget.locked ? Curves.easeOutBack : Curves.easeOut,
      child: CustomPaint(
        foregroundPainter: _FramePainter(loop, looping, widget.color ?? AppColors.rose, widget.rounded),
        child: Padding(padding: const EdgeInsets.all(14), child: widget.child),
      ),
    );
    return widget.size == null ? frame : SizedBox(width: widget.size, height: widget.size, child: frame);
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.t, this.scanning, this.color, this.rounded) : super(repaint: t);
  final AnimationController t;
  final bool scanning;
  final Color color;
  final bool rounded;

  @override
  void paint(Canvas canvas, Size size) {
    const len = 38.0;
    final r = rounded ? 18.0 : 0.0;
    const inset = 3.0;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = rounded ? StrokeCap.round : StrokeCap.butt
      ..strokeJoin = rounded ? StrokeJoin.round : StrokeJoin.miter;
    final w = size.width - inset;
    final h = size.height - inset;

    // Una esquina redondeada: sale del vértice (x, y) hacia dx/dy.
    Path corner(double x, double y, double dx, double dy) => Path()
      ..moveTo(x, y + dy * len)
      ..lineTo(x, y + dy * r)
      ..quadraticBezierTo(x, y, x + dx * r, y)
      ..lineTo(x + dx * len, y);
    canvas
      ..drawPath(corner(inset, inset, 1, 1), p)
      ..drawPath(corner(w, inset, -1, 1), p)
      ..drawPath(corner(inset, h, 1, -1), p)
      ..drawPath(corner(w, h, -1, -1), p);

    if (scanning) {
      // Línea delgada, sólida y sin degradado ni brillo.
      if (rounded) {
        final y = 16 + (size.height - 32) * Curves.easeInOut.transform(t.value);
        canvas.drawRect(Rect.fromLTWH(18, y - 1, size.width - 36, 2), Paint()..color = color);
      } else {
        // Cuadro recto: la línea cruza todo el ancho, de borde a borde.
        final y = (size.height - 2) * Curves.easeInOut.transform(t.value);
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, 2), Paint()..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.scanning != scanning || old.color != color || old.rounded != rounded;
}
