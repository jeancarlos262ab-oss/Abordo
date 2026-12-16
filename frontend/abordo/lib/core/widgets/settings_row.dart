import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../theme/app_colors.dart';
import '../theme/app_tones.dart';

/// Fila de ajustes, sin tarjetas ni contornos: icono a la izquierda, título y una línea
/// de apoyo debajo. Todas las pantallas de ajustes se arman apilando estas filas.
///
/// * [onTap] null: la fila solo informa (no se pinta como botón).
/// * [trailing]: algo a la derecha, p. ej. un `Switch`.
/// * [toggled]: si la fila es un interruptor, para que el lector de pantalla diga si está activo.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.iconColor,
    this.danger = false,
    this.toggled,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? iconColor;
  final bool danger;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = danger ? context.palette.danger : context.inkColor;
    final sub = subtitle;
    return Semantics(
      button: onTap != null && toggled == null,
      toggled: toggled,
      label: sub == null ? title : '$title. $sub',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(Dimens.rMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: Align(alignment: Alignment.centerLeft, child: Icon(icon, size: 26, color: iconColor ?? color)),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: text.titleMedium?.copyWith(color: color)),
                      if (sub != null) ...[
                        const SizedBox(height: 2),
                        Text(sub, style: text.bodyMedium?.copyWith(color: context.palette.muted)),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
