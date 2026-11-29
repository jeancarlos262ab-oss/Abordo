import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/network_activity.dart';
import '../../../core/providers.dart';
import '../../../core/utils/live_bus.dart';
import '../../../core/utils/polling.dart';
import '../data/passenger_repository.dart';
import '../domain/passenger_models.dart';

final passengerRepositoryProvider = Provider<PassengerRepository>((ref) => PassengerRepository(ref.watch(apiClientProvider)));

final unitProvider = FutureProvider.autoDispose.family<UnitInfo, String>(
  (ref, code) => ref.watch(passengerRepositoryProvider).unit(code),
);

/// Perfil y cuenta vinculada del pasajero (solo con sesión iniciada).
final passengerProfileProvider = FutureProvider<PassengerProfile>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(passengerRepositoryProvider).profile();
});

final paymentsProvider = FutureProvider<PaymentHistory>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(passengerRepositoryProvider).payments();
});

/// Consulta el cobro cada 2 s hasta que se pague, falle o venza.
final chargeStatusProvider = StreamProvider.autoDispose.family<Charge, String>((ref, id) {
  final repo = ref.watch(passengerRepositoryProvider);
  return poll(AppConfig.payStatusPoll, () => repo.charge(id), until: (c) => c.isFinal);
});

/// Dónde va una unidad, en vivo (cada [AppConfig.passengerLivePoll]). Null = sin servicio o sin señal.
/// Un fallo de red aislado conserva lo último que se vio.
final liveBusProvider = StreamProvider.autoDispose.family<LiveBus?, String>((ref, code) async* {
  final repo = ref.watch(passengerRepositoryProvider);
  while (true) {
    try {
      yield await NetworkActivity.silent(() => repo.liveBus(code));
    } on ApiException {
      // Sin señal un momento: se reintenta en el siguiente ciclo.
    }
    await Future<void>.delayed(AppConfig.passengerLivePoll);
  }
});

/// Viaje en curso del pasajero con sesión (null = ninguno). Mientras exista, no se le pide pagar otra vez.
final activeTripProvider = FutureProvider<Charge?>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(passengerRepositoryProvider).activeTrip();
});

/// Un viaje (cobro) por id, para la pantalla de estado. Se consulta cada vez que se abre.
final tripProvider = FutureProvider.autoDispose.family<Charge, String>((ref, id) => ref.watch(passengerRepositoryProvider).charge(id));
