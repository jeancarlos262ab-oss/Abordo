import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/utils/stale_refresh.dart';
import '../../../core/widgets/tab_shell.dart';
import '../state/owner_providers.dart';
import 'drivers_tab.dart';
import 'settings_tab.dart';
import 'today_tab.dart';
import 'units_tab.dart';

/// Estructura del dueño: barra superior compacta con el título de la pestaña y, abajo, una barra
/// flotante oscura donde la pestaña activa se abre en una píldora rosa con su nombre.
class OwnerShell extends ConsumerStatefulWidget {
  const OwnerShell({super.key});

  @override
  ConsumerState<OwnerShell> createState() => _OwnerShellState();
}

class _OwnerShellState extends ConsumerState<OwnerShell> {
  int _index = 0;

  /// Qué tanto crece el texto de las pestañas del dueño respecto al tema base (cuerpo 14 → ~16).
  static const _textScale = 1.15;

  /// Cambia de pestaña sin pedir nada si los datos en caché son recientes; si ya están viejos,
  /// se actualizan en segundo plano (la pantalla no se vacía).
  void _go(int i) {
    switch (i) {
      case 1:
        StaleRefresh.touch(ref, unitsProvider);
      case 2:
        StaleRefresh.touch(ref, driversProvider);
      case 3:
        StaleRefresh.touch(ref, settingsProvider);
    }
    setState(() => _index = i);
  }

  static const _tabs = [
    NavTab('Hoy', AppIcons.chartOutlined, AppIcons.chart),
    NavTab('Unidades', AppIcons.busOutlined, AppIcons.bus),
    NavTab('Choferes', AppIcons.groupsOutlined, AppIcons.groups),
    NavTab('Ajustes', AppIcons.settingsOutlined, AppIcons.settings),
  ];

  Widget _body() => switch (_index) {
        0 => const TodayTab(),
        1 => const UnitsTab(),
        2 => const DriversTab(),
        _ => const SettingsTab(),
      };

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(ownerTabRequestProvider, (_, i) {
      if (i == null) return;
      ref.read(ownerTabRequestProvider.notifier).state = null;
      _go(i);
    });
    // Todas las pestañas llevan la barra superior al color del fondo.
    // El contenido de las pestañas va con el texto más grande; la barra de navegación (TabShell) conserva su tamaño.
    final theme = Theme.of(context);
    final bigger = theme.copyWith(textTheme: theme.textTheme.apply(fontSizeFactor: _textScale));
    return TabShell(tabs: _tabs, index: _index, onSelect: _go, selectedFraction: .38, bare: _index == 3, body: Theme(data: bigger, child: _body()));
  }
}
