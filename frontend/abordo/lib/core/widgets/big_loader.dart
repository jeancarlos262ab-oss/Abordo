import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Girador grande negro (el de los mapas). Es el único indicador de carga de las esquinas.
class BigLoader extends StatelessWidget {
  const BigLoader({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox(
        width: 36,
        height: 36,
        child: Padding(
          padding: EdgeInsets.all(8),
          child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.ink),
        ),
      );
}
