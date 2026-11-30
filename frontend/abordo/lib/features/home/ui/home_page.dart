import 'dart:async';

import 'package:animated_background/animated_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/cover_scene.dart';
import '../../../core/state/weather_controller.dart';
import '../../../core/utils/motion.dart';
import '../../../core/widgets/cover_image.dart';
import '../../../core/widgets/fade_slide_in.dart';
import '../../../core/widgets/logo.dart';
import '../../../core/widgets/route_map.dart';
import '../../auth/state/session_controller.dart';
import '../../passenger/state/passenger_providers.dart';
import '../../passenger/ui/passenger_shell.dart';
import '../../passenger/ui/trip_page.dart';
import '../../passenger/ui/unit_entry_page.dart';
import '../../../core/theme/app_icons.dart';

/// Primera pantalla. La cabecera dice la idea (pagar con CoDi); abajo, la acción más usada
/// —pagar el pasaje, sin cuenta— destacada, y el acceso de chofer y dueño como filas.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  // El fondo es el asfalto de la carretera donde va el bus: cambia con la hora y el clima igual que
  // la portada (con lluvia, el mismo filtro azul que se le pone a la calle).
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {}); // el color se recalcula en build con la hora actual
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  /// Abre [page] y, al volver, revisa si hay un viaje en curso (pagó o finalizó mientras estaba dentro).
  Future<void> _open(BuildContext context, Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) ref.invalidate(activeTripProvider);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final coverH = 170.0 + top;
    final name = ref.watch(sessionProvider).valueOrNull?.user.firstName ?? '';
    // Viaje pagado y sin finalizar: en lugar de volver a pagar, el botón lleva al estado del viaje.
    final tripAsync = ref.watch(activeTripProvider);
    final trip = tripAsync.valueOrNull;
    final checkingTrip = tripAsync.isLoading && !tripAsync.hasValue; // aún no se sabe si hay viaje: no dejar pagar dos veces
    final road = CoverScene.at(DateTime.now(), weather: ref.watch(weatherProvider)).roadSeen;

    // Contenido centrado con el ancho máximo de la app y sus márgenes laterales.
    Widget centered(Widget child) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: Dimens.maxContentWidth),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: Dimens.pagePadding), child: child),
          ),
        );

    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: road),
      duration: const Duration(milliseconds: 2400),
      builder: (context, bg, child) => Scaffold(backgroundColor: bg ?? road, body: child),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: viewport.maxHeight),
              child: IntrinsicHeight(
                child: Stack(
            children: [
              // Portada: ilustración dibujada o la foto que el usuario eligió.
              Positioned(top: 0, left: 0, right: 0, height: coverH, child: const CoverImage(busScale: .75)),
              Positioned(
                top: top + 14,
                left: Dimens.pagePadding,
                right: Dimens.pagePadding,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name.isEmpty ? 'Hola,' : 'Hola, $name',
                            style: text.headlineMedium?.copyWith(color: Colors.white),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              const Icon(AppIcons.mapPin, size: 14, color: Colors.white),
                              const SizedBox(width: 6),
                              Flexible(child: Text('Paga tu pasaje con CoDi', style: text.bodyMedium?.copyWith(color: Colors.white), overflow: TextOverflow.ellipsis)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const CoverButton(),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.only(top: coverH + 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    centered(FadeSlideIn(child: _PayCard(onOpen: () => _open(context, const UnitEntryPage())))),
                    // El botón circular va arriba, pegado al contenedor de los pasos; el espacio que
                    // sobra queda debajo, antes de "Ver rutas" y "Mi cuenta".
                    const SizedBox(height: 16),
                    FadeSlideIn(
                      child: Center(
                        child: trip != null
                            ? _PayButton(
                                key: const ValueKey('trip'),
                                label: 'Ver estado\ndel viaje',
                                semantics: 'Ver estado del viaje',
                                icon: AppIcons.bus,
                                onOpen: () => _open(context, TripStatusPage(chargeId: trip.id)),
                              )
                            : _PayButton(
                                key: const ValueKey('pay'),
                                label: 'Pagar mi\npasaje',
                                semantics: 'Pagar mi pasaje',
                                icon: AppIcons.scan,
                                onOpen: checkingTrip ? null : () => _open(context, const UnitEntryPage()),
                              ),
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(height: 16),
                    // Las rutas se ven en el mapa completo, que se abre desde este botón.
                    centered(
                      SizedBox(
                        width: double.infinity,
                        height: Dimens.buttonHeight,
                        // Sin fondo y solo con contorno, como los botones secundarios de la app.
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).push(RouteMapPage.route(title: 'Rutas con CoDi')),
                          icon: const Icon(AppIcons.mapPin, size: 20),
                          label: const Text('Ver rutas que usan CoDi'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            side: const BorderSide(color: Colors.white, width: 1.4),
                            shape: const StadiumBorder(),
                            textStyle: text.labelLarge,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Dimens.pagePadding),
                    _AccountTile(bottomInset: bottom, onOpen: () => _open(context, const PassengerShell())),
                  ],
                ),
              ),
            ],
          ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bloque principal: sin fondo ni contorno, con el título y los tres pasos en columnas.
class _PayCard extends StatelessWidget {
  const _PayCard({required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    // Cada paso es una columna: número arriba, título y una línea de apoyo, todo centrado.
    Widget step(String n, String title, String detail) => Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(n, style: text.headlineMedium?.copyWith(color: AppColors.roseLight, fontWeight: FontWeight.w800, height: 1.1)),
            const SizedBox(height: 6),
            Text(title, textAlign: TextAlign.center, style: text.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700, height: 1.2)),
            const SizedBox(height: 4),
            Text(detail, textAlign: TextAlign.center, style: text.bodySmall?.copyWith(color: Colors.white70, height: 1.25)),
          ],
        );

    return Semantics(
      container: true,
      label: 'Paga tu pasaje en tres pasos. Uno: busca el código. Dos: escanéalo. Tres: paga con tu app del banco.',
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Paga tu pasaje en 3 pasos', textAlign: TextAlign.center, style: text.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, height: 1.15)),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: step('1', 'Busca el código', 'Junto a la puerta o cerca del chofer.')),
                const SizedBox(width: 8),
                Expanded(child: step('2', 'Escanéalo', 'Apunta la cámara al código.')),
                const SizedBox(width: 8),
                Expanded(child: step('3', 'Paga con tu banco', 'Confirma en tu app y listo.')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Botón circular grande de "Pagar mi pasaje" (o "Ver estado del viaje" con un viaje en curso),
/// fuera del contenedor de los pasos.
/// Cada 5 segundos le pasa un destello tipo espejo para invitar a tocarlo.
class _PayButton extends StatefulWidget {
  const _PayButton({super.key, required this.onOpen, required this.label, required this.semantics, required this.icon});
  final VoidCallback? onOpen;
  final String label;
  final String semantics;
  final IconData icon;

  @override
  State<_PayButton> createState() => _PayButtonState();
}

class _PayButtonState extends State<_PayButton> with SingleTickerProviderStateMixin {
  /// Un ciclo dura 5 s; el destello ocupa solo el primer tramo y el resto queda quieto.
  late final AnimationController _shine = AnimationController(vsync: this, duration: const Duration(seconds: 5));

  @override
  void initState() {
    super.initState();
    _shine.repeat();
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final still = reduceMotion(context);
    final semantics = widget.semantics;
    // Grande: casi dos tercios del ancho de la pantalla (entre 210 y 270 px).
    final size = (MediaQuery.sizeOf(context).width * .64).clamp(210.0, 270.0).toDouble();
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: [
            Positioned.fill(
              child: FilledButton(
                onPressed: widget.onOpen == null
                    ? null
                    : () {
                        HapticFeedback.lightImpact();
                        widget.onOpen!();
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.rose,
                  foregroundColor: AppColors.ink,
                  elevation: 0,
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.icon, size: size * .3),
                    SizedBox(height: size * .04),
                    Text(widget.label, textAlign: TextAlign.center, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.1)),
                  ],
                ),
              ),
            ),
            if (!still)
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipOval(
                    child: AnimatedBuilder(
                      animation: _shine,
                      builder: (_, __) {
                        // 0 → 1 durante el primer 18 % del ciclo (~0.9 s); después no se ve.
                        final p = Curves.easeInOut.transform((_shine.value / .18).clamp(0.0, 1.0));
                        if (_shine.value > .18) return const SizedBox.shrink();
                        final dx = -size * .7 + p * size * 1.9;
                        return Transform.translate(
                          offset: Offset(dx, 0),
                          child: Transform.rotate(
                            angle: .5,
                            // OverflowBox: la franja es más alta que el círculo para cubrirlo de punta a punta.
                            child: OverflowBox(
                              minWidth: 0,
                              minHeight: 0,
                              maxWidth: 46,
                              maxHeight: size * 2,
                              child: Container(
                                width: 46,
                                height: size * 2,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [Colors.white.withOpacity(0), Colors.white.withOpacity(.65), Colors.white.withOpacity(0)],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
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

/// Sección "Mi cuenta" al fondo de la app: franja rosa sólida de lado a lado (sin márgenes), baja,
/// con partículas animadas (paquete animated_background), el perfil en círculo negro y la flecha
/// en círculo blanco. Llega hasta el borde inferior; [bottomInset] es la zona segura del teléfono.
class _AccountTile extends StatefulWidget {
  const _AccountTile({required this.onOpen, this.bottomInset = 0});
  final VoidCallback onOpen;
  final double bottomInset;

  @override
  State<_AccountTile> createState() => _AccountTileState();
}

class _AccountTileState extends State<_AccountTile> with TickerProviderStateMixin {
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final still = reduceMotion(context);
    final row = Padding(
      padding: EdgeInsets.fromLTRB(Dimens.pagePadding, 10, Dimens.pagePadding, 10 + widget.bottomInset),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
            child: const Icon(AppIcons.user, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text('Mi cuenta', style: text.titleMedium?.copyWith(color: AppColors.ink, fontWeight: FontWeight.w800))),
          Container(
            width: 30,
            height: 30,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            child: const Icon(Icons.arrow_forward_rounded, color: AppColors.ink, size: 18),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      label: 'Mi cuenta. Vincula tu pago, mira tu historial o cierra sesión.',
      excludeSemantics: true,
      child: Material(
        color: AppColors.rose,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onOpen();
          },
          // El contenido manda el alto; las partículas van detrás y se estiran a su tamaño.
          child: ClipRect(
            child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              if (!still)
                Positioned.fill(
                  child: AnimatedBackground(
                    vsync: this,
                    behaviour: RandomParticleBehaviour(
                      options: const ParticleOptions(
                        baseColor: Colors.white,
                        spawnMinRadius: 2,
                        spawnMaxRadius: 6,
                        spawnMinSpeed: 6,
                        spawnMaxSpeed: 18,
                        minOpacity: .15,
                        maxOpacity: .5,
                        particleCount: 24,
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              row,
            ],
          ),
          ),
        ),
      ),
    );
  }
}
