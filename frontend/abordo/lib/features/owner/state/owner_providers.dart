import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/network_activity.dart';
import '../../../core/providers.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/utils/polling.dart';
import '../data/owner_repository.dart';
import '../domain/owner_models.dart';

final ownerRepositoryProvider = Provider<OwnerRepository>((ref) => OwnerRepository(ref.watch(apiClientProvider)));

// Datos en caché (sin autoDispose): al cambiar de pantalla se muestran al instante y no se vuelve a pedir
// nada hasta que pasen unos segundos (ver StaleRefresh); entonces se actualizan en segundo plano.
final settingsProvider = FutureProvider<OwnerSettings>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(ownerRepositoryProvider).settings();
});
/// Pide cambiar de pestaña del dueño desde otra pantalla (0 Hoy, 1 Unidades, 2 Choferes, 3 Ajustes).
/// El panel lo atiende y lo vuelve a poner en null.
final ownerTabRequestProvider = StateProvider<int?>((_) => null);

final unitsProvider = FutureProvider<List<OwnerUnit>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(ownerRepositoryProvider).units();
});
/// Rutas con mapa del dueño.
final ownerRoutesProvider = FutureProvider<List<RouteInfo>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(ownerRepositoryProvider).routes();
});
final driversProvider = FutureProvider<List<DriverItem>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(ownerRepositoryProvider).drivers();
});

/// Día que se está viendo en "Hoy" (clave AAAA-MM-DD en hora de México).
final selectedDayProvider = StateProvider.autoDispose<String>((_) => AppDates.todayKey());

/// Cuadre del día. Si es hoy se refresca solo cada 10 s ("panel en vivo"); un día pasado se consulta una vez.
final summaryProvider = StreamProvider.autoDispose<DaySummary>((ref) {
  final repo = ref.watch(ownerRepositoryProvider);
  final day = ref.watch(selectedDayProvider);
  return poll(AppConfig.ownerPanelPoll, () => repo.summary(day), until: (_) => day != AppDates.todayKey());
});

/// Choferes en turno AHORA. Se consulta cada [AppConfig.ownerLivePoll] mientras alguna pantalla del dueño lo use
/// (Hoy, Unidades o Choferes); al salir de ellas se detiene solo. Un fallo de red aislado no borra lo que ya se ve.
final liveProvider = StreamProvider.autoDispose<LiveBoard>((ref) async* {
  ref.watch(userIdProvider);
  final repo = ref.watch(ownerRepositoryProvider);
  while (true) {
    try {
      yield await NetworkActivity.silent(repo.live);
    } on ApiException catch (e) {
      if (e.isAuth) rethrow; // sesión vencida: la app ya lleva al inicio de sesión
      // Sin señal un momento: se conserva lo último que se vio y se reintenta en el siguiente ciclo.
    }
    await Future<void>.delayed(AppConfig.ownerLivePoll);
  }
});

final historyProvider = FutureProvider.family<History, String>((ref, day) {
  ref.watch(userIdProvider);
  return ref.watch(ownerRepositoryProvider).history(day);
});

/// Filtro de las listas del dueño: todas, solo las que van en ruta (en turno) o solo las libres.
enum OwnerFilter { all, busy, free }

final unitsFilterProvider = StateProvider.autoDispose<OwnerFilter>((_) => OwnerFilter.all);
final driversFilterProvider = StateProvider.autoDispose<OwnerFilter>((_) => OwnerFilter.all);
