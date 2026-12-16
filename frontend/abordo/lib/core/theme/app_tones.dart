import 'package:flutter/material.dart';

import '../state/dark_background.dart';
import 'app_colors.dart';

/// Tonos de la interfaz. La idea: el contenido vive directo sobre el fondo de la pantalla
/// (nada de tarjetas blancas); lo que necesita destacar usa una superficie de tinta oscura.
extension AppTones on BuildContext {
  AppPalette get _p => palette;

  bool get isDarkTheme => Theme.of(this).brightness == Brightness.dark;

  /// Color de texto principal (tinta en claro, blanco cálido en oscuro).
  Color get inkColor => _p.text;

  /// La tinta con transparencia: sirve para rellenos suaves y líneas sobre el fondo.
  Color inkAt(double opacity) => _p.text.withOpacity(opacity);

  /// Línea fina de separación entre filas.
  Color get hairline => _p.text.withOpacity(.14);

  /// Superficie oscura para lo más importante de la pantalla (cifra del día, barra inferior).
  Color get panelColor => isDarkTheme ? _p.card : AppColors.ink;

  /// Relleno intenso para franjas y menús: rosa más fuerte que el fondo en claro, gris oscuro cuando el fondo es gris
  /// (antes quedaba igual que el fondo) y la tarjeta oscura en el tema oscuro.
  Color get strongFill {
    if (isDarkTheme) return _p.card;
    if (darkBackground.value) return const Color(0xFF8E8A8C);
    return Color.lerp(_p.background, AppColors.roseButton, .5)!;
  }

  /// Todos los botones: fondo negro con texto e iconos blancos.
  /// En el modo oscuro (fondo negro) son grises con texto negro.
  Color get buttonBg => isDarkTheme ? AppColors.gray : AppColors.ink;
  Color get buttonFg => isDarkTheme ? AppColors.ink : Colors.white;
}
