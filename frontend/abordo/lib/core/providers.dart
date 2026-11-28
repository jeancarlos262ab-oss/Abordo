import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'network/api_client.dart';
import 'storage/local_store.dart';
import 'utils/stale_refresh.dart';
import '../features/auth/state/session_controller.dart';

/// Id del usuario con sesión. Los datos en caché dependen de él: al cambiar de usuario se descartan.
final userIdProvider = Provider<Object?>((ref) {
  StaleRefresh.reset();
  return ref.watch(sessionProvider.select((s) => s.valueOrNull?.user.id));
});

final localStoreProvider = Provider<LocalStore>((_) => const LocalStore());

/// El token y el cierre de sesión se leen al momento de cada petición (no al construir),
/// así no hay dependencia circular con la sesión.
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    getToken: () => ref.read(sessionProvider).valueOrNull?.token,
    onUnauthorized: () => ref.read(sessionProvider.notifier).expire(),
  );
});
