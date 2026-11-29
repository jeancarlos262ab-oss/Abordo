import 'dart:convert';
import 'dart:io';

/// Estilos de mapa en "modo planeta": la Tierra se ve como una esfera al alejar el zoom y se va aplanando al acercarte
/// (proyección `globe` de MapLibre). Se pide el estilo, se le agrega la proyección y se entrega como JSON. Si no se
/// puede (sin red, o un estilo que no se pueda leer), se usa el estilo tal cual y el mapa funciona igual, plano.
///
/// Requiere un `maplibre_gl` reciente (con MapLibre Native 11.x / iOS 6.x o más nuevo): los anteriores ignoran la
/// proyección y muestran el mapa plano de siempre.
abstract final class MapStyles {
  static final _cache = <String, String>{};
  static final _pending = <String, Future<String>>{};

  /// El estilo ya convertido, si ya se pidió antes (para no esperar al cambiar de vista).
  static String? cached(String style) => _cache[style];

  /// [style] puede ser una URL o el JSON del estilo. Devuelve el JSON con `"projection": {"type": "globe"}`.
  static Future<String> globe(String style) {
    final hit = _cache[style];
    if (hit != null) return Future.value(hit);
    return _pending[style] ??= _build(style).whenComplete(() => _pending.remove(style));
  }

  /// Pide en segundo plano los estilos que la app va a usar, para que al cambiar de vista ya estén listos y el planeta
  /// no dependa de la red en ese momento.
  static void prefetch(Iterable<String> styles) {
    for (final s in styles) {
      globe(s).ignore();
    }
  }

  static Future<String> _build(String style) async {
    // Hasta 3 intentos: una descarga fallida a medias era la razón de que a veces el mapa saliera plano o la vista no cambiara.
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final raw = style.trimLeft().startsWith('{') ? style : await _download(style);
        final json = jsonDecode(raw);
        if (json is! Map<String, dynamic>) break;
        json['projection'] = {'type': 'globe'};
        final out = jsonEncode(json);
        _cache[style] = out;
        return out;
      } catch (_) {
        await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
      }
    }
    return style; // sin red o estilo ilegible: mapa plano de siempre (y se reintenta la próxima vez)
  }

  static Future<String> _download(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 8));
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) throw HttpException('estilo ${res.statusCode}');
      return await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
    }
  }
}
