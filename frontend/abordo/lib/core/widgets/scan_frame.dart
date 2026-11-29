import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/motion.dart';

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
    this.color = AppColors.rose,
  });
  final Widget? child;
  final double? size;
  final bool scanning;

  /// Código leído: el visor se encoge un poco y el barrido desaparece.
  final bool locked;
  final Color color;

  @override
  State<ScanFrame> createState() => _ScanFrameState();
}

class _ScanFrameState extends State<ScanFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  bool get _running => widget.scanning && !widget.locked;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(ScanFrame old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (!_running || reduceMotion(context)) {
      _c.stop();
      _c.value = .5;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = AnimatedScale(
      scale: widget.locked ? .9 : 1,
      duration: const Duration(milliseconds: 240),
      curve: widget.locked ? Curves.easeOutBack : Curves.easeOut,
      child: CustomPaint(
        foregroundPainter: _FramePainter(_c, _running && !reduceMotion(context), widget.color),
        child: Padding(padding: const EdgeInsets.all(14), child: widget.child),
      ),
    );
    return widget.size == null ? frame : SizedBox(width: widget.size, height: widget.size, child: frame);
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.t, this.scanning, this.color) : super(repaint: t);
  final AnimationController t;
  final bool scanning;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const len = 38.0;
    const r = 18.0;
    const inset = 3.0;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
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
      final y = 16 + (size.height - 32) * Curves.easeInOut.transform(t.value);
      canvas.drawRect(Rect.fromLTWH(18, y - 1, size.width - 36, 2), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.scanning != scanning || old.color != color;
}
