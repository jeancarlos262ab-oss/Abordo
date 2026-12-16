import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_mode.dart';

/// Raíz de la app que sabe reiniciarla: descarta TODO el estado (proveedores, caché, pantallas abiertas) y la arranca de
/// nuevo con el modo indicado, igual que cerrarla y abrirla. La sesión no se pierde: se vuelve a leer del almacenamiento.
class AppRestart extends StatefulWidget {
  const AppRestart({super.key, required this.initialMode, required this.child});

  final AppMode initialMode;
  final Widget child;

  /// Reinicia la app con [mode]. Hay que guardar el modo antes (`saveAppMode`) para que sobreviva si la app se cierra.
  static void restart(BuildContext context, AppMode mode) => context.findAncestorStateOfType<_AppRestartState>()?._restart(mode);

  @override
  State<AppRestart> createState() => _AppRestartState();
}

class _AppRestartState extends State<AppRestart> {
  late AppMode _mode = widget.initialMode;
  Key _generation = UniqueKey();

  void _restart(AppMode mode) => setState(() {
        _mode = mode;
        _generation = UniqueKey(); // clave nueva = árbol nuevo = ProviderScope nuevo
      });

  @override
  Widget build(BuildContext context) => KeyedSubtree(
        key: _generation,
        child: ProviderScope(overrides: [initialAppModeProvider.overrideWithValue(_mode)], child: widget.child),
      );
}
