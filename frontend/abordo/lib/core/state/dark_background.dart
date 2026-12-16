import 'package:flutter/foundation.dart';

import '../storage/local_store.dart';

/// Modo claro / oscuro de la app. "Oscuro" solo cambia el fondo de las pantallas, de rosa a gris.
/// Es un ValueNotifier global (y no un proveedor) para que sobreviva al reinicio de la app al cambiar entre demo y dinero real.
final ValueNotifier<bool> darkBackground = ValueNotifier<bool>(false);

const _storeKey = 'dark_background';

/// Lee la preferencia guardada ANTES de arrancar la app, para que la primera pantalla ya salga con el fondo correcto.
Future<void> loadSavedDarkBackground([LocalStore store = const LocalStore()]) async {
  darkBackground.value = await store.read(_storeKey) == '1';
}

/// Cambia el modo al instante y lo guarda para el próximo arranque.
Future<void> setDarkBackground(bool dark, [LocalStore store = const LocalStore()]) async {
  darkBackground.value = dark;
  try {
    await store.write(_storeKey, dark ? '1' : '0');
  } catch (_) {
    // sin almacenamiento: el modo vale mientras la app siga abierta
  }
}
