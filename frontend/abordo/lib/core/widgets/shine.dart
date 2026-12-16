import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/dark_background.dart';
import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/looping_animation.dart';

/// Brillo diagonal que cruza a su [child] cada pocos segundos para llamar la atención
/// (el "shine" de los botones de primera vez). Recorta el brillo con [radius] (o en óvalo con
/// [circle]), así que pásale la misma forma que tenga el hijo. Con "Reducir movimiento" no anima nada.
class ShineSweep extends StatefulWidget {
  const ShineSweep({
    super.key,
    required this.child,
    this.radius = 99,
    this.circle = false,
    this.active = .3,
    this.period = const Duration(milliseconds: 3600),
    this.color,
    this.opacity = .5,
  });

  final Widget child;
  final double radius;

  /// Recorta en óvalo en vez de rectángulo redondeado (botones circulares).
  final bool circle;

  /// Fracción del ciclo que dura el barrido; el resto es pausa.
  final double active;

  /// Tiempo entre un brillo y el siguiente (el barrido en sí dura cerca de un tercio).
  final Duration period;
  final Color? color;
  final double opacity;

  @override
  State<ShineSweep> createState() => _ShineSweepState();
}

class _ShineSweepState extends State<ShineSweep> with SingleTickerProviderStateMixin<ShineSweep>, LoopingAnimation<ShineSweep> {
  @override
  Duration get loopPeriod => widget.period;

  @override
  Widget build(BuildContext context) {
    if (!looping) return widget.child;
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: _Clip(
                circle: widget.circle,
                radius: widget.radius,
                child: RepaintBoundary(
                  child: CustomPaint(painter: _ShinePainter(loop, widget.color ?? (darkBackground.value ? Colors.white : const Color(0xFFFFE3EE)), widget.opacity, widget.active)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Clip extends StatelessWidget {
  const _Clip({required this.circle, required this.radius, required this.child});
  final bool circle;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      circle ? ClipOval(child: child) : ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
}

class _ShinePainter extends CustomPainter {
  _ShinePainter(this.anim, this.color, this.opacity, this.active) : super(repaint: anim);
  final Animation<double> anim;
  final Color color;
  final double opacity;
  final double active; // el barrido ocupa el primer tramo del ciclo; el resto es pausa

  static const _slant = .45;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    if (t > active || size.isEmpty) return;
    final p = Curves.easeInOut.transform(t / active);
    final band = (size.width * .24).clamp(56.0, 120.0).toDouble();
    final x = -band + (size.width + band + size.height * _slant) * p;
    final rect = Rect.fromLTWH(0, 0, band, size.height);
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [color.withOpacity(0), color.withOpacity(opacity), color.withOpacity(0)],
      ).createShader(rect);
    canvas.save();
    canvas.translate(x, 0);
    canvas.skew(-_slant, 0);
    canvas.drawRect(rect, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShinePainter old) => old.color != color || old.opacity != opacity || old.active != active;
}

/// Tarjeta negra con botón rosa y brillo, para las acciones de "primera vez"
/// (p. ej. "Vincula tu cuenta"). Toda la tarjeta se puede tocar.
class CallToActionCard extends StatelessWidget {
  const CallToActionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
    this.icon = AppIcons.bank,
  });

  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Dimens.rLg),
      side: dark ? BorderSide(color: AppColors.rose.withOpacity(.55), width: 1.2) : BorderSide.none,
    );

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      onTap: onTap,
      child: ShineSweep(
        radius: Dimens.rLg,
        child: Material(
          color: AppColors.ink,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.lightImpact();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.rose),
                        child: Icon(icon, size: 24, color: AppColors.ink),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: text.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 2),
                            Text(subtitle, style: text.bodyMedium?.copyWith(color: Colors.white.withOpacity(.75))),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    height: 46,
                    decoration: BoxDecoration(color: AppColors.rose, borderRadius: BorderRadius.all(Radius.circular(99))),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(actionLabel, style: text.labelLarge?.copyWith(color: AppColors.ink), overflow: TextOverflow.ellipsis),
                        ),
                        const SizedBox(width: 6),
                        const Icon(AppIcons.caretRight, size: 18, color: AppColors.ink),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
