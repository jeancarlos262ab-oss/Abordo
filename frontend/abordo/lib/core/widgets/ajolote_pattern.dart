import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tones.dart';

/// Cara de la mascota según el rol: pasajero (la cara sola), chofer (con gorra) y dueño (con lentes y bigote).
enum AjoloteVariant { pasajero, chofer, dueno }

/// Fondo con trama de ajolotes: la cara de la mascota, ladeada y dibujada solo con líneas.
class AjolotePattern extends StatelessWidget {
  const AjolotePattern({super.key, this.variant = AjoloteVariant.pasajero, this.filled = true, this.child});
  final AjoloteVariant variant;

  /// `true`: con su propio fondo de color (cabecera). `false`: solo las líneas, sobre el fondo de la pantalla.
  final bool filled;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    // Modo oscuro: panel gris casi negro y trama gris tenue; así el texto gris de encima se lee.
    final dark = context.isDarkTheme;
    final paint = CustomPaint(
      painter: _AjolotePatternPainter(
        dark ? const Color(0xFFB0ACAE).withOpacity(.08) : AppColors.patternInk.withOpacity(filled ? AppColors.patternOpacity : AppColors.patternOpacity * .75),
        variant,
      ),
      child: child,
    );
    return ClipRect(child: filled ? ColoredBox(color: dark ? context.palette.card : AppColors.panel, child: paint) : paint);
  }
}

/// La cara triste del ajolote de cada rol (la misma de la trama, pero sola y grande): para las pantallas vacías.
/// Pasajero: la cara sola. Chofer: con gorra. Dueño: con lentes y bigote.
class AjoloteFace extends StatelessWidget {
  const AjoloteFace({super.key, required this.variant, this.width = 200});
  final AjoloteVariant variant;
  final double width;

  // Caja que ocupa el dibujo (con branquias y gorra) en las unidades del trazo.
  static const _w = 1700.0;
  static const _h = 880.0;

  @override
  Widget build(BuildContext context) {
    // Casi del color del fondo: se nota apenas, como la trama.
    final color = context.inkAt(context.isDarkTheme ? .22 : .2);
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: width * _h / _w,
        child: CustomPaint(painter: _AjoloteFacePainter(color, variant)),
      ),
    );
  }
}

class _AjoloteFacePainter extends CustomPainter {
  const _AjoloteFacePainter(this.color, this.variant);
  final Color color;
  final AjoloteVariant variant;

  /// Índice de la cara triste en [_AjolotePatternPainter._expressions].
  static const _sad = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / AjoloteFace._w;
    final art = _AjolotePatternPainter._art[variant]!;
    final face = art.faces[_sad];
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.2 / scale;
    // El dibujo va de -495 a 370 en vertical: se centra en la caja.
    canvas.translate(size.width / 2, size.height / 2 + 62 * scale);
    canvas.scale(scale);
    final clip = art.clip;
    if (clip == null) {
      canvas.drawPath(face, line);
    } else {
      canvas.save();
      canvas.clipPath(clip);
      canvas.drawPath(face, line);
      canvas.restore();
      canvas.drawPath(art.top, line);
    }
  }

  @override
  bool shouldRepaint(_AjoloteFacePainter old) => old.color != color || old.variant != variant;
}

class _AjolotePatternPainter extends CustomPainter {
  const _AjolotePatternPainter(this.color, this.variant);
  final Color color;
  final AjoloteVariant variant;

  static const _stepX = 66.0;
  static const _stepY = 42.0;
  static const _tilt = .3; // radianes (unos 17 grados)
  static const _scale = .033; // la cara mide unos 55 px de ancho
  static const _stroke = 1.2;

  /// Cara de la mascota (mascota.png), por piezas para poder armar cada rol: cabeza, boca, branquias, ojos y cachetes.
  static final Path _head = Path()
      ..moveTo(0, -375)
      ..cubicTo(290, -375, 524, -130, 524, 95)
      ..cubicTo(524, 300, 300, 370, 0, 370)
      ..cubicTo(-300, 370, -524, 300, -524, 95)
      ..cubicTo(-524, -130, -290, -375, 0, -375);

  static final Path _mouth = Path()
      ..moveTo(-133, 100)
      ..cubicTo(-108, 140, -63, 145, -30, 118)
      ..cubicTo(-8, 100, 16, 100, 37, 118)
      ..cubicTo(72, 145, 117, 140, 142, 100);

  static final Path _gills = Path()
      ..moveTo(327, -270)
      ..cubicTo(420, -310, 460, -370, 492, -440)
      ..cubicTo(510, -470, 535, -482, 572, -480)
      ..cubicTo(625, -478, 654, -440, 654, -375)
      ..cubicTo(654, -320, 625, -260, 587, -215)
      ..cubicTo(660, -235, 710, -307, 777, -307)
      ..cubicTo(815, -300, 845, -240, 845, -200)
      ..cubicTo(845, -130, 745, -60, 650, -32)
      ..cubicTo(720, -30, 790, -35, 808, -20)
      ..cubicTo(825, 0, 830, 40, 830, 80)
      ..cubicTo(825, 140, 750, 170, 677, 170)
      ..cubicTo(620, 170, 570, 155, 522, 135)
      ..moveTo(442, -158)
      ..cubicTo(522, -190, 562, -260, 557, -342)
      ..cubicTo(552, -356, 542, -352, 537, -342)
      ..cubicTo(492, -290, 442, -255, 380, -232)
      ..moveTo(472, -140)
      ..cubicTo(562, -140, 632, -155, 692, -178)
      ..cubicTo(707, -110, 622, -35, 512, -38)
      ..moveTo(510, -10)
      ..cubicTo(572, 20, 632, 38, 694, 45)
      ..cubicTo(692, 80, 612, 130, 524, 108)
      ..moveTo(-327, -270)
      ..cubicTo(-420, -310, -460, -370, -492, -440)
      ..cubicTo(-510, -470, -535, -482, -572, -480)
      ..cubicTo(-625, -478, -654, -440, -654, -375)
      ..cubicTo(-654, -320, -625, -260, -587, -215)
      ..cubicTo(-660, -235, -710, -307, -777, -307)
      ..cubicTo(-815, -300, -845, -240, -845, -200)
      ..cubicTo(-845, -130, -745, -60, -650, -32)
      ..cubicTo(-720, -30, -790, -35, -808, -20)
      ..cubicTo(-825, 0, -830, 40, -830, 80)
      ..cubicTo(-825, 140, -750, 170, -677, 170)
      ..cubicTo(-620, 170, -570, 155, -522, 135)
      ..moveTo(-442, -158)
      ..cubicTo(-522, -190, -562, -260, -557, -342)
      ..cubicTo(-552, -356, -542, -352, -537, -342)
      ..cubicTo(-492, -290, -442, -255, -380, -232)
      ..moveTo(-472, -140)
      ..cubicTo(-562, -140, -632, -155, -692, -178)
      ..cubicTo(-707, -110, -622, -35, -512, -38)
      ..moveTo(-510, -10)
      ..cubicTo(-572, 20, -632, 38, -694, 45)
      ..cubicTo(-692, 80, -612, 130, -524, 108);

  static final Path _eyes = Path()
      ..addOval(Rect.fromCenter(center: const Offset(-272, 30), width: 82, height: 110))
      ..addOval(Rect.fromCenter(center: const Offset(272, 30), width: 82, height: 110));

  static final Path _cheeks = Path()
      ..addOval(Rect.fromCenter(center: const Offset(-358, 137), width: 180, height: 125))
      ..addOval(Rect.fromCenter(center: const Offset(358, 137), width: 180, height: 125));

  // ---- Expresiones: cada ajolote de la trama pone una cara distinta (ojos + boca). ----

  /// Ojos muy abiertos (sorpresa).
  static final Path _eyesBig = Path()
      ..addOval(Rect.fromCenter(center: const Offset(-272, 25), width: 100, height: 134))
      ..addOval(Rect.fromCenter(center: const Offset(272, 25), width: 100, height: 134));

  /// Ojos contentos: arquitos hacia arriba (^ ^).
  static final Path _eyesHappy = Path()
      ..moveTo(-320, 60)
      ..quadraticBezierTo(-272, -35, -224, 60)
      ..moveTo(224, 60)
      ..quadraticBezierTo(272, -35, 320, 60);

  /// Ojos dormilones: arquitos hacia abajo.
  static final Path _eyesSleepy = Path()
      ..moveTo(-320, 5)
      ..quadraticBezierTo(-272, 75, -224, 5)
      ..moveTo(224, 5)
      ..quadraticBezierTo(272, 75, 320, 5);

  /// Guiño: el izquierdo abierto y el derecho cerrado.
  static final Path _eyesWink = Path()
      ..addOval(Rect.fromCenter(center: const Offset(-272, 30), width: 82, height: 110))
      ..moveTo(224, 60)
      ..quadraticBezierTo(272, -35, 320, 60);

  static final Path _mouthSmile = Path()
      ..moveTo(-100, 95)
      ..quadraticBezierTo(0, 200, 100, 95);

  /// Boca abierta de risa (media luna cerrada).
  static final Path _mouthGrin = Path()
      ..moveTo(-105, 95)
      ..quadraticBezierTo(0, 235, 105, 95)
      ..close();

  static final Path _mouthO = Path()
      ..addOval(Rect.fromCenter(center: const Offset(0, 128), width: 64, height: 84));

  static final Path _mouthFlat = Path()
      ..moveTo(-60, 125)
      ..lineTo(60, 125);

  static final Path _mouthSad = Path()
      ..moveTo(-90, 155)
      ..quadraticBezierTo(0, 70, 90, 155);

  /// Las caras que se reparten por la trama, en este orden: (ojos, boca).
  static final List<(Path, Path)> _expressions = [
    (_eyes, _mouth), // la de siempre
    (_eyesHappy, _mouthGrin), // risa
    (_eyesBig, _mouthO), // sorpresa
    (_eyesSleepy, _mouthFlat), // sueño
    (_eyesWink, _mouthSmile), // guiño
    (_eyes, _mouthSad), // tristeza
    (_eyesHappy, _mouth), // contento
    (_eyesSleepy, _mouthO), // bostezo
  ];

  // ---- Chofer: la gorra (mascota_chofer.png). Se dibuja sobre la cara y tapa lo que queda debajo. ----

  /// Silueta cerrada de la gorra: copa redonda arriba y la visera por abajo. Sus puntas caen sobre la cabeza.
  static final Path _capShape = Path()
    ..moveTo(-372, -250)
    ..cubicTo(-368, -400, -190, -495, 0, -495)
    ..cubicTo(190, -495, 368, -400, 372, -250)
    ..cubicTo(340, -190, 160, -160, 0, -172)
    ..cubicTo(-160, -184, -340, -195, -372, -250)
    ..close();

  /// La cinta de la gorra: dos líneas curvas que cruzan la copa.
  static final Path _capBand = Path()
    ..moveTo(-366, -315)
    ..quadraticBezierTo(0, -440, 366, -315)
    ..moveTo(-371, -262)
    ..quadraticBezierTo(0, -380, 371, -262);

  // ---- Dueño: lentes y bigote (mascota_dueno.png). ----

  static final Path _glasses = Path()
    ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-456, 20, -88, 215), const Radius.circular(44)))
    ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(88, 20, 456, 215), const Radius.circular(44)))
    ..moveTo(-88, 72)
    ..quadraticBezierTo(0, 42, 88, 72)
    ..moveTo(-456, 75)
    ..lineTo(-514, 75)
    ..moveTo(456, 75)
    ..lineTo(514, 75);

  /// (El dueño no lleva cachetes en la trama: dentro de los lentes se amontonarían.)
  /// El bigote va en lugar de la boca, justo debajo de los lentes.
  static final Path _mustache = Path()
    ..moveTo(0, 185)
    ..cubicTo(-40, 160, -105, 165, -150, 190)
    ..cubicTo(-190, 213, -205, 245, -195, 265)
    ..cubicTo(-160, 302, -80, 315, -10, 284)
    ..quadraticBezierTo(0, 278, 10, 284)
    ..cubicTo(80, 315, 160, 302, 195, 265)
    ..cubicTo(205, 245, 190, 213, 150, 190)
    ..cubicTo(105, 165, 40, 160, 0, 185)
    ..close();

  static Path _join(List<Path> parts) {
    final out = Path();
    for (final p in parts) {
      out.addPath(p, Offset.zero);
    }
    return out;
  }

  static final Path _hugeRect = Path()..addRect(const Rect.fromLTRB(-3000, -3000, 3000, 3000));

  /// La cara de un rol con la expresión [e]. El dueño no lleva boca (la tapa el bigote) ni cachetes (se amontonarían
  /// dentro de los lentes), así que ahí solo cambian los ojos.
  static Path _faceFor(AjoloteVariant v, int e) {
    final (eyes, mouth) = _expressions[e];
    if (v == AjoloteVariant.dueno) return _join([_head, _gills, eyes, _glasses]);
    return _join([_head, _gills, eyes, mouth, _cheeks]);
  }

  static List<Path> _faces(AjoloteVariant v) => [for (var e = 0; e < _expressions.length; e++) _faceFor(v, e)];

  /// Lo que se dibuja de cada rol: `faces` (una por expresión; se recortan donde tapa la gorra o el bigote)
  /// y `top` (la gorra o el bigote, encima y sin recorte).
  static final Map<AjoloteVariant, ({List<Path> faces, Path? clip, Path top})> _art = {
    AjoloteVariant.pasajero: (faces: _faces(AjoloteVariant.pasajero), clip: null, top: Path()),
    AjoloteVariant.chofer: (
      faces: _faces(AjoloteVariant.chofer),
      clip: Path.combine(PathOperation.difference, _hugeRect, _capShape),
      top: _join([_capShape, _capBand]),
    ),
    AjoloteVariant.dueno: (
      faces: _faces(AjoloteVariant.dueno),
      clip: Path.combine(PathOperation.difference, _hugeRect, _mustache),
      top: _mustache,
    ),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = _stroke / _scale;
    final art = _art[variant]!;
    var row = 0;
    // Se empieza fuera del borde para que la trama llegue a las orillas.
    for (var y = 14.0; y < size.height + _stepY / 2; y += _stepY, row++) {
      var col = 0;
      for (var x = row.isEven ? 0.0 : _stepX / 2; x < size.width + _stepX / 2; x += _stepX, col++) {
        // Expresión fija para cada lugar (no cambia al repintar) y distinta a la de los vecinos.
        final face = art.faces[(row * 3 + col * 5) % art.faces.length];
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(row.isEven ? -_tilt : _tilt);
        canvas.scale(_scale);
        final clip = art.clip;
        if (clip == null) {
          canvas.drawPath(face, line);
        } else {
          canvas.save();
          canvas.clipPath(clip);
          canvas.drawPath(face, line);
          canvas.restore();
          canvas.drawPath(art.top, line);
        }
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_AjolotePatternPainter old) => old.color != color || old.variant != variant;
}
