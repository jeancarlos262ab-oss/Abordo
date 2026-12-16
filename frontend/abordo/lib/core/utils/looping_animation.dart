import 'package:flutter/widgets.dart';

import 'motion.dart';

/// Controlador que se repite mientras [loopEnabled] y el sistema no pida "Reducir movimiento";
/// si no, se detiene en [loopRestValue]. Lo comparten el punto "en vivo", el brillo, el visor
/// de escaneo y la línea de barrido.
mixin LoopingAnimation<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  Duration get loopPeriod;
  bool get loopReverse => false;
  bool get loopEnabled => true;
  double get loopRestValue => 0;

  late final AnimationController loop = AnimationController(vsync: this, duration: loopPeriod);

  /// Hay movimiento en curso (activo y sin "Reducir movimiento").
  bool get looping => loopEnabled && !reduceMotion(context);

  void _syncLoop() {
    if (!looping) {
      loop
        ..stop()
        ..value = loopRestValue;
    } else if (!loop.isAnimating) {
      loop.repeat(reverse: loopReverse);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLoop();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLoop();
  }

  @override
  void dispose() {
    loop.dispose();
    super.dispose();
  }
}
