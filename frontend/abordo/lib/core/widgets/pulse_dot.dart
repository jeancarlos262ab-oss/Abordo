import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/looping_animation.dart';

/// Punto "en vivo" con un halo que se expande.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, this.color, this.size = 12});
  final Color? color;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin<PulseDot>, LoopingAnimation<PulseDot> {
  @override
  Duration get loopPeriod => const Duration(milliseconds: 1600);

  AnimationController get _c => loop;

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final color = widget.color ?? AppColors.rose;
    return ExcludeSemantics(
      child: SizedBox(
        width: s * 2.4,
        height: s * 2.4,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + s * 1.4 * _c.value,
                height: s + s * 1.4 * _c.value,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color.withOpacity(.45 * (1 - _c.value))),
              ),
              Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}
