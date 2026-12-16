import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/network_activity.dart';
import '../../../core/providers.dart';
import '../../../core/state/paged.dart';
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

/// Historial de pagos en páginas (scroll infinito).
final paymentsProvider = AsyncNotifierProvider<PaymentsNotifier, PagedState<PaymentItem>>(PaymentsNotifier.new);

class PaymentsNotifier extends PagedNotifier<PaymentItem> {
  @override
  Future<PageResult<PaymentItem>> fetchPage(int offset, int limit) => ref.read(passengerRepositoryProvider).paymentsPage(offset, limit);
}

extension PaymentsMonth on PagedState<PaymentItem> {
  /// Lo gastado este mes y cuántos pasajes fueron: del servidor, sobre todos los pagos.
  int get monthCents => meta['monthCents'] ?? 0;
  int get monthCount => meta['monthCount'] ?? 0;
}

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
/// Se vuelve a consultar cada pocos segundos mientras haya un viaje: si el chofer termina su turno, el viaje
/// se cierra en el servidor y aquí pasa a null, así que la pantalla vuelve sola a "Pagar mi pasaje".
/// Sin viaje no se consulta más (se vuelve a leer con `ref.invalidate`, p. ej. tras pagar).
final activeTripProvider = StreamProvider<Charge?>((ref) {
  ref.watch(userIdProvider);
  final repo = ref.watch(passengerRepositoryProvider);
  return poll<Charge?>(AppConfig.passengerLivePoll, repo.activeTrip, until: (t) => t == null);
});

/// Un viaje (cobro) por id, para la pantalla de estado. Mientras siga en curso se consulta cada pocos segundos,
/// para enterarse de que el chofer terminó su turno sin que el pasajero tenga que salir y volver a entrar.
final tripProvider = StreamProvider.autoDispose.family<Charge, String>((ref, id) {
  final repo = ref.watch(passengerRepositoryProvider);
  return poll<Charge>(AppConfig.passengerLivePoll, () => repo.charge(id), until: (c) => c.isFinal && !c.tripActive);
});
