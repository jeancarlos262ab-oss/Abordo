import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';

/// Una página que devolvió el servidor: los elementos, cuántos hay en total y si faltan más.
/// [meta] lleva cifras globales de la lista (p. ej. `activeCount`) que no dependen de la página.
class PageResult<T> {
  const PageResult({required this.items, required this.total, required this.hasMore, this.meta = const {}});
  final List<T> items;
  final int total;
  final bool hasMore;
  final Map<String, int> meta;
}

/// Lo que ya se cargó de una lista paginada.
class PagedState<T> {
  const PagedState({
    required this.items,
    required this.total,
    required this.hasMore,
    this.meta = const {},
    this.loadingMore = false,
    this.loadMoreFailed = false,
  });

  final List<T> items;

  /// Total en el servidor (no solo lo cargado).
  final int total;
  final bool hasMore;
  final Map<String, int> meta;

  /// Se está pidiendo la siguiente página.
  final bool loadingMore;

  /// La última petición de "cargar más" falló: no se reintenta sola, el usuario lo hace con el botón.
  final bool loadMoreFailed;

  PagedState<T> copyWith({List<T>? items, int? total, bool? hasMore, Map<String, int>? meta, bool? loadingMore, bool? loadMoreFailed}) => PagedState<T>(
        items: items ?? this.items,
        total: total ?? this.total,
        hasMore: hasMore ?? this.hasMore,
        meta: meta ?? this.meta,
        loadingMore: loadingMore ?? this.loadingMore,
        loadMoreFailed: loadMoreFailed ?? this.loadMoreFailed,
      );
}

/// Lista paginada con scroll infinito. Al invalidarla (`ref.invalidate`) se vuelve a pedir desde el principio, pero
/// conservando cuántos elementos ya se habían cargado (hasta [maxRefresh]) para que la lista no "salte" al editar uno.
abstract class PagedNotifier<T> extends AsyncNotifier<PagedState<T>> {
  /// Tamaño de cada página.
  static const pageSize = 30;

  /// Máximo que acepta el servidor por petición.
  static const maxRefresh = 100;

  Future<PageResult<T>> fetchPage(int offset, int limit);

  int _epoch = 0; // cada reconstrucción lo sube: una página que llega tarde de una carga anterior se descarta
  int _loaded = 0;

  @override
  Future<PagedState<T>> build() async {
    ref.watch(userIdProvider);
    final epoch = ++_epoch;
    final p = await fetchPage(0, _loaded.clamp(pageSize, maxRefresh).toInt());
    if (epoch == _epoch) _loaded = p.items.length;
    return PagedState<T>(items: p.items, total: p.total, hasMore: p.hasMore, meta: p.meta);
  }

  /// Pide la siguiente página y la agrega al final. No hace nada si ya se está cargando o no hay más.
  Future<void> loadMore() async {
    final cur = state.valueOrNull;
    if (cur == null || !cur.hasMore || cur.loadingMore) return;
    final epoch = _epoch;
    state = AsyncData(cur.copyWith(loadingMore: true, loadMoreFailed: false));
    try {
      final p = await fetchPage(cur.items.length, pageSize);
      if (epoch != _epoch) return;
      final now = state.valueOrNull ?? cur;
      final items = [...now.items, ...p.items];
      _loaded = items.length;
      state = AsyncData(now.copyWith(items: items, total: p.total, hasMore: p.hasMore, meta: p.meta, loadingMore: false));
    } catch (_) {
      if (epoch != _epoch) return;
      state = AsyncData((state.valueOrNull ?? cur).copyWith(loadingMore: false, loadMoreFailed: true));
    }
  }

  /// Carga todas las páginas que falten. Para selectores que necesitan la lista completa.
  Future<void> loadAll() async {
    while (true) {
      final before = state.valueOrNull;
      if (before == null || !before.hasMore || before.loadMoreFailed) return;
      await loadMore();
      final after = state.valueOrNull;
      if (after == null || after.items.length <= before.items.length) return;
    }
  }
}
