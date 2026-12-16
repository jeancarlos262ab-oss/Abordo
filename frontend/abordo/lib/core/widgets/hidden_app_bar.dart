import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// AppBar escondido (alto cero, transparente): no ocupa espacio ni se ve, pero le dice al sistema cómo pintar la
/// barra de estado (hora, batería, señal). Se usa en las pantallas que dibujan su propia cabecera hasta arriba:
/// va con `extendBodyBehindAppBar: true` para que el contenido siga empezando en el borde de la pantalla.
///
/// [lightIcons]: iconos blancos (para fondos oscuros o portadas); si no, iconos oscuros (fondos claros o rosa).
PreferredSizeWidget hiddenAppBar({required bool lightIcons}) {
  return AppBar(
    toolbarHeight: 0,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    shadowColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    automaticallyImplyLeading: false,
    systemOverlayStyle: (lightIcons ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: lightIcons ? Brightness.light : Brightness.dark,
      statusBarBrightness: lightIcons ? Brightness.dark : Brightness.light, // iOS usa el valor contrario
    ),
  );
}
