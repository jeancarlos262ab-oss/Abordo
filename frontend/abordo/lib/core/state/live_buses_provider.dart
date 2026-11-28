import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../network/api_exception.dart';
import '../network/network_activity.dart';
import '../providers.dart';
import '../utils/live_bus.dart';

/// Todas las unidades en servicio con señal, para el mapa de rutas. Se consulta cada [AppConfig.passengerLivePoll]
/// mientras el mapa está abierto; un fallo de red aislado conserva lo último que se vio.
/// Contrato: `GET /public/routes/live` → `{ "buses": [ { "unitId", "unitLabel", "routeId", "lat", "lng", "heading", "speed" } ] }`.
final liveBusesProvider = StreamProvider.autoDispose<List<LiveBus>>((ref) async* {
  final api = ref.watch(apiClientProvider);
  while (true) {
    try {
      final json = await NetworkActivity.silent(() => api.get('/public/routes/live'));
      yield [
        for (final b in (json['buses'] as List? ?? const []))
          if (b is Map<String, dynamic>) LiveBus.fromPublic(b),
      ];
    } on ApiException {
      // Sin señal un momento: se reintenta en el siguiente ciclo.
    }
    await Future<void>.delayed(AppConfig.passengerLivePoll);
  }
});
