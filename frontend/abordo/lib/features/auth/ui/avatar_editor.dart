import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/dialogs.dart';

/// Lo que puede pedir quien está viendo su foto en grande.
enum PhotoViewerResult { gallery, camera, remove }

/// Ver la foto de perfil en grande, como en WhatsApp.
/// * Zoom: pellizcar, doble toque (acerca al punto tocado y vuelve), o los botones de la derecha.
/// * Arriba: regresar y el nombre. Abajo: Galería, Cámara y Quitar, bien a la mano.
class ProfilePhotoViewer extends StatefulWidget {
  const ProfilePhotoViewer({super.key, required this.photo, required this.title});
  final Uint8List photo;
  final String title;

  static Route<PhotoViewerResult> route({required Uint8List photo, required String title}) => PageRouteBuilder<PhotoViewerResult>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 180),
        reverseTransitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (_, __, ___) => ProfilePhotoViewer(photo: photo, title: title),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
      );

  @override
  State<ProfilePhotoViewer> createState() => _ProfilePhotoViewerState();
}

class _ProfilePhotoViewerState extends State<ProfilePhotoViewer> with SingleTickerProviderStateMixin {
  static const _maxScale = 6.0;
  static const _doubleTapScale = 2.5;

  final _tc = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _tween;
  Size _area = Size.zero;
  Offset _doubleTapAt = Offset.zero;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      final t = _tween;
      if (t != null) _tc.value = t.value;
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    _tc.dispose();
    super.dispose();
  }

  double get _scale => _tc.value.getMaxScaleOnAxis();

  /// Lleva el zoom a [scale] (animado) dejando fijo el punto [focal] de la pantalla.
  void _zoomTo(double scale, Offset focal) {
    final s = scale.clamp(1.0, _maxScale).toDouble();
    final w = _area.width, h = _area.height;
    final scene = _tc.toScene(focal);
    // La foto no se sale de la pantalla: el desplazamiento se limita a los bordes.
    final tx = (focal.dx - s * scene.dx).clamp(w * (1 - s), 0.0).toDouble();
    final ty = (focal.dy - s * scene.dy).clamp(h * (1 - s), 0.0).toDouble();
    final end = Matrix4.identity()
      ..setEntry(0, 0, s)
      ..setEntry(1, 1, s)
      ..setEntry(0, 3, tx)
      ..setEntry(1, 3, ty);
    _tween = Matrix4Tween(begin: _tc.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  void _zoomBy(double factor) => _zoomTo(_scale * factor, Offset(_area.width / 2, _area.height / 2));

  void _onDoubleTap() => _scale > 1.05 ? _zoomTo(1, _doubleTapAt) : _zoomTo(_doubleTapScale, _doubleTapAt);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // La foto, a pantalla completa y con zoom.
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, c) {
                _area = Size(c.maxWidth, c.maxHeight);
                return GestureDetector(
                  onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
                  onDoubleTap: _onDoubleTap,
                  child: InteractiveViewer(
                    transformationController: _tc,
                    minScale: 1,
                    maxScale: _maxScale,
                    onInteractionStart: (_) => _anim.stop(),
                    child: Semantics(
                      image: true,
                      label: 'Foto de perfil de ${widget.title}',
                      child: Image.memory(widget.photo, width: c.maxWidth, height: c.maxHeight, fit: BoxFit.contain, filterQuality: FilterQuality.high, gaplessPlayback: true),
                    ),
                  ),
                );
              },
            ),
          ),
          // Arriba: regresar y quién es.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withOpacity(.7), Colors.transparent])),
              child: SafeArea(
                bottom: false,
                child: SizedBox(
                  height: 64,
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Regresar',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(AppIcons.back, size: 24, color: Colors.white),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                            Text('Foto de perfil', style: text.bodySmall?.copyWith(color: Colors.white70)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // A la derecha, al centro: acercar, alejar y ajustar a la pantalla.
          Positioned(
            right: 12,
            top: 0,
            bottom: 0,
            child: Center(
              child: ValueListenableBuilder<Matrix4>(
                valueListenable: _tc,
                builder: (context, m, _) {
                  final scale = m.getMaxScaleOnAxis();
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _RoundButton(icon: Icons.add_rounded, tooltip: 'Acercar', onPressed: scale < _maxScale - .01 ? () => _zoomBy(1.7) : null),
                      const SizedBox(height: 10),
                      _RoundButton(icon: Icons.remove_rounded, tooltip: 'Alejar', onPressed: scale > 1.01 ? () => _zoomBy(1 / 1.7) : null),
                      const SizedBox(height: 10),
                      _RoundButton(icon: Icons.zoom_out_map_rounded, tooltip: 'Ajustar a la pantalla', onPressed: scale > 1.01 ? () => _zoomTo(1, Offset(_area.width / 2, _area.height / 2)) : null),
                    ],
                  );
                },
              ),
            ),
          ),
          // Abajo: elegir otra de la galería, tomar una foto o quitarla.
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black.withOpacity(.75), Colors.transparent])),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 28, 16, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _ViewerAction(icon: AppIcons.image, label: 'Galería', onTap: () => Navigator.of(context).pop(PhotoViewerResult.gallery)),
                      _ViewerAction(icon: AppIcons.camera, label: 'Cámara', onTap: () => Navigator.of(context).pop(PhotoViewerResult.camera)),
                      _ViewerAction(icon: AppIcons.trash, label: 'Quitar', color: AppColors.dangerBright, onTap: () => Navigator.of(context).pop(PhotoViewerResult.remove)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón redondo translúcido para los controles de zoom.
class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: Colors.black.withOpacity(.55),
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.black.withOpacity(.3),
          disabledForegroundColor: Colors.white30,
          fixedSize: const Size.square(48),
        ),
        icon: Icon(icon, size: 24),
      );
}

/// Acción de la barra de abajo: icono en círculo con su nombre debajo.
class _ViewerAction extends StatelessWidget {
  const _ViewerAction({required this.icon, required this.label, required this.onTap, this.color = Colors.white});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withOpacity(.14)),
                  child: Icon(icon, size: 24, color: color),
                ),
                const SizedBox(height: 6),
                Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
              ],
            ),
          ),
        ),
      );
}

/// Ajustar la foto antes de guardarla, como en WhatsApp: se mueve y se acerca con los dedos dentro de un cuadro con
/// guía circular, se puede girar y restablecer. Lo que se ve en el cuadro es exactamente lo que se guarda.
/// Devuelve la foto ya recortada (PNG cuadrado, de 300 KB o menos), o null si se cancela.
class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({super.key, required this.imageBytes});
  final Uint8List imageBytes;

  static Route<Uint8List> route(Uint8List bytes) => MaterialPageRoute<Uint8List>(fullscreenDialog: true, builder: (_) => AvatarCropPage(imageBytes: bytes));

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  static const _maxBytes = 300 * 1024;
  // Tamaños de salida, de mayor a menor: se usa el primero que quepa en el límite de peso.
  static const _outSizes = [512, 448, 384, 320, 256];

  final _tc = TransformationController();
  final _boundaryKey = GlobalKey();
  ui.Image? _src;
  bool _failed = false;
  bool _saving = false;
  int _turns = 0; // cuartos de vuelta (0 a 3)

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void dispose() {
    _tc.dispose();
    _src?.dispose();
    super.dispose();
  }

  Future<void> _decode() async {
    try {
      final img = await decodeImageFromList(widget.imageBytes);
      if (!mounted) {
        img.dispose();
        return;
      }
      setState(() => _src = img);
      _center();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Lado del cuadro de recorte.
  double _side(BuildContext context) {
    final s = MediaQuery.sizeOf(context);
    return math.max(200, math.min(s.width - 32, s.height * .55));
  }

  /// Tamaño con el que se dibuja la foto para que cubra todo el cuadro (como "cover").
  Size _childSize(double side) {
    final src = _src!;
    var w = src.width.toDouble(), h = src.height.toDouble();
    if (_turns.isOdd) {
      final t = w;
      w = h;
      h = t;
    }
    final k = side / math.min(w, h);
    return Size(w * k, h * k);
  }

  /// Foto centrada y a su escala mínima (cubriendo el cuadro).
  void _center() {
    if (_src == null || !mounted) return;
    final side = _side(context);
    final c = _childSize(side);
    _tc.value = Matrix4.translationValues(-(c.width - side) / 2, -(c.height - side) / 2, 0);
  }

  void _rotate() {
    setState(() => _turns = (_turns + 1) % 4);
    _center();
  }

  void _reset() {
    setState(() => _turns = 0);
    _center();
  }

  Future<void> _done() async {
    if (_saving || _src == null) return;
    setState(() => _saving = true);
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('sin cuadro');
      final side = boundary.size.width;
      Uint8List? out;
      for (final px in _outSizes) {
        final img = await boundary.toImage(pixelRatio: px / side);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        if (data == null) continue;
        final bytes = data.buffer.asUint8List();
        if (bytes.length <= _maxBytes) {
          out = bytes;
          break;
        }
      }
      if (out == null) throw StateError('muy pesada');
      if (mounted) Navigator.of(context).pop(out);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        showMessage(context, 'No pudimos preparar la foto. Prueba con otra o acércala un poco más.', error: true);
      }
    }
  }

  Widget _cropper(double side) {
    final cs = _childSize(side);
    return SizedBox(
      width: side,
      height: side,
      child: Stack(
        children: [
          RepaintBoundary(
            key: _boundaryKey,
            child: ClipRect(
              child: InteractiveViewer(
                transformationController: _tc,
                constrained: false,
                minScale: 1,
                maxScale: 6,
                boundaryMargin: EdgeInsets.zero,
                child: SizedBox(
                  width: cs.width,
                  height: cs.height,
                  child: RotatedBox(
                    quarterTurns: _turns,
                    child: Image.memory(widget.imageBytes, fit: BoxFit.fill, filterQuality: FilterQuality.high, gaplessPlayback: true),
                  ),
                ),
              ),
            ),
          ),
          // Guía circular: lo de fuera del círculo queda atenuado (la foto de perfil se ve redonda).
          const IgnorePointer(child: CustomPaint(size: Size.infinite, painter: _CropMaskPainter())),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final side = _side(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 60,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Cancelar',
                    onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
                    icon: const Icon(AppIcons.close, size: 24, color: Colors.white),
                  ),
                  Expanded(child: Semantics(header: true, child: Text('Ajusta tu foto', style: text.titleMedium?.copyWith(color: Colors.white)))),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: _failed
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('No pudimos leer esa imagen. Elige otra.', textAlign: TextAlign.center, style: text.bodyLarge?.copyWith(color: Colors.white)),
                      )
                    : (_src == null ? const CircularProgressIndicator(color: Colors.white) : _cropper(side)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text('Pellizca para acercar y arrastra para acomodar', style: text.bodyMedium?.copyWith(color: Colors.white70)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 16, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Girar',
                    onPressed: _src == null || _saving ? null : _rotate,
                    icon: const Icon(Icons.rotate_right_rounded, size: 26, color: Colors.white),
                  ),
                  TextButton(
                    onPressed: _src == null || _saving ? null : _reset,
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: const Text('Restablecer'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _src == null || _saving ? null : _done,
                    style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, minimumSize: const Size(110, 48)),
                    child: _saving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.black))
                        : const Text('Listo'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CropMaskPainter extends CustomPainter {
  const _CropMaskPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final mask = Path.combine(PathOperation.difference, Path()..addRect(rect), Path()..addOval(rect));
    canvas.drawPath(mask, Paint()..color = Colors.black.withOpacity(.6));
    canvas.drawOval(
      rect.deflate(.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Colors.white.withOpacity(.9),
    );
  }

  @override
  bool shouldRepaint(_CropMaskPainter old) => false;
}
