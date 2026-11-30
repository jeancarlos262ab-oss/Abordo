import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

/// Avisa cada vez que algo pudo cambiar en la ubicación del teléfono, para que la pantalla se recupere sola sin tener
/// que salir y volver a entrar: al prender o apagar el GPS, al regresar a la app desde los ajustes (donde se cambian los
/// permisos) y cada pocos segundos como respaldo (los permisos no avisan cuando cambian).
class LocationWatch with WidgetsBindingObserver {
  LocationWatch({required this.onChange, this.every = const Duration(seconds: 3)});

  final VoidCallback onChange;
  final Duration every;
  StreamSubscription<ServiceStatus>? _service;
  Timer? _timer;
  bool _running = false;

  void start() {
    if (_running) return;
    _running = true;
    WidgetsBinding.instance.addObserver(this);
    _service = Geolocator.getServiceStatusStream().listen((_) => onChange(), onError: (_) {});
    _timer = Timer.periodic(every, (_) => onChange());
  }

  void stop() {
    if (!_running) return;
    _running = false;
    WidgetsBinding.instance.removeObserver(this);
    _service?.cancel();
    _service = null;
    _timer?.cancel();
    _timer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onChange();
  }
}
