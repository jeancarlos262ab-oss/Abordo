import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../network/api_exception.dart';
import '../providers.dart';
import '../state/app_mode.dart';
import '../storage/local_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import 'dialogs.dart';

/// Llave del navegador de la app. El botón de modo vive POR ENCIMA del navegador (para verse en todas las pantallas),
/// así que sus hojas y diálogos se abren con el contexto del navegador y no con el suyo.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Avisa cuántos diálogos u hojas hay abiertos para que el botón de modo se esconda mientras tanto (no tape botones ni
/// quede por encima del diálogo). Se registra en `MaterialApp.navigatorObservers`.
class ModeFabObserver extends NavigatorObserver {
  static final ValueNotifier<int> _popups = ValueNotifier<int>(0);

  void _change(Route<dynamic>? route, int delta) {
    if (route is! PopupRoute) return;
    // Se difiere: la navegación puede ocurrir en medio de un build.
    scheduleMicrotask(() => _popups.value = (_popups.value + delta).clamp(0, 99));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _change(route, 1);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _change(route, -1);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _change(route, -1);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _change(oldRoute, -1);
    _change(newRoute, 1);
  }
}

final modeFabObserver = ModeFabObserver();

/// Aviso que va en los dos diálogos de cambio de modo: los datos solo se ven entre apps que estén en el mismo modo.
const _sameModeNote = 'Para que se vea la información, todas las apps (pasajero, chofer y dueño) deben estar en el mismo modo: '
    'todas en demo o todas en dinero real.';

/// Botón flotante presente en TODAS las pantallas para cambiar entre modo demo y dinero real.
/// Al tocarlo abre un diálogo para confirmar el cambio al otro modo.
/// Siempre es blanco con texto oscuro; lo que distingue un modo del otro es el texto y el icono ("DEMO" con el matraz,
/// "DINERO REAL" con el signo de pesos), para que nunca se confunda. El borde que gira es verde en ambos modos.
/// Se arrastra con el dedo a cualquier parte, pero nunca sale de la pantalla (ni queda bajo la barra de estado, la zona
/// segura o el borde): al soltarlo se pega al lado más cercano. Su posición se recuerda.
/// Se coloca en `MaterialApp.builder`, encima del navegador (no depende de ningún Scaffold).
class ModeFab extends ConsumerStatefulWidget {
  const ModeFab({super.key});

  @override
  ConsumerState<ModeFab> createState() => _ModeFabState();
}

class _ModeFabState extends ConsumerState<ModeFab> with SingleTickerProviderStateMixin {
  static const _posKey = 'mode_fab_pos';
  static const _margin = 8.0;
  static const _height = 48.0;
  static const _demoWidth = 128.0; // incluye el agarradero de puntitos
  static const _liveWidth = 188.0;
  static const _hintKey = 'mode_fab_hint_seen';

  // Posición como fracción del espacio disponible (0 = izquierda/arriba, 1 = derecha/abajo): así sigue dentro de los
  // límites aunque cambie el tamaño de la pantalla, la zona segura o el ancho del botón.
  double _fx = 1;
  double _fy = 0.72;

  /// Esquina superior izquierda en píxeles mientras el dedo lo arrastra; null = reposo.
  Offset? _drag;

  /// Borde que gira: avisa que es un botón. Un ciclo completo cada 2.6 s.
  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();

  /// Aviso de que se puede arrastrar: aparece solo la primera vez (se recuerda en el teléfono), el botón se
  /// bambolea y sale un globito. Se quita al tocarlo, arrastrarlo o a los 9 segundos.
  bool _hint = false;
  Timer? _hintTimer;

  /// Mientras revisa el servidor y reinicia la app, el botón se encoge a un círculo con un indicador de carga.
  bool _loading = false;

  @override
  void dispose() {
    _hintTimer?.cancel();
    _glow.dispose();
    super.dispose();
  }

  void _setLoading(bool v) {
    if (mounted && _loading != v) setState(() => _loading = v);
  }

  @override
  void initState() {
    super.initState();
    // Un reinicio de la app deja la cuenta de diálogos abiertos en cero.
    scheduleMicrotask(() => ModeFabObserver._popups.value = 0);
    _loadPosition();
    _maybeShowHint();
  }

  Future<void> _maybeShowHint() async {
    try {
      if (await const LocalStore().read(_hintKey) != null) return;
    } catch (_) {
      return; // sin almacenamiento no se insiste con el aviso
    }
    _hintTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(() => _hint = true);
      _hintTimer = Timer(const Duration(seconds: 9), _dismissHint);
    });
  }

  /// Quita el aviso y recuerda que ya se mostró.
  void _dismissHint() {
    _hintTimer?.cancel();
    if (_hint && mounted) setState(() => _hint = false);
    const LocalStore().write(_hintKey, '1').catchError((_) {});
  }

  Future<void> _loadPosition() async {
    final raw = await const LocalStore().read(_posKey);
    final parts = raw?.split(',');
    if (parts == null || parts.length != 2) return;
    final fx = double.tryParse(parts[0]);
    final fy = double.tryParse(parts[1]);
    if (fx == null || fy == null || !mounted) return;
    setState(() {
      _fx = fx.clamp(0.0, 1.0).toDouble();
      _fy = fy.clamp(0.0, 1.0).toDouble();
    });
  }

  Future<void> _savePosition() async {
    try {
      await const LocalStore().write(_posKey, '$_fx,$_fy');
    } catch (_) {
      // la posición es solo comodidad
    }
  }

  /// Zona donde puede estar la esquina superior izquierda del botón.
  Rect _bounds(BuildContext context, double width) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.viewPaddingOf(context);
    final minX = pad.left + _margin;
    final minY = pad.top + _margin;
    final maxX = size.width - pad.right - _margin - width;
    final maxY = size.height - pad.bottom - _margin - _height;
    return Rect.fromLTRB(minX, minY, maxX < minX ? minX : maxX, maxY < minY ? minY : maxY);
  }

  Offset _restingOffset(Rect b) => Offset(b.left + (b.right - b.left) * _fx, b.top + (b.bottom - b.top) * _fy);

  Offset _clamp(Offset o, Rect b) => Offset(o.dx.clamp(b.left, b.right).toDouble(), o.dy.clamp(b.top, b.bottom).toDouble());

  void _onPanStart(Rect b) {
    _dismissHint();
    setState(() => _drag = _restingOffset(b));
  }

  void _onPanUpdate(DragUpdateDetails d, Rect b) => setState(() => _drag = _clamp((_drag ?? _restingOffset(b)) + d.delta, b));

  void _onPanEnd(Rect b) {
    final at = _drag ?? _restingOffset(b);
    final w = b.right - b.left;
    final h = b.bottom - b.top;
    setState(() {
      // Se pega al lado más cercano (así nunca tapa el centro) y conserva la altura donde lo soltaron.
      _fx = w <= 0 ? 1 : ((at.dx - b.left) / w < 0.5 ? 0 : 1);
      _fy = h <= 0 ? 0.5 : ((at.dy - b.top) / h).clamp(0.0, 1.0).toDouble();
      _drag = null;
    });
    _savePosition();
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(appModeProvider).isLive;
    final width = live ? _liveWidth : _demoWidth;
    const fg = AppColors.ink; // el botón es siempre blanco, así que el texto siempre es oscuro
    final bounds = _bounds(context, width);
    final at = _drag != null ? _clamp(_drag!, bounds) : _restingOffset(bounds);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final border = AppColors.modeBorder;
    final edgeSide = _fx >= 0.5 ? Alignment.centerRight : Alignment.centerLeft; // se encoge hacia el borde donde está pegado

    final label = Row(
      key: const ValueKey('label'),
      mainAxisSize: MainAxisSize.min,
      children: [
        // Agarradero: dos columnas de puntitos que dicen "se puede arrastrar".
        Icon(Icons.drag_indicator, size: 16, color: fg.withOpacity(.4)),
        const SizedBox(width: 2),
        Icon(live ? AppIcons.dollar : Icons.science_outlined, size: 20, color: fg),
        const SizedBox(width: 6),
        Text(
          live ? 'DINERO REAL' : 'DEMO',
          style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 13, letterSpacing: .6, decoration: TextDecoration.none),
        ),
      ],
    );
    final loader = SizedBox(
      key: const ValueKey('loader'),
      width: 22,
      height: 22,
      child: CircularProgressIndicator(strokeWidth: 2.6, color: fg),
    );

    final pill = AnimatedBuilder(
      animation: _glow,
      builder: (context, child) {
        final t = reduceMotion ? 0.0 : _glow.value;
        // Con el aviso activo el botón se bambolea hacia dentro de la pantalla, como invitando a moverlo.
        final wiggle = _hint && !reduceMotion && _drag == null ? math.sin(t * 2 * math.pi * 3).abs() * 7 * (_fx >= .5 ? -1 : 1) : 0.0;
        return Transform.translate(
          offset: Offset(wiggle, 0),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              // Tramo de borde en color sólido que da vueltas (cortes secos, sin degradado ni sombras).
              gradient: SweepGradient(
                colors: [border, border, Colors.transparent, Colors.transparent],
                stops: const [0, .7, .7, 1],
                transform: GradientRotation(t * 2 * math.pi),
              ),
            ),
            child: child,
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.all(3), // grosor del borde
        child: Material(
          shape: const StadiumBorder(),
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _loading
                ? null
                : () {
                    _dismissHint();
                    _toggle();
                  },
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _loading
                    ? loader
                    : FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: label)),
              ),
            ),
          ),
        ),
      ),
    );

    // El hueco del botón mide siempre lo mismo (no se mueve de sitio); lo que se encoge es el botón dentro de él.
    // Globito del aviso: sale hacia dentro de la pantalla y arriba del botón (o abajo si está pegado arriba).
    final below = _fy < .3;
    final onRight = _fx >= .5;
    final bubble = Positioned(
      left: onRight ? -150.0 : 0,
      right: onRight ? 0 : -150.0,
      top: below ? _height + 6 : null,
      bottom: below ? null : _height + 6,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: _hint ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          child: Align(
            alignment: onRight ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(14)),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.open_with, size: 16, color: Colors.white),
                  SizedBox(width: 6),
                  Text(
                    'Mantenlo y arrástralo',
                    style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700, decoration: TextDecoration.none),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final slot = SizedBox(
      width: width,
      height: _height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Align(
            alignment: edgeSide,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeInOutCubic,
              width: _loading ? _height : width,
              height: _height,
              child: pill,
            ),
          ),
          if (_hint) bubble,
        ],
      ),
    );

    final button = AnimatedPositioned(
      // Siguiendo al dedo no hay animación; al soltarlo se desliza al borde.
      duration: _drag != null ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      left: at.dx,
      top: at.dy,
      child: GestureDetector(
        onPanStart: (_) => _onPanStart(bounds),
        onPanUpdate: (d) => _onPanUpdate(d, bounds),
        onPanEnd: (_) => _onPanEnd(bounds),
        onPanCancel: () => _onPanEnd(bounds),
        child: Semantics(
          button: true,
          onTap: _loading ? null : _toggle,
          label: live ? 'Modo dinero real. Toca para cambiar de modo. Se puede arrastrar.' : 'Modo demo. Toca para cambiar de modo. Se puede arrastrar.',
          child: ExcludeSemantics(child: slot),
        ),
      ),
    );

    // Con un diálogo u hoja abiertos el botón se esconde: no los tapa ni se ve por encima.
    return ValueListenableBuilder<int>(
      valueListenable: ModeFabObserver._popups,
      builder: (context, popups, child) => popups > 0 ? const SizedBox.shrink() : child!,
      child: button,
    );
  }

  /// Al tocar se propone el otro modo y se confirma con un diálogo (sin hoja inferior).
  void _toggle() => _switchTo(ref.read(appModeProvider).isLive ? AppMode.demo : AppMode.live);

  Future<void> _switchTo(AppMode target) async {
    if (target == ref.read(appModeProvider)) return;
    final nav = appNavigatorKey.currentContext;
    if (nav == null) return;

    if (target == AppMode.live) {
      _setLoading(true);
      // 1) ¿El servidor ya ofrece dinero real? Si no, no se cambia: la app jamás debe creer que cobra de verdad sin que sea cierto.
      try {
        final health = await ref.read(apiClientProvider).get('${AppConfig.apiUrl}/health');
        final modes = (health['modes'] as List? ?? const []).whereType<String>();
        if (!modes.contains('live')) {
          _setLoading(false);
          if (nav.mounted) showMessage(nav, 'El servidor todavía no tiene activado el dinero real.', error: true);
          return;
        }
      } on ApiException catch (e) {
        _setLoading(false);
        if (nav.mounted) showMessage(nav, e.message, error: true);
        return;
      }
      // 2) Confirmación explícita: desde aquí los cobros mueven dinero de verdad.
      _setLoading(false); // el diálogo de confirmación va sin el cargador
      if (!nav.mounted) return;
      final ok = await confirm(
        nav,
        title: '¿Usar dinero real?',
        message: 'Los pasajes se cobrarán con CoDi y el dinero se mueve de verdad. Seguirás en tu pantalla con tu sesión abierta.\n\n$_sameModeNote',
        confirmLabel: 'Sí, usar dinero real',
        danger: true,
        icon: AppIcons.dollar,
      );
      if (!ok) return;
    } else {
      final ok = await confirm(
        nav,
        title: '¿Cambiar a modo demo?',
        message: 'Los pagos serán simulados y no se moverá dinero. Seguirás en tu pantalla con tu sesión abierta.\n\n$_sameModeNote',
        confirmLabel: 'Sí, usar demo',
        icon: Icons.science_outlined,
      );
      if (!ok) return;
    }

    // 3) Se cambia el modo AHÍ MISMO, sin reiniciar la app ni cerrar la sesión: cada quien se queda en su pantalla
    //    principal (pasajero, chofer o dueño). Sus datos se vuelven a pedir solos con el modo nuevo, porque dependen de
    //    `userIdProvider` (usuario + modo). Solo se cierran las pantallas abiertas encima (p. ej. un pago o un viaje),
    //    que pertenecen al modo anterior.
    _setLoading(true);
    appNavigatorKey.currentState?.popUntil((r) => r.isFirst);
    await ref.read(appModeProvider.notifier).set(target);
    _setLoading(false);
    if (nav.mounted) showMessage(nav, target.isLive ? 'Ahora usas dinero real.' : 'Ahora usas el modo demo.');
  }
}
