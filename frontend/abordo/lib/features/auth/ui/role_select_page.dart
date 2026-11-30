import 'package:animated_background/animated_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/motion.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/fade_slide_in.dart';
import '../../../core/widgets/logo.dart';
import '../../../core/widgets/mascot.dart';
import '../domain/session.dart';
import 'login_page.dart';

/// Primera pantalla: ¿cómo vas a entrar? Usuario, chofer o dueño; cada uno lleva a su propio login.
class RoleSelectPage extends StatefulWidget {
  const RoleSelectPage({super.key});

  @override
  State<RoleSelectPage> createState() => _RoleSelectPageState();
}

class _RoleSelectPageState extends State<RoleSelectPage> with TickerProviderStateMixin {
  void _open(BuildContext context, Role role) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LoginPage(role: role)));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: p.background,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
        child: Stack(
          children: [
            // Partículas rosa que flotan despacio detrás de todo (quietas con "Reducir movimiento").
            if (!reduceMotion(context))
              Positioned.fill(
                child: AnimatedBackground(
                  vsync: this,
                  behaviour: RandomParticleBehaviour(
                    options: const ParticleOptions(
                      baseColor: AppColors.roseButton,
                      spawnMinRadius: 2,
                      spawnMaxRadius: 7,
                      spawnMinSpeed: 6,
                      spawnMaxSpeed: 18,
                      minOpacity: .18,
                      maxOpacity: .5,
                      particleCount: 36,
                    ),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Dimens.maxContentWidth),
              child: Column(
                children: [
                  // Mascota, logo y pregunta: ocupan el espacio de arriba, centrados.
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, viewport) => SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: Dimens.pagePadding, vertical: 20),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: viewport.maxHeight - 40),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Center(child: Mascot(height: 230)),
                              const SizedBox(height: 14),
                              Center(child: Logo(size: 30, color: AppColors.ink)),
                              const SizedBox(height: 8),
                              Text('¿Cómo vas a entrar?', textAlign: TextAlign.center, style: text.titleLarge?.copyWith(color: p.muted)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Botones fijos hasta abajo. Principal: usuario, negro y a todo el ancho.
                  // Chofer y dueño, con contorno, en dos columnas.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Dimens.pagePadding, 8, Dimens.pagePadding, Dimens.pagePadding),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FadeSlideIn(
                          child: AppButton(
                            label: 'Soy usuario',
                            icon: AppIcons.user,
                            onPressed: () => _open(context, Role.passenger),
                          ),
                        ),
                        const SizedBox(height: 10), // botones más pegados entre sí
                        Row(
                          children: [
                            Expanded(
                              child: AppButton(
                                label: 'Soy chofer',
                                icon: AppIcons.bus,
                                kind: ButtonKind.secondary,
                                onPressed: () => _open(context, Role.driver),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: AppButton(
                                label: 'Soy dueño',
                                icon: AppIcons.storefront,
                                kind: ButtonKind.secondary,
                                onPressed: () => _open(context, Role.owner),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
          ],
        ),
      ),
    );
  }
}
