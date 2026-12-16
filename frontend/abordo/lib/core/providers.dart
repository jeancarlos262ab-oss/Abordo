import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'network/api_client.dart';
import 'state/app_mode.dart';
import 'storage/local_store.dart';
import 'utils/stale_refresh.dart';
import '../features/auth/state/session_controller.dart';

/// Usuario con sesión Y modo de pago (demo / dinero real). Los datos en caché dependen de ambos: al cambiar de usuario o de
/// modo se descartan y todo se pide de nuevo (cada modo tiene sus propios cobros y totales).
final userIdProvider = Provider<Object?>((ref) {
  StaleRefresh.reset();
  final id = ref.watch(sessionProvider.select((s) => s.valueOrNull?.user.id));
  final mode = ref.watch(appModeProvider);
  return (id, mode);
});

final localStoreProvider = Provider<LocalStore>((_) => const LocalStore());

/// El token y el cierre de sesión se leen al momento de cada petición (no al construir),
/// así no hay dependencia circular con la sesión.
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    getToken: () => ref.read(sessionProvider).valueOrNull?.token,
    onUnauthorized: () => ref.read(sessionProvider.notifier).expire(),
    getMode: () => ref.read(appModeProvider).name,
  );
});
