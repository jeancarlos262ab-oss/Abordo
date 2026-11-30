import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, immutable;
import 'package:geolocator/geolocator.dart';

/// Clima actual en el lugar donde está la persona (lo único que la portada necesita).
@immutable
class Weather {
  const Weather({required this.cloudiness, required this.rain, this.storm = false});

  /// 0 = despejado … 1 = totalmente nublado.
  final double cloudiness;

  /// 0 = sin lluvia … 1 = aguacero.
  final double rain;

  /// Tormenta eléctrica.
  final bool storm;

  static const clear = Weather(cloudiness: 0, rain: 0);
  static const cloudy = Weather(cloudiness: .85, rain: 0);
  static const rainy = Weather(cloudiness: 1, rain: .6);
  static const stormy = Weather(cloudiness: 1, rain: 1, storm: true);

  /// Descripción corta para mostrar a la persona.
  String get label {
    if (storm) return 'tormenta';
    if (rain >= .6) return 'lluvia fuerte';
    if (rain > 0) return 'lluvia ligera';
    if (cloudiness >= .6) return 'nublado';
    if (cloudiness >= .25) return 'parcialmente nublado';
    return 'despejado';
  }

  /// Convierte la respuesta `current` de Open-Meteo. Códigos WMO: 51-57 llovizna, 61-67 lluvia,
  /// 80-82 chubascos, 95-99 tormenta.
  factory Weather.fromOpenMeteo(Map<String, dynamic> current) {
    final code = (current['weather_code'] as num?)?.toInt() ?? 0;
    final cover = ((current['cloud_cover'] as num?)?.toDouble() ?? 0) / 100;
    final mm = (current['precipitation'] as num?)?.toDouble() ?? 0; // mm en la última hora

    final drizzle = code >= 51 && code <= 57;
    final rainCode = (code >= 61 && code <= 67) || (code >= 80 && code <= 82);
    final storm = code >= 95 && code <= 99;
    final foggy = code == 45 || code == 48;

    var rain = (mm / 4).clamp(0.0, 1.0).toDouble();
    if (drizzle) rain = rain < .25 ? .25 : rain;
    if (rainCode) rain = rain < .5 ? .5 : rain;
    if (storm) rain = rain < .8 ? .8 : rain;

    var clouds = cover.clamp(0.0, 1.0).toDouble();
    if (foggy && clouds < .7) clouds = .7;
    // Con lluvia el cielo se cubre, salvo en chubascos con claros: ahí el sol puede asomar (sol con lluvia).
    final minCloud = rainCode && code >= 80 ? .45 : .7;
    if (rain > 0) clouds = clouds < minCloud ? minCloud : clouds;
    return Weather(cloudiness: clouds, rain: rain, storm: storm);
  }
}

/// Por qué no se pudo obtener el clima.
enum WeatherProblem {
  gpsOff('El GPS del teléfono está apagado.'),
  denied('No diste permiso de ubicación.'),
  blocked('El permiso de ubicación está bloqueado; actívalo en los ajustes del teléfono.'),
  noLocation('No se pudo obtener tu ubicación.'),
  noData('No se pudo consultar el clima (¿sin internet?).');

  const WeatherProblem(this.message);
  final String message;
}

typedef WeatherResult = ({Weather? weather, WeatherProblem? problem});

/// Consulta el clima con Open-Meteo (gratis y sin llave de API) en la ubicación del teléfono.
/// https://open-meteo.com/en/docs
class WeatherService {
  WeatherService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: 'https://api.open-meteo.com',
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
            ));

  final Dio _dio;

  /// Posición aproximada de la persona (basta la precisión de ciudad, así gasta poca batería).
  /// Si algo falla devuelve el motivo; no se inventa un lugar.
  Future<({({double lat, double lon})? pos, WeatherProblem? problem})> _position({bool ask = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return (pos: null, problem: WeatherProblem.gpsOff);
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && ask) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.deniedForever) return (pos: null, problem: WeatherProblem.blocked);
      if (perm == LocationPermission.denied) return (pos: null, problem: WeatherProblem.denied);
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 10)),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition(); // el GPS tardó: se usa la última conocida
      }
      if (pos == null) return (pos: null, problem: WeatherProblem.noLocation);
      return (pos: (lat: pos.latitude, lon: pos.longitude), problem: null);
    } catch (e) {
      debugPrint('Clima: error de ubicación: $e');
      return (pos: null, problem: WeatherProblem.noLocation);
    }
  }

  /// Clima actual en la ubicación de la persona, o el motivo por el que no se pudo.
  /// [ask] = false en los reintentos automáticos: se revisa el permiso pero no se vuelve a mostrar el diálogo.
  Future<WeatherResult> current({bool ask = true}) async {
    final loc = await _position(ask: ask);
    final p = loc.pos;
    if (p == null) return (weather: null, problem: loc.problem);
    try {
      final res = await _dio.get<Map<String, dynamic>>('/v1/forecast', queryParameters: {
        'latitude': p.lat.toStringAsFixed(3),
        'longitude': p.lon.toStringAsFixed(3),
        'current': 'weather_code,cloud_cover,precipitation',
        'timezone': 'auto',
      });
      final current = res.data?['current'];
      if (current is! Map<String, dynamic>) return (weather: null, problem: WeatherProblem.noData);
      final w = Weather.fromOpenMeteo(current);
      debugPrint('Clima en ${p.lat},${p.lon}: ${w.label} (código ${current['weather_code']}, nubes ${current['cloud_cover']}%, ${current['precipitation']} mm)');
      return (weather: w, problem: null);
    } catch (e) {
      debugPrint('Clima: error de red: $e');
      return (weather: null, problem: WeatherProblem.noData);
    }
  }
}
