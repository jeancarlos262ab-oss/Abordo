import '../../../core/network/api_client.dart';
import '../../../core/state/paged.dart';
import '../../../core/utils/route_info.dart';
import '../domain/owner_models.dart';

class OwnerRepository {
  const OwnerRepository(this._api);
  final ApiClient _api;

  List<T> _list<T>(Json json, String key, T Function(Map<String, dynamic>) parse) =>
      [for (final e in json[key] as List) parse(e as Map<String, dynamic>)];

  // Ajustes
  Future<OwnerSettings> settings() async => OwnerSettings.fromJson(await _api.get('/owner/settings'));

  /// Solo se envían los campos con valor: lo que se deja vacío no se modifica.
  Future<OwnerSettings> saveSettings({String? businessName, String? clabe, String? peyApiKey, String? peyApiSecret}) async {
    String? clean(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    return OwnerSettings.fromJson(
      await _api.put('/owner/settings', body: {
        if (clean(businessName) != null) 'businessName': clean(businessName),
        if (clean(clabe) != null) 'clabe': clean(clabe),
        if (clean(peyApiKey) != null) 'peyApiKey': clean(peyApiKey),
        if (clean(peyApiSecret) != null) 'peyApiSecret': clean(peyApiSecret),
      }),
    );
  }

  /// ¿La llave de pey ya puede cobrar con CoDi? En dinero real el servidor crea un QR de prueba de $1 sin pagar.
  Future<CodiCheck> codiCheck() async => CodiCheck.fromJson(await _api.post('/owner/codi-check'));

  /// Quién escoge la unidad del turno: `driver_choice` u `owner_assigns`.
  Future<OwnerSettings> setAssignmentMode(String mode) async =>
      OwnerSettings.fromJson(await _api.put('/owner/assignment-mode', body: {'mode': mode}));

  // Unidades
  /// Una página de unidades. `meta['activeCount']` cuenta las activas de TODAS, no solo de la página.
  Future<PageResult<OwnerUnit>> unitsPage(int offset, int limit) async {
    final j = await _api.get('/owner/units', query: {'limit': limit, 'offset': offset});
    return PageResult(
      items: _list(j, 'units', OwnerUnit.fromJson),
      total: j['total'] as int,
      hasMore: j['hasMore'] as bool,
      meta: {'activeCount': (j['activeCount'] as int?) ?? 0},
    );
  }

  /// Con [routeId] la unidad se liga a una ruta del mapa (el servidor toma su nombre); con [route] lleva la ruta escrita a mano.
  Future<void> createUnit({required String label, String? route, int? routeId, required int fareCents}) =>
      _api.post('/owner/units', body: {'label': label, if (route != null) 'route': route, if (routeId != null) 'routeId': routeId, 'fareCents': fareCents});

  /// [clearRoute] desliga la unidad de su ruta del mapa (queda con la ruta escrita a mano).
  Future<void> updateUnit(int id, {String? label, String? route, int? routeId, bool clearRoute = false, int? fareCents, bool? active}) => _api.patch('/owner/units/$id', body: {
        if (label != null) 'label': label,
        if (route != null) 'route': route,
        if (routeId != null) 'routeId': routeId,
        if (clearRoute) 'routeId': null,
        if (fareCents != null) 'fareCents': fareCents,
        if (active != null) 'active': active,
      });

  // Rutas con mapa: el dueño marca inicio, paradas y fin.
  Future<List<RouteInfo>> routes() async => _list(await _api.get('/owner/routes'), 'routes', RouteInfo.fromJson);

  /// [routePath] es el camino por calle (`[[lat, lng], ...]`) ya calculado en la app; el servidor debe guardarlo
  /// y devolverlo como `routePath` para que todos vean la ruta siguiendo las calles.
  Future<RouteInfo> createRoute({required String name, required List<RouteStop> stops, List<List<double>>? routePath}) async =>
      RouteInfo.fromJson(await _api.post('/owner/routes', body: {
        'name': name,
        'points': [for (final s in stops) s.toJson()],
        if (routePath != null) 'routePath': routePath,
      }));

  Future<RouteInfo> updateRoute(int id, {String? name, List<RouteStop>? stops, List<List<double>>? routePath}) async =>
      RouteInfo.fromJson(await _api.patch('/owner/routes/$id', body: {
        if (name != null) 'name': name,
        if (stops != null) 'points': [for (final s in stops) s.toJson()],
        if (routePath != null) 'routePath': routePath,
      }));

  Future<void> deleteRoute(int id) => _api.delete('/owner/routes/$id');

  // Choferes
  /// Una página de choferes. `meta['activeCount']` cuenta los que tienen acceso de TODOS, no solo de la página.
  Future<PageResult<DriverItem>> driversPage(int offset, int limit) async {
    final j = await _api.get('/owner/drivers', query: {'limit': limit, 'offset': offset});
    return PageResult(
      items: _list(j, 'drivers', DriverItem.fromJson),
      total: j['total'] as int,
      hasMore: j['hasMore'] as bool,
      meta: {'activeCount': (j['activeCount'] as int?) ?? 0},
    );
  }

  /// Devuelve el chofer creado: su `login` puede traer una variante si el que se pidió ya lo usa otra cuenta.
  Future<DriverItem> createDriver({required String name, required String login, required String pin}) async =>
      DriverItem.fromJson(await _api.post('/owner/drivers', body: {'name': name, 'login': login, 'pin': pin}));

  Future<void> updateDriver(int id, {String? name, String? pin, bool? active}) => _api.patch('/owner/drivers/$id', body: {
        if (name != null) 'name': name,
        if (pin != null && pin.isNotEmpty) 'pin': pin,
        if (active != null) 'active': active,
      });

  /// Asigna una unidad a un chofer; con [unitId] null se la quita. Una unidad solo tiene un chofer: si ya era de otro, pasa a este.
  Future<DriverItem> assignUnit(int driverId, int? unitId) async =>
      DriverItem.fromJson(await _api.put('/owner/drivers/$driverId/unit', body: {'unitId': unitId}));

  // En vivo: choferes con turno abierto.
  Future<LiveBoard> live() async => LiveBoard.fromJson(await _api.get('/owner/live'));

  // Reportes
  Future<DaySummary> summary(String date) async => DaySummary.fromJson(await _api.get('/owner/reports/summary', query: {'date': date}));

  /// Cobros del día en páginas (del más reciente al más antiguo).
  Future<History> history(String date, {int offset = 0, int limit = 50}) async =>
      History.fromJson(await _api.get('/owner/charges', query: {'date': date, 'limit': limit, 'offset': offset}));
}
