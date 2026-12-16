import 'package:flutter/material.dart';
import '../theme/app_fonts.dart';

/// Ruta del logo de la app (PNG solo con texto). Declarar en pubspec.yaml: `- assets/logo/logo.png`.
const logoAsset = 'assets/logo/logo.png';

/// Filtro del logo: rosa oscuro (el rosa profundo de la marca) que se lleva con el rosa de fondo.
const logoTint = Color(0xFFE96E8E);

/// Filtro del logo en modo oscuro: rosa casi negro.
const logoTintDark = Color(0xFF4A1830);

/// El logo teñido de [logoTint]; [fallback] se muestra si el PNG no está.
Widget tintedLogo({required double height, required Widget fallback}) => ColorFiltered(
      // Siempre el mismo rosa del modo claro, también en modo oscuro.
      colorFilter: const ColorFilter.mode(logoTint, BlendMode.srcIn),
      child: Image.asset(logoAsset, height: height, fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallback),
    );

/// Logotipo de la app: la imagen [logoAsset]. Si el archivo no está, cae al texto ABORDO.
/// [size] es la altura base del logo (la misma que tenía el texto).
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 28, this.color});
  final double size;

  /// Solo se usa en el texto de respaldo; el PNG conserva sus colores.
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
        header: true,
        label: 'ABORDO',
        child: ExcludeSemantics(
          child: tintedLogo(
            height: size * 1.3,
            fallback: Text(
              'ABORDO',
              style: TextStyle(
                fontFamily: AppFonts.display,
                fontSize: size,
                fontWeight: FontWeight.w900,
                letterSpacing: size * .14,
                color: color ?? Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ),
      );
}
