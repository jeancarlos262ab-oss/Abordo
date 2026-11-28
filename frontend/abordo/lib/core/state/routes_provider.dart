import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../utils/route_info.dart';

/// Todas las rutas que los dueños han creado, desde la base de datos del servidor.
/// Contrato esperado del backend: `GET /public/routes` →
/// `{ "routes": [ { "id": 1, "name": "Ruta 5", "routePath": [[lat, lng], ...], "units": 3 } ] }`.
/// Se vuelve a pedir cada vez que se abre el mapa, así aparecen las rutas nuevas.
final routesProvider = FutureProvider.autoDispose<List<RouteInfo>>((ref) async {
  final json = await ref.watch(apiClientProvider).get('/public/routes');
  final list = json['routes'];
  if (list is! List) return const [];
  return [
    for (final r in list)
      if (r is Map<String, dynamic>) RouteInfo.fromJson(r),
  ];
});
