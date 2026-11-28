import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Refresco "como WhatsApp": los datos en caché se ven al instante al volver a una pantalla;
/// si ya pasó [after] desde la última vez, se piden de nuevo en segundo plano y solo se
/// actualizan los datos (el valor anterior sigue visible, sin esqueleto ni parpadeo).
class StaleRefresh {
  StaleRefresh._();
  static final _stamps = <ProviderBase<Object?>, DateTime>{};

  static void reset() => _stamps.clear();

  /// La primera vez solo marca la hora (el proveedor ya carga al leerlo).
  static void touch(WidgetRef ref, ProviderBase<AsyncValue<Object?>> provider,
      {Duration after = const Duration(seconds: 45)}) {
    final now = DateTime.now();
    final last = _stamps[provider];
    if (last == null) {
      _stamps[provider] = now;
    } else if (now.difference(last) > after) {
      _stamps[provider] = now;
      ref.invalidate(provider);
    }
  }
}
