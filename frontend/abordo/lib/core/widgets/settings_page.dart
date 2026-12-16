import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'ajolote_pattern.dart';

/// Marca un hijo de [SettingsPage] que debe ir pegado a los bordes de la ventana (sin margen lateral).
class SettingsFullBleed extends StatelessWidget {
  const SettingsFullBleed({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Pantalla de ajustes: la cabecera va de orilla a orilla hasta arriba y las filas debajo, con margen.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.header, required this.children, this.variant = AjoloteVariant.pasajero});
  final Widget? header;
  /// Cara de la trama según el rol; debe ser la misma que la de la cabecera.
  final AjoloteVariant variant;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (Theme.of(context).brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent),
      child: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              header ?? SizedBox(height: top),
              // Una barra de orilla a orilla va pegada a la cabecera, sin hueco arriba.
              if (children.isEmpty || children.first is! SettingsFullBleed) const SizedBox(height: 8),
              // Lo marcado con [SettingsFullBleed] va de orilla a orilla, sin el margen lateral de las filas.
              for (final child in children)
                child is SettingsFullBleed ? child : Padding(padding: const EdgeInsets.symmetric(horizontal: Dimens.pagePadding), child: child),
            ],
          ),
          // Franja fija tras la hora y la batería, para que las filas no pasen por debajo al deslizar.
          if (header != null) Positioned(top: 0, left: 0, right: 0, height: top, child: AjolotePattern(variant: variant)),
        ],
      ),
    );
  }
}
