import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';

/// Logo de un banco, cargado de `assets/banks/<nombre>.png` (declara la carpeta en pubspec.yaml).
/// Si falta el PNG o el banco es "Otro", muestra un círculo neutro con su inicial o un icono de
/// banco, para que la fila nunca quede rota.
class BankLogo extends StatelessWidget {
  const BankLogo({super.key, required this.bank, this.size = 22});
  final String bank;
  final double size;

  /// "Mercado Pago" -> "mercado_pago", "Nu" -> "nu".
  static String slugOf(String bank) =>
      bank.toLowerCase().trim().replaceAll(RegExp(r'[áàä]'), 'a').replaceAll(RegExp(r'[éèë]'), 'e').replaceAll(RegExp(r'[íìï]'), 'i').replaceAll(RegExp(r'[óòö]'), 'o').replaceAll(RegExp(r'[úùü]'), 'u').replaceAll(RegExp(r'[^a-z0-9]+'), '_');

  static String assetOf(String bank) => 'assets/banks/${slugOf(bank)}.png';

  @override
  Widget build(BuildContext context) {
    final fallback = _Fallback(bank: bank, size: size);
    if (bank == 'Otro') return fallback;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .22),
          child: Image.asset(
            assetOf(bank),
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => fallback,
          ),
        ),
      ),
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({required this.bank, required this.size});
  final String bank;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.ink.withOpacity(.1)),
      child: bank == 'Otro'
          ? Icon(AppIcons.bank, size: size * .6, color: AppColors.ink)
          : Text(
              bank.isEmpty ? '?' : bank[0].toUpperCase(),
              style: TextStyle(fontSize: size * .52, fontWeight: FontWeight.w800, color: AppColors.ink, height: 1),
            ),
    );
  }
}
