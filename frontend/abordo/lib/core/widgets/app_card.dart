import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Contenedor base de la app: sin relleno, solo con el borde de siempre (`palette.outline`) y esquinas
/// redondeadas, igual que el resto de contenedores. Respeta el margen de la pantalla. Si recibe `onTap`
/// se vuelve un botón accesible con ripple.
///
/// [color], [shadow] y [bleed] se conservan por compatibilidad con quien ya los pasa, pero se ignoran.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.radius = Dimens.rLg,
    this.shadow = true,
    this.semanticLabel,
    this.bleed = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final double radius;
  final bool shadow;
  final String? semanticLabel;
  final bool bleed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: p.outline),
    );
    final card = Material(
      color: Colors.transparent,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
    return onTap == null && semanticLabel == null
        ? card
        : Semantics(button: onTap != null, label: semanticLabel, container: true, child: card);
  }
}

/// Título de sección sobre fondo de pantalla: pequeño, en mayúsculas y con aire.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {super.key, this.trailing, this.color, this.gap = 12});

  /// Espacio bajo el título.
  final double gap;
  final String label;

  /// Color del texto; por defecto el gris de la paleta.
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(label.toUpperCase(), style: text.labelSmall?.copyWith(color: color ?? context.palette.muted)),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Baldosa redondeada con un icono dentro. Se usa en filas y encabezados de tarjeta.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, this.size = 48, this.background, this.foreground});
  final IconData icon;
  final double size;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: background ?? AppColors.rose, borderRadius: BorderRadius.circular(size * .3)),
        child: Icon(icon, size: size * .5, color: foreground ?? AppColors.ink),
      ),
    );
  }
}
