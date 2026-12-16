import '../domain/owner_models.dart';

/// "Hace 3 min", "Hace 2 h". Menos de un minuto: "Ahora".
String liveAgo(String isoUtc) {
  final m = DateTime.now().toUtc().difference(DateTime.parse(isoUtc).toUtc()).inMinutes;
  if (m < 1) return 'Ahora';
  if (m < 60) return 'Hace $m min';
  return 'Hace ${m ~/ 60} h';
}

/// Etiqueta corta para chips: "En ruta · Juan" (o "Fuera de ruta · Juan") y "Libre".
String liveTagForUnit(LiveShift? s) {
  if (s == null) return 'Libre';
  final who = s.driverName.split(' ').first;
  return s.offRoute ? 'Fuera de ruta: $who' : 'En ruta: $who';
}
