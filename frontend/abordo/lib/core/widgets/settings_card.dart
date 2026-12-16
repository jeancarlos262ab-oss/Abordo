import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/app_tones.dart';

/// Contenedor de las filas de ajustes, con una línea fina entre ellas. Es un [Material] para que la onda al
/// tocar se vea encima del relleno.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: context.isDarkTheme ? context.palette.card : AppColors.panel,
        borderRadius: BorderRadius.circular(Dimens.rXl),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: context.hairline),
                children[i],
              ],
            ],
          ),
        ),
      );
}
