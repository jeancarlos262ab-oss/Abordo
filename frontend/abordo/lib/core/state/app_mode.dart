import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/local_store.dart';

/// Con qué dinero opera la app: `demo` (pagos simulados, sin dinero) o `live` (CoDi real con pey).
/// Se manda al servidor en cada petición (cabecera `X-Abordo-Mode`); sin elegir nada, arranca en dinero real (live).
enum AppMode {
  demo,
  live;

  bool get isLive => this == live;

  static AppMode parse(String? v) => v == 'demo' ? demo : live;
}

const _storeKey = 'app_mode';

/// Lee el modo guardado ANTES de arrancar la app, para que la primera petición ya salga con el modo correcto.
Future<AppMode> loadSavedAppMode([LocalStore store = const LocalStore()]) async => AppMode.parse(await store.read(_storeKey));

/// Guarda el modo para el próximo arranque (la app se reinicia al cambiarlo, así que no hace falta tocar el estado vivo).
Future<void> saveAppMode(AppMode mode, [LocalStore store = const LocalStore()]) async {
  try {
    await store.write(_storeKey, mode.name);
  } catch (_) {
    // sin almacenamiento: el reinicio igual usa el modo que se le pasa
  }
}

/// Modo con el que arranca la app (`main` lo reemplaza con el guardado).
final initialAppModeProvider = Provider<AppMode>((_) => AppMode.live);

final appModeProvider = NotifierProvider<AppModeController, AppMode>(AppModeController.new);

class AppModeController extends Notifier<AppMode> {
  @override
  AppMode build() => ref.watch(initialAppModeProvider);

  Future<void> set(AppMode mode) async {
    if (mode == state) return;
    state = mode; // primero el estado: toda la app (y sus peticiones) cambia al instante
    try {
      await const LocalStore().write(_storeKey, mode.name);
    } catch (_) {
      // sin almacenamiento: el modo vale mientras la app siga abierta
    }
  }
}
