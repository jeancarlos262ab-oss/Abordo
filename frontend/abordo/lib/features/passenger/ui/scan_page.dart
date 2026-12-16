import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/state/dark_background.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/unit_code.dart';
import '../../../core/widgets/scan_frame.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/theme/app_icons.dart';

/// Cámara a pantalla completa que lee el QR fijo de la unidad y regresa su código con `Navigator.pop`.
/// Un velo oscuro con ventana redondeada guía la vista hacia el recuadro.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  /// Abre la cámara. Entra con un fundido y NO desliza la pantalla anterior (así no se encima con la
  /// cámara, que es una vista nativa y no sigue bien las transformaciones de la transición).
  static Future<String?> open(BuildContext context) =>
      Navigator.of(context).push<String>(_ScanRoute());

  @override
  State<ScanPage> createState() => _ScanPageState();
}

/// Ruta de la cámara: fundido simple y sin mover la pantalla de abajo.
class _ScanRoute extends PageRouteBuilder<String> {
  _ScanRoute()
      : super(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 260),
          reverseTransitionDuration: const Duration(milliseconds: 200),
          pageBuilder: (_, __, ___) => const ScanPage(),
          transitionsBuilder: (_, animation, __, child) =>
              FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut), child: child),
        );

  // La pantalla anterior se queda quieta (sin el desplazamiento a la izquierda del tema global).
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;
}

/// Log de diagnóstico del escáner. `print` sí sale en el APK release (etiqueta `flutter` en logcat):
/// en la PC, con el cable USB: `adb logcat -s flutter`.
void _log(String msg) {
  // ignore: avoid_print
  print('[SCAN] $msg');
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver {
  static const _side = 252.0;
  static const _align = -.25; // el visor queda un poco arriba del centro

  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode], facing: CameraFacing.back);
  bool _handled = false;
  bool _invalid = false;
  bool _locked = false;

  // Diagnóstico.
  int _detects = 0;
  bool _errorLogged = false;
  Timer? _watchdog;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _log('initState: página abierta');
    // Si a los 4 s no hubo ni error ni lecturas, lo dejamos escrito (cámara encendida pero sin leer, o en negro).
    _watchdog = Timer(const Duration(seconds: 4), () {
      _log('4 s después: onDetect llamado $_detects veces, errorBuilder ${_errorLogged ? "SÍ" : "no"} se mostró, mounted=$mounted');
    });
  }

  @override
  void dispose() {
    _log('dispose (onDetect llamado $_detects veces)');
    _watchdog?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  // Al pedir el permiso de cámara la app pasa a segundo plano: al volver hay que encender la cámara
  // otra vez, si no se queda en negro aunque ya esté concedido.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _log('lifecycle: $state (handled=$_handled)');
    if (_handled) return;
    if (state == AppLifecycleState.resumed) {
      _start();
    } else if (state == AppLifecycleState.paused) {
      _stop();
    }
  }

  Future<void> _start() async {
    try {
      _log('start(): pidiendo encender la cámara');
      await _controller.start();
      _log('start(): OK');
    } catch (e, st) {
      // Ya estaba encendida, o el permiso sigue negado (el errorBuilder lo muestra).
      _log('start(): ERROR ${e.runtimeType}: $e\n$st');
    }
  }

  Future<void> _stop() async {
    try {
      _log('stop()');
      await _controller.stop();
    } catch (e) {
      _log('stop(): ERROR ${e.runtimeType}: $e');
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    _detects++;
    if (_detects <= 5 || _detects % 30 == 0) {
      _log('onDetect #$_detects: ${capture.barcodes.length} códigos ${[for (final b in capture.barcodes) '"${b.rawValue}"']}');
    }
    if (_handled) return;
    for (final b in capture.barcodes) {
      final code = UnitCode.parse(b.rawValue ?? '');
      if (code != null) {
        _handled = true;
        HapticFeedback.mediumImpact();
        setState(() {
          _locked = true;
          _invalid = false;
        });
        // Un instante para que se vea el visor "cerrarse" sobre el código antes de salir.
        await Future<void>.delayed(const Duration(milliseconds: 320));
        if (mounted) Navigator.of(context).pop(code);
        return;
      }
    }
    if (!_invalid) setState(() => _invalid = true);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.black,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error, child) {
                if (!_errorLogged) {
                  _errorLogged = true;
                  // dynamic: los campos del error cambian entre versiones de mobile_scanner.
                  final dynamic e = error;
                  String field(String name, dynamic Function() get) {
                    try {
                      return '$name=${get()}';
                    } catch (_) {
                      return '$name=(n/a)';
                    }
                  }

                  _log('errorBuilder: $error | ${field('errorCode', () => e.errorCode)} | ${field('errorDetails', () => e.errorDetails)} | '
                      '${field('message', () => e.errorDetails?.message)} | ${field('code', () => e.errorDetails?.code)} | ${field('details', () => e.errorDetails?.details)}');
                }
                return Theme(
                  data: darkBackground.value ? AppTheme.grayBackground : AppTheme.light,
                  child: ColoredBox(
                    color: AppColors.rose,
                    child: MessageView(
                      icon: AppIcons.cameraOff,
                      message: 'No pudimos abrir la cámara. Permite el acceso a la cámara o escribe el número de la unidad.',
                      actionLabel: 'Escribir el número',
                      onAction: () => Navigator.of(context).pop(),
                    ),
                  ),
                );
              },
            ),
            IgnorePointer(child: CustomPaint(painter: _ScrimPainter(side: _side, align: _align))),
            Align(alignment: const Alignment(0, _align), child: ScanFrame(size: _side, locked: _locked, scanning: !_locked, rounded: false)),
            SafeArea(
              child: Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Regresar',
                    style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: Colors.white, fixedSize: const Size.square(48)),
                    icon: const Icon(AppIcons.back, size: 24),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                padding: EdgeInsets.fromLTRB(22, 26, 22, 22 + MediaQuery.paddingOf(context).bottom),
                decoration: BoxDecoration(
                  color: AppColors.rose,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(Dimens.rXl)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 16), decoration: BoxDecoration(color: AppColors.ink.withOpacity(.25), borderRadius: BorderRadius.circular(2))),
                    Semantics(
                      liveRegion: true,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(_locked ? AppIcons.checkCircle : (_invalid ? AppIcons.warningCircle : AppIcons.scan), color: _invalid ? AppColors.danger : AppColors.ink, size: 22),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              _locked ? '¡Código leído!' : (_invalid ? 'Ese código no es de una unidad ABORDO. Intenta con otro.' : 'Apunta la cámara al código QR de la unidad.'),
                              textAlign: TextAlign.center,
                              style: text.titleMedium?.copyWith(color: AppColors.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    _OnDarkButton(label: 'Escribir el número', icon: AppIcons.hash, onPressed: () => Navigator.of(context).pop()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Botón secundario pensado para el panel oscuro de la cámara (no depende del tema del teléfono).
class _OnDarkButton extends StatelessWidget {
  const _OnDarkButton({required this.label, required this.icon, required this.onPressed});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 22),
      label: Text(label),
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(Dimens.buttonHeight),
        backgroundColor: AppColors.ink,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
        textStyle: Theme.of(context).textTheme.labelLarge,
      ),
    );
  }
}

/// Oscurece todo menos una ventana redondeada, centrada igual que el `ScanFrame`.
class _ScrimPainter extends CustomPainter {
  const _ScrimPainter({required this.side, required this.align});
  final double side;
  final double align;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2 + align * (size.height - side) / 2;
    final hole = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(size.width / 2, cy), width: side, height: side), Radius.zero);
    final path = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRRect(hole));
    canvas.drawPath(path, Paint()..color = Colors.black.withOpacity(.58));
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => old.side != side || old.align != align;
}
