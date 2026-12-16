import 'package:flutter/material.dart';

import '../state/dark_background.dart';
import 'settings_row.dart';

/// Fila "Modo oscuro" para las pantallas de configuración: un interruptor que cambia todo lo rosa a gris.
class DarkModeRow extends StatelessWidget {
  const DarkModeRow({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: darkBackground,
      builder: (context, dark, _) => SettingsRow(
        icon: dark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
        title: 'Modo oscuro',
        subtitle: dark ? 'Fondo negro' : 'Fondo rosa',
        toggled: dark,
        onTap: () => setDarkBackground(!dark),
        trailing: ExcludeSemantics(child: Switch(value: dark, onChanged: (v) => setDarkBackground(v))),
      ),
    );
  }
}
