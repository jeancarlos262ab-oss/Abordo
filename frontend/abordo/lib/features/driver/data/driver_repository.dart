import '../../../core/network/api_client.dart';
import '../domain/driver_models.dart';

class DriverRepository {
  const DriverRepository(this._api);
  final ApiClient _api;

  Future<List<ShiftUnit>> units() async =>
      [for (final u in (await _api.get('/driver/units'))['units'] as List) ShiftUnit.fromJson(u as Map<String, dynamic>)];

  /// Modo de asignación del dueño y, si él asigna, la unidad de este chofer.
  Future<DriverAssignment> assignment() async => DriverAssignment.fromJson(await _api.get('/driver/assignment'));

  Future<ShiftState> current() async => ShiftState.fromJson(await _api.get('/driver/shift'));
  Future<ShiftState> start(int unitId) async => ShiftState.fromJson(await _api.post('/driver/shift', body: {'unitId': unitId}));

  /// Cierra el turno y regresa el resumen final.
  Future<ShiftState> end() async => ShiftState.fromJson(await _api.delete('/driver/shift'));

  /// Dónde va el teléfono. `heading` (grados desde el norte) solo si el GPS lo da con la unidad en movimiento.
  Future<void> sendPosition({required double lat, required double lng, double? heading, double? speed}) => _api.post('/driver/shift/position', body: {
        'lat': lat,
        'lng': lng,
        if (heading != null && heading >= 0) 'heading': heading,
        if (speed != null && speed >= 0) 'speed': speed,
      });

  Future<PaymentsBatch> newPayments(int afterSeq) async =>
      PaymentsBatch.fromJson(await _api.get('/driver/shift/payments', query: {'afterSeq': afterSeq}));
}
