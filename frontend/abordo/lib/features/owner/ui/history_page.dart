import 'package:flutter/material.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import '../../../core/theme/app_tones.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/page_scaffold.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'owner_widgets.dart';
import '../../../core/theme/app_icons.dart';

/// Cada cobro del día con unidad, chofer y hora. Se trae por páginas: "Cargar más" agrega los siguientes.
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key, required this.day});
  final String day;

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  static const _pageSize = 50;

  final _items = <HistoryItem>[];
  int _total = 0;
  bool _hasMore = false;
  bool _loading = true; // primera carga
  bool _loadingMore = false;
  Object? _error; // error de la primera carga
  bool _moreFailed = false; // error al traer más: se conserva lo ya cargado

  @override
  void initState() {
    super.initState();
    _loadFirst();
  }

  Future<void> _loadFirst() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final h = await ref.read(ownerRepositoryProvider).history(widget.day, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(h.items);
        _total = h.total;
        _hasMore = h.hasMore;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final h = await ref.read(ownerRepositoryProvider).history(widget.day, offset: _items.length, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _items.addAll(h.items);
        _total = h.total;
        _hasMore = h.hasMore;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final loaded = !_loading && _error == null;
    return PageScaffold(
      title: 'Cobros del día',
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(AppDates.longDay(widget.day), style: text.headlineMedium?.copyWith(color: context.inkColor)),
          const SizedBox(height: 4),
          Text(
            !loaded ? 'Cargando…' : '$_total ${_total == 1 ? 'cobro' : 'cobros'}',
            style: text.bodyLarge?.copyWith(color: context.palette.muted),
          ),
        ],
      ),
      child: _loading
          ? const LoadingView()
          : _error != null
              ? MessageView(icon: AppIcons.wifiSlash, message: friendlyError(_error!), onAction: _loadFirst)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_items.isEmpty)
                      const MessageView(face: AjoloteVariant.dueno, icon: AppIcons.receiptOutlined, message: 'No hubo cobros este día.')
                    else
                      Column(
                        children: [
                          for (var i = 0; i < _items.length; i++) ...[
                            if (i > 0) const OwnerDivider(),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(color: p.success.withOpacity(.16), shape: BoxShape.circle),
                                    child: Icon(AppIcons.check, size: 22, color: p.success),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(Money.format(_items[i].amountCents), style: tabular(text.titleLarge)),
                                        Text('${_items[i].unitLabel}, ${_items[i].driverName}', style: text.bodyMedium?.copyWith(color: p.muted)),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(AppDates.time(_items[i].paidAt), style: text.labelMedium?.copyWith(color: p.muted)),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    if (_hasMore) ...[
                      const SizedBox(height: 12),
                      if (_loadingMore)
                        const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5)))
                      else
                        Center(
                          child: TextButton.icon(
                            onPressed: _loadMore,
                            icon: Icon(_moreFailed ? AppIcons.refresh : AppIcons.caretDown, size: 20),
                            label: Text(_moreFailed ? 'No se pudo cargar. Reintentar' : 'Cargar más (${_items.length} de $_total)'),
                          ),
                        ),
                    ],
                  ],
                ),
    );
  }
}
