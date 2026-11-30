import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../services/weather_service.dart';
import '../utils/location_watch.dart';

final weatherServiceProvider = Provider<WeatherService>((_) => WeatherService());

/// Preferencia "usar mi ubicación para el clima de la portada". Se guarda en el teléfono.
/// Vale null un instante mientras se lee; por defecto está activada.
class WeatherEnabled extends Notifier<bool?> {
  static const _key = 'weather_enabled';

  @override
  bool? build() {
    Future.microtask(() async {
      final v = await ref.read(localStoreProvider).read(_key);
      state = v != '0';
    });
    return null;
  }

  Future<void> set(bool on) async {
    state = on;
    await ref.read(localStoreProvider).write(_key, on ? '1' : '0');
  }
}

final weatherEnabledProvider = NotifierProvider<WeatherEnabled, bool?>(WeatherEnabled.new);

/// Motivo por el que no hay clima (null si todo bien o si está desactivado).
class WeatherProblemNotifier extends Notifier<WeatherProblem?> {
  @override
  WeatherProblem? build() => null;
  void set(WeatherProblem? p) => state = p;
}

final weatherProblemProvider = NotifierProvider<WeatherProblemNotifier, WeatherProblem?>(WeatherProblemNotifier.new);

/// Clima actual cerca de la persona (null si está desactivado, mientras se consulta o si no hay datos).
/// Se actualiza solo cada 15 minutos mientras alguien lo esté escuchando.
class WeatherController extends Notifier<Weather?> {
  static const _every = Duration(minutes: 15);

  @override
  Weather? build() {
    final enabled = ref.watch(weatherEnabledProvider);
    if (enabled != true) {
      if (enabled == false) Future.microtask(() => ref.read(weatherProblemProvider.notifier).set(null));
      return null; // desactivado (o aún leyendo la preferencia): no se pide ubicación
    }
    final timer = Timer.periodic(_every, (_) => refresh());
    // Si no había ubicación (GPS apagado o sin permiso) y la persona la activa con la pantalla ya abierta, el clima se
    // consulta solo: al prender el GPS, al volver de los ajustes o a los pocos segundos de dar el permiso.
    final watch = LocationWatch(onChange: () {
      if (ref.read(weatherProblemProvider) != null || state == null) refresh(ask: false);
    })..start();
    ref.onDispose(() {
      timer.cancel();
      watch.stop();
    });
    Future.microtask(refresh);
    return null;
  }

  bool _busy = false;

  Future<void> refresh({bool ask = true}) async {
    if (_busy) return;
    _busy = true;
    try {
      await _refresh(ask);
    } finally {
      _busy = false;
    }
  }

  Future<void> _refresh(bool ask) async {
    final r = await ref.read(weatherServiceProvider).current(ask: ask);
    if (ref.read(weatherEnabledProvider) != true) return; // lo apagaron mientras consultaba
    ref.read(weatherProblemProvider.notifier).set(r.weather == null ? r.problem : null);
    if (r.weather != null) state = r.weather; // si falla se conserva el último clima conocido
  }
}

final weatherProvider = NotifierProvider<WeatherController, Weather?>(WeatherController.new);
