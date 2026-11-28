import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Comportamiento de scroll de toda la app:
///  * sin rebote (ni el de iOS ni el brillo de Android): al llegar al borde el contenido se queda quieto;
///  * un degradado en el borde por donde queda más contenido: si bajas, aparece arriba; si subes,
///    abajo; y desaparece cuando llegas al inicio o al final.
/// Se aplica una sola vez en el `MaterialApp` y vale para todos los scrolls (listas, pantallas, hojas
/// y listas horizontales).
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const ClampingScrollPhysics();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
      };

  /// Sin brillo ni estiramiento al llegar al borde: aquí se pone el degradado en su lugar.
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) =>
      ScrollEdgeFades(axis: axisDirectionToAxis(details.direction), reverse: details.direction == AxisDirection.up || details.direction == AxisDirection.left, child: child);
}

/// Pone un degradado en el inicio y/o el final del scroll de [child], según haya más contenido
/// por ver de ese lado. No intercepta toques.
class ScrollEdgeFades extends StatefulWidget {
  const ScrollEdgeFades({super.key, required this.child, required this.axis, this.reverse = false});
  final Widget child;
  final Axis axis;
  final bool reverse;

  @override
  State<ScrollEdgeFades> createState() => _ScrollEdgeFadesState();
}

class _ScrollEdgeFadesState extends State<ScrollEdgeFades> {
  /// Degradado suavizado: la opacidad baja con una curva que llega a cero con pendiente cero, así no
  /// se marca ninguna línea donde termina (un degradado lineal sí deja una "raya" visible).
  static const _steps = 12;
  static final List<double> _stops = [for (var i = 0; i <= _steps; i++) i / _steps];
  static List<Color> _colors(Color bg) => [
        for (var i = 0; i <= _steps; i++) bg.withOpacity(math.pow(1 - i / _steps, 2.4).toDouble() * .96),
      ];

  bool _before = false; // hay contenido antes (arriba / a la izquierda)
  bool _after = false; // hay contenido después (abajo / a la derecha)

  void _update(ScrollMetrics m) {
    if (m.axis != widget.axis) return;
    final before = m.extentBefore > 2;
    final after = m.extentAfter > 2;
    if (before != _before || after != _after) setState(() {
      _before = before;
      _after = after;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final vertical = widget.axis == Axis.vertical;
    // En listas invertidas el "antes" queda del lado contrario.
    final showStart = widget.reverse ? _after : _before;
    final showEnd = widget.reverse ? _before : _after;

    Widget fade({required bool atStart, required bool visible}) {
      final size = vertical ? 60.0 : 40.0;
      final begin = vertical ? (atStart ? Alignment.topCenter : Alignment.bottomCenter) : (atStart ? Alignment.centerLeft : Alignment.centerRight);
      final end = vertical ? (atStart ? Alignment.bottomCenter : Alignment.topCenter) : (atStart ? Alignment.centerRight : Alignment.centerLeft);
      final box = DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(begin: begin, end: end, colors: _colors(bg), stops: _stops)),
        child: const SizedBox.expand(),
      );
      return Positioned(
        top: vertical ? (atStart ? 0 : null) : 0,
        bottom: vertical ? (atStart ? null : 0) : 0,
        left: vertical ? 0 : (atStart ? 0 : null),
        right: vertical ? 0 : (atStart ? null : 0),
        width: vertical ? null : size,
        height: vertical ? size : null,
        child: IgnorePointer(
          child: AnimatedOpacity(opacity: visible ? 1 : 0, duration: const Duration(milliseconds: 160), child: box),
        ),
      );
    }

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        if (n.depth == 0) _update(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth == 0) _update(n.metrics);
          return false;
        },
        child: Stack(
          children: [
            widget.child,
            fade(atStart: true, visible: showStart),
            fade(atStart: false, visible: showEnd),
          ],
        ),
      ),
    );
  }
}
