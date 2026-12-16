import 'dart:async';

import 'package:flutter/widgets.dart';

/// Reconstruye la pantalla cada [rebuildEvery] para refrescar textos relativos ("hace 3 min"),
/// colores según la hora, etc. Se cancela solo al cerrarse.
mixin PeriodicRebuild<T extends StatefulWidget> on State<T> {
  Duration get rebuildEvery;
  Timer? _rebuildTimer;

  @override
  void initState() {
    super.initState();
    _rebuildTimer = Timer.periodic(rebuildEvery, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _rebuildTimer?.cancel();
    super.dispose();
  }
}
