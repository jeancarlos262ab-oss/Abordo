import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Contenedor base de la app: franja de fondo blanco, sin contorno ni esquinas redondeadas, que se
/// pega a los lados de la ventana (se sale del margen de la pantalla). Si recibe `onTap` se vuelve
/// un botón accesible con ripple.
///
/// [color] y [radius] se conservan por compatibilidad con quien ya los pasa, pero se ignoran: todos
/// los contenedores se ven igual. Con [bleed] = false no se sale del margen (para uso dentro de otro
/// contenedor).
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.radius = 0,
    this.shadow = true,
    this.semanticLabel,
    this.bleed = true,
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
    final card = DecoratedBox(
      decoration: BoxDecoration(color: p.card),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
    Widget result = onTap == null && semanticLabel == null
        ? card
        : Semantics(button: onTap != null, label: semanticLabel, container: true, child: card);
    if (!bleed) return result;
    // Pegado a los lados de la ventana: ancho = el de la pantalla, centrado sobre el espacio que le toca.
    final screen = MediaQuery.sizeOf(context).width;
    return LayoutBuilder(
      builder: (context, c) {
        if (!c.hasBoundedWidth || c.maxWidth <= 0 || c.maxWidth >= screen) return result;
        return FractionallySizedBox(widthFactor: screen / c.maxWidth, child: result);
      },
    );
  }
}

/// Título de sección sobre fondo de pantalla: pequeño, en mayúsculas y con aire.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {super.key, this.trailing, this.color});
  final String label;

  /// Color del texto; por defecto el gris de la paleta.
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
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
