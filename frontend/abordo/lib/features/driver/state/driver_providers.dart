import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/providers.dart';
import '../../../core/services/voice_service.dart';
import '../../../core/utils/location_watch.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/polling.dart';
import '../data/driver_repository.dart';
import '../domain/driver_models.dart';

final driverRepositoryProvider = Provider<DriverRepository>((ref) => DriverRepository(ref.watch(apiClientProvider)));

final driverUnitsProvider = FutureProvider<List<ShiftUnit>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(driverRepositoryProvider).units();
});

/// Quién escoge la unidad (el chofer o su dueño) y, si el dueño asigna, la unidad de este chofer. Se consulta
/// cada pocos segundos mientras se ve la pantalla de inicio, así que si el dueño le asigna una unidad aparece sola.
final driverAssignmentProvider = StreamProvider.autoDispose<DriverAssignment>((ref) {
  ref.watch(userIdProvider);
  final repo = ref.watch(driverRepositoryProvider);
  return poll<DriverAssignment>(AppConfig.ownerPanelPoll, repo.assignment);
});

/// Estado del GPS del chofer durante el turno, para avisarle si algo impide que lo vean en el mapa.
enum GpsStatus { off, starting, ok, denied, deniedForever, serviceOff }

final gpsStatusProvider = StateProvider<GpsStatus>((_) => GpsStatus.off);

final shiftProvider = AsyncNotifierProvider.autoDispose<ShiftController, ShiftState>(ShiftController.new);

/// Turno del chofer. Mientras hay un turno abierto consulta cada 3 s los pagos nuevos,
/// los suma al total y los anuncia con voz y vibración (el chofer no mira la pantalla).
class ShiftController extends AutoDisposeAsyncNotifier<ShiftState> {
  Timer? _timer;
  bool _polling = false;

  // GPS: mientras hay turno se manda la posición cada pocos segundos (aunque el bus esté parado, para que se vea "con señal").
  StreamSubscription<Position>? _gps;
  Timer? _gpsTimer;
  Position? _lastPos;
  bool _sending = false;
  bool _gpsBusy = false;
  LocationWatch? _gpsWatch; // se entera si el chofer prende el GPS o da el permiso con la pantalla ya abierta

  DriverRepository get _repo => ref.read(driverRepositoryProvider);

  @override
  Future<ShiftState> build() async {
    ref.watch(userIdProvider); // al cambiar de modo (demo / dinero real) se vuelve a pedir el turno de ese modo
    ref.onDispose(() {
      _timer?.cancel();
      _stopGps();
    });
    final shift = await _repo.current();
    _syncTimer(shift);
    return shift;
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(_repo.current);
    final shift = state.valueOrNull;
    if (shift != null) _syncTimer(shift);
  }

  Future<void> start(int unitId) async {
    final shift = await _repo.start(unitId);
    state = AsyncData(shift);
    _syncTimer(shift);
  }

  /// Cierra el turno y devuelve el resumen para mostrárselo al chofer.
  Future<ShiftState> end() async {
    final summary = await _repo.end();
    state = const AsyncData(ShiftState.none);
    _syncTimer(ShiftState.none);
    return summary;
  }

  void _syncTimer(ShiftState shift) {
    _timer?.cancel();
    _timer = shift.isActive ? Timer.periodic(AppConfig.driverPaymentsPoll, (_) => _poll()) : null;
    if (shift.isActive) {
      _gpsWatch ??= LocationWatch(onChange: _gpsRecheck)..start();
      // Solo se pide el permiso al empezar el turno; después se recupera solo sin volver a preguntar.
      if (_gps == null) unawaited(startGps(ask: ref.read(gpsStatusProvider) == GpsStatus.off));
    } else {
      _stopGps();
    }
  }

  /// Pide el permiso (si hace falta) y empieza a seguir al teléfono. Se puede llamar de nuevo desde el aviso
  /// "Activar ubicación" cuando el chofer ya cambió el permiso en los ajustes.
  Future<void> startGps({bool ask = true}) async {
    if (_gpsBusy) return;
    _gpsBusy = true;
    final status = ref.read(gpsStatusProvider.notifier);
    if (ask || status.state == GpsStatus.off) status.state = GpsStatus.starting;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        status.state = GpsStatus.serviceOff;
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && ask) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.deniedForever) {
        status.state = GpsStatus.deniedForever;
        return;
      }
      if (perm == LocationPermission.denied) {
        status.state = GpsStatus.denied;
        return;
      }
      if (status.state != GpsStatus.ok) status.state = GpsStatus.starting; // permiso y GPS listos: solo falta la primera posición
      await _gps?.cancel();
      _gps = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
      ).listen(
        (pos) {
          _lastPos = pos;
          status.state = GpsStatus.ok;
          _sendPosition(); // enseguida, sin esperar al reloj: así el bus se mueve apenas el chofer avanza
        },
        onError: (_) => status.state = GpsStatus.serviceOff,
      );
      _gpsTimer?.cancel();
      _gpsTimer = Timer.periodic(AppConfig.driverGpsEvery, (_) => _sendPosition());
    } catch (_) {
      status.state = GpsStatus.serviceOff;
    } finally {
      _gpsBusy = false;
    }
  }

  /// Revisa de nuevo la ubicación durante el turno: si el chofer acaba de prender el GPS o de dar el permiso (aunque sea
  /// desde los ajustes y con esta pantalla ya abierta), se activa sola; si lo apagó, se avisa al momento.
  Future<void> _gpsRecheck() async {
    final cur = state.valueOrNull;
    if (cur == null || !cur.isActive || _gpsBusy) return;
    final status = ref.read(gpsStatusProvider.notifier);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (status.state != GpsStatus.serviceOff) {
          await _gps?.cancel();
          _gps = null;
          status.state = GpsStatus.serviceOff;
        }
        return;
      }
      final healthy = _gps != null && (status.state == GpsStatus.ok || status.state == GpsStatus.starting);
      if (healthy) return;
      await startGps(ask: false);
    } catch (_) {}
  }

  void _stopGps() {
    _gpsWatch?.stop();
    _gpsWatch = null;
    _gps?.cancel();
    _gps = null;
    _gpsTimer?.cancel();
    _gpsTimer = null;
    _lastPos = null;
    // Se difiere: este método también corre al destruirse el proveedor y ahí ya no se puede escribir en otro.
    Future.microtask(() {
      try {
        ref.read(gpsStatusProvider.notifier).state = GpsStatus.off;
      } catch (_) {}
    });
  }

  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _sendPosition() async {
    final pos = _lastPos;
    final current = state.valueOrNull;
    if (pos == null || _sending || current == null || !current.isActive) return;
    // Máximo una por segundo, aunque el GPS reporte más seguido.
    if (DateTime.now().difference(_lastSent) < const Duration(milliseconds: 1500)) return;
    _sending = true;
    _lastSent = DateTime.now();
    try {
      await _repo.sendPosition(
        lat: pos.latitude,
        lng: pos.longitude,
        // El rumbo del GPS solo sirve en movimiento; parado el servidor conserva el anterior.
        heading: pos.speed > 1.0 ? pos.heading : null,
        speed: pos.speed,
      );
    } on ApiException {
      // Sin señal un momento: el siguiente envío lo recupera.
    } finally {
      _sending = false;
    }
  }

  Future<void> _poll() async {
    final current = state.valueOrNull;
    if (_polling || current == null || !current.isActive) return;
    _polling = true;
    try {
      final batch = await _repo.newPayments(current.latestSeq);
      final latest = state.valueOrNull;
      if (batch.payments.isEmpty || latest == null || !latest.isActive) return;
      state = AsyncData(latest.withBatch(batch));
      _announce(batch.payments);
    } on ApiException {
      // Sin señal un momento: el siguiente intento recupera los pagos pendientes con el consecutivo.
    } finally {
      _polling = false;
    }
  }

  void _announce(List<ShiftPayment> payments) {
    unawaited(HapticFeedback.vibrate());
    final total = payments.fold<int>(0, (s, p) => s + p.amountCents);
    final phrase = payments.length == 1
        ? 'Pagó ${Money.spoken(total)}'
        : 'Pagaron ${payments.length} pasajeros, ${Money.spoken(total)}';
    unawaited(ref.read(voiceServiceProvider).say(phrase));
  }
}
