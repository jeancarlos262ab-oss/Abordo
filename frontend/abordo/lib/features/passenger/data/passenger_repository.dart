import '../../../core/network/api_client.dart';
import '../../../core/state/paged.dart';
import '../../../core/utils/live_bus.dart';
import '../domain/passenger_models.dart';

class PassengerRepository {
  const PassengerRepository(this._api);
  final ApiClient _api;

  Future<UnitInfo> unit(String code) async => UnitInfo.fromJson(await _api.get('/public/units/$code'));

  Future<Charge> createCharge(String code, {String? payerPhone}) async => Charge.fromJson(
        await _api.post('/public/units/$code/charges', body: {if (payerPhone != null && payerPhone.isNotEmpty) 'payerPhone': payerPhone}),
      );

  // Cuenta del pasajero con sesión.
  Future<PassengerProfile> profile() async => PassengerProfile.fromJson(await _api.get('/passenger/me'));

  Future<void> linkAccount({required String holder, required String phone, required String bank}) =>
      _api.put('/passenger/account', body: {'holder': holder, 'phone': phone, 'bank': bank});

  Future<void> unlinkAccount() => _api.delete('/passenger/account');

  /// Una página del historial de pagos (del más reciente al más antiguo). `meta` lleva lo del mes en curso
  /// (`monthCents`, `monthCount`), que el servidor calcula sobre todos los pagos, no solo sobre la página.
  Future<PageResult<PaymentItem>> paymentsPage(int offset, int limit) async {
    final j = await _api.get('/passenger/payments', query: {'limit': limit, 'offset': offset});
    final items = [for (final e in (j['payments'] as List? ?? const [])) PaymentItem.fromJson(e as Map<String, dynamic>)];
    return PageResult(
      items: items,
      total: offset + items.length, // el servidor no cuenta el historial completo: solo dice si hay más
      hasMore: (j['hasMore'] as bool?) ?? false,
      meta: {'monthCents': (j['monthCents'] as int?) ?? 0, 'monthCount': (j['monthCount'] as int?) ?? 0},
    );
  }

  /// El viaje en curso del pasajero (pagado y sin finalizar), o null.
  Future<Charge?> activeTrip() async {
    final t = (await _api.get('/passenger/trip'))['trip'];
    return t is Map<String, dynamic> ? Charge.fromJson(t) : null;
  }

  /// Marca el viaje como finalizado: desde ahí puede pagar otro.
  Future<Charge> finishTrip(String chargeId) async => Charge.fromJson(await _api.post('/public/charges/$chargeId/finish'));

  /// Reporta que la unidad en la que acaba de pagar no es de esa ruta. Solo se acepta con un cobro ya pagado.
  Future<void> reportCharge(String chargeId, {String reason = 'not_this_route'}) =>
      _api.post('/public/charges/$chargeId/report', body: {'reason': reason});

  /// Dónde va la unidad ahora (null si no está en servicio o no manda ubicación).
  Future<LiveBus?> liveBus(String code) async {
    final bus = (await _api.get('/public/units/$code/live'))['bus'];
    return bus is Map<String, dynamic> ? LiveBus.fromPublic(bus) : null;
  }

  Future<Charge> charge(String id) async => Charge.fromJson(await _api.get('/public/charges/$id'));
}
