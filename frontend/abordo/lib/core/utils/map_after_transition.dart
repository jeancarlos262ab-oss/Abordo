import 'package:flutter/widgets.dart';

/// El mapa nativo es lo más caro de crear: [mapOn] pasa a true cuando la pantalla ya terminó de
/// entrar (crearlo a media transición se nota en la animación).
mixin MapAfterTransition<T extends StatefulWidget> on State<T> {
  bool mapOn = false;
  Animation<double>? _routeAnim;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (mapOn || _routeAnim != null) return;
    final a = ModalRoute.of(context)?.animation;
    if (a == null || a.status == AnimationStatus.completed) {
      mapOn = true;
    } else {
      _routeAnim = a..addStatusListener(_onRouteAnim);
    }
  }

  void _onRouteAnim(AnimationStatus s) {
    if (s != AnimationStatus.completed) return;
    _routeAnim?.removeStatusListener(_onRouteAnim);
    if (mounted) setState(() => mapOn = true);
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteAnim);
    super.dispose();
  }
}
