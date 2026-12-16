import 'package:flutter/material.dart';

import '../state/dark_background.dart';

/// Colores de marca (tokens.css de la landing de ABORDO). Son constantes de identidad:
/// no cambian con el tema. Para superficies, textos y estados usa [AppPalette] (`context.palette`).
abstract final class AppColors {
  static const ink = Color(0xFF161314);
  static const graphite = Color(0xFF3A3536);
  static const modeGray = Color(0xFF6E6A6B); // botón de modo en dinero real
  static const modeGrayLight = Color(0xFFB8B4B5);

  /// Fondo de las pantallas en modo oscuro (reemplaza al rosa). Es un gris medio a propósito: así los textos
  /// y botones, que no cambian, se siguen leyendo igual. Para oscurecerlo o aclararlo, cambia solo este valor.
  static const gray = Color(0xFFB0ACAE);

  /// Gris más claro que el fondo: solo para el círculo del icono en las pantallas vacías (MessageView).
  static const grayLight = Color(0xFFD4D1D3);

  /// Rosa de marca fijo: solo para dibujos (mascota, camiones) y datos que no deben cambiar con el modo.
  static const brandPink = Color(0xFFF7B5CD);
  static const brandPinkDeep = Color(0xFFE97FA7);
  static const brandRoseLight = Color(0xFFFBD3E2);

  /// Rellenos suaves en modo oscuro (los que en claro son rosa pálido): el mismo gris.
  static const darkSoft = gray;

  // Los colores de abajo son rosa en modo claro y gris en modo oscuro.
  static bool get _gray => darkBackground.value;
  static Color get pink => _gray ? gray : brandPink;
  static Color get pinkDeep => _gray ? gray : brandPinkDeep;

  /// Botón "Continuar": rosa oscuro en claro; en modo oscuro, un gris más oscuro que el fondo (si no, se pierde).
  static Color get continueButton => _gray ? const Color(0xFF8E8A8C) : brandPinkDeep;

  /// Borde que gira del botón demo / dinero real: verde sólido que contrasta con el rosa. En modo oscuro es un verde
  /// más profundo para que se note sobre el fondo gris.
  static Color get modeBorder => _gray ? const Color(0xFF0B4F3A) : const Color(0xFF1FA97A);

  /// Fondo y líneas de la trama de ajolotes de la cabecera de ajustes, en claro y en oscuro.
  static Color get panel => _gray ? const Color(0xFFC6C2C4) : brandRoseLight;
  static Color get patternInk => _gray ? const Color(0xFF4A1830) : brandPinkDeep;
  static double get patternOpacity => _gray ? .09 : .22;

  /// Asfalto de la portada (el de la carretera de día).
  static const road = Color(0xFF231F20);

  /// Rosa de Inter Miami (#F7B5CD): botones, iconos activos y acentos. Siempre con texto negro encima.
  static Color get rose => _gray ? gray : brandPink;
  static Color get roseLight => _gray ? darkSoft : brandRoseLight;

  /// Rosa Miami un poco más oscuro, para botones sobre el fondo rosa de las pantallas (se nota la diferencia).
  static Color get roseButton => _gray ? gray : const Color(0xFFEC96B8);

  static Color get success => _gray ? const Color(0xFF9C989A) : const Color(0xFFB4155A); // rosa profundo (antes verde); en oscuro, gris visible sobre negro
  static const danger = Color(0xFF7A0F3A); // rosa vino (antes rojo)

  /// Líneas de ruta sobre el mapa: en gris claro no se verían, así que en modo oscuro van en grafito.
  static Color get routeLine => _gray ? graphite : brandPink;

  /// Versiones claras para usar encima de fondos oscuros (hero, snackbars).
  static Color get successBright => _gray ? gray : const Color(0xFFFF8FB8);
  static Color get dangerBright => _gray ? gray : const Color(0xFFFF6B9A);
}

/// Colores semánticos que sí cambian entre tema claro y oscuro.
/// Se leen con `context.palette`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.card,
    required this.field,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.muted,
    required this.success,
    required this.successSoft,
    required this.danger,
    required this.dangerSoft,
    required this.accent,
    required this.accentSoft,
    required this.switchOff,
    required this.shadow,
  });

  /// Fondo de pantalla.
  final Color background;

  /// Superficie elevada (tarjetas, hojas, diálogos, campos).
  final Color card;

  /// Superficie hundida (pistas de barras, chips neutros, botones secundarios).
  final Color field;

  /// Línea fina de tarjetas y separadores.
  final Color border;

  /// Borde de campos de texto (debe verse con claridad).
  final Color borderStrong;

  final Color text;
  final Color muted;

  final Color success;
  final Color successSoft;
  final Color danger;
  final Color dangerSoft;

  /// Rosa de marca apto para el tema (más profundo en claro).
  final Color accent;
  final Color accentSoft;

  final Color switchOff;
  final Color shadow;

  static const light = AppPalette(
    background: Color(0xFFF7B5CD),
    card: Color(0xFFFFFFFF),
    field: Color(0xFFFBD3E2),
    border: Color(0xFFEFC6D6),
    borderStrong: Color(0xFFC9B5BF),
    text: Color(0xFF161314),
    muted: Color(0xFF4A4346),
    success: Color(0xFFB4155A),
    successSoft: Color(0xFFFBD3E2),
    danger: Color(0xFF7A0F3A),
    dangerSoft: Color(0xFFF2A0BE),
    accent: Color(0xFF231F20),
    accentSoft: Color(0xFFFBD3E2),
    switchOff: Color(0xFFC9C2C5),
    shadow: Color(0x1AD94F86),
  );

  /// Modo oscuro de los ajustes: todo lo que en claro es rosa pasa a gris. El negro y el blanco no cambian.
  static const gray = AppPalette(
    background: AppColors.gray,
    card: Color(0xFFFFFFFF),
    field: AppColors.darkSoft,
    border: Color(0xFF99959A),
    borderStrong: Color(0xFF7D797B),
    text: Color(0xFF161314),
    muted: Color(0xFF353132),
    success: AppColors.graphite,
    successSoft: AppColors.darkSoft,
    danger: Color(0xFF7A0F3A),
    dangerSoft: AppColors.darkSoft,
    accent: Color(0xFF231F20),
    accentSoft: AppColors.darkSoft,
    switchOff: Color(0xFF8C888A),
    shadow: Color(0x00000000),
  );

  /// Modo oscuro real: fondo del asfalto de noche (#110F10) y grises para todo lo demás (texto, tarjetas, bordes, acentos).
  static const dark = AppPalette(
    background: Color(0xFF110F10), // el asfalto de noche de la ciudad, fijo
    card: Color(0xFF1C191A),
    field: Color(0xFF282526),
    border: Color(0xFF332F30),
    borderStrong: Color(0xFF6E6A6B),
    text: Color(0xFFD4D1D3),
    muted: Color(0xFF9C989A),
    success: Color(0xFFB0ACAE),
    successSoft: Color(0xFF282526),
    danger: Color(0xFFCFA3B1),
    dangerSoft: Color(0xFF2E2528),
    accent: Color(0xFFB0ACAE),
    accentSoft: Color(0xFF2E2B2C),
    switchOff: Color(0xFF3A3637),
    shadow: Color(0x00000000),
  );

  /// Borde de los contenedores: tinta al 32 %, igual que las pantallas del dueño (sin relleno blanco).
  Color get outline => text.withOpacity(.32);

  @override
  AppPalette copyWith({Color? background, Color? card}) => AppPalette(
        background: background ?? this.background,
        card: card ?? this.card,
        field: field,
        border: border,
        borderStrong: borderStrong,
        text: text,
        muted: muted,
        success: success,
        successSoft: successSoft,
        danger: danger,
        dangerSoft: dangerSoft,
        accent: accent,
        accentSoft: accentSoft,
        switchOff: switchOff,
        shadow: shadow,
      );

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      background: l(background, other.background),
      card: l(card, other.card),
      field: l(field, other.field),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      success: l(success, other.success),
      successSoft: l(successSoft, other.successSoft),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
      accent: l(accent, other.accent),
      accentSoft: l(accentSoft, other.accentSoft),
      switchOff: l(switchOff, other.switchOff),
      shadow: l(shadow, other.shadow),
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}
