import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart' show PictureInfo;

import '../state/dark_background.dart';
import '../utils/cover_scene.dart';

/// Capa que dibuja un [CoverPainter]: `back` va detrás del camión y `front` delante
/// (nieve, confeti, globos y el brillo de los faros).
enum CoverLayer { back, front }

/// Pinta la portada a partir de una [CoverScene]. No guarda estado: en cada cuadro pide la
/// escena y el reloj de animación a quien lo creó, así que puede repintarse a 60 fps sin
/// reconstruir widgets.
///
/// Todas las animaciones se repiten en ciclos que dividen exactamente [loopSeconds], por eso
/// el reloj `seconds()` (0 … 600) puede volver a 0 sin que se note ningún salto.
class CoverPainter extends CustomPainter {
  CoverPainter({
    required this.layer,
    required this.scene,
    required this.seconds,
    required this.compact,
    this.busScale = 1,
    required this.showBus,
    this.clouds = const [],
    this.plants = const [],
    this.busAspect = .4,
    super.repaint,
  });

  static const loopSeconds = 600.0;

  final CoverLayer layer;
  final CoverScene Function() scene;
  final double Function() seconds;
  final bool compact;
  final double busScale;
  final bool showBus;

  /// Alto del bus entre su ancho (se mide del PNG; .4 mientras carga). Con él se sabe dónde está su techo.
  final double busAspect;

  /// Nubes SVG ya cargadas (cloud_1..3). Si está vacía se usa la nube dibujada en código.
  final List<PictureInfo> clouds;

  /// PNG de vegetación ya cargados, en este orden: árbol, pino, palmera, arbusto.
  final List<ui.Image> plants;

  static const _warm = Color(0xFFFFE2A6);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    final sc = scene();
    final s = seconds();
    if (layer == CoverLayer.back) {
      _paintBack(canvas, size, sc, s);
    } else {
      _paintFront(canvas, size, sc, s);
    }
  }

  @override
  bool shouldRepaint(CoverPainter old) => old.layer != layer || old.compact != compact || old.busScale != busScale || old.showBus != showBus || old.busAspect != busAspect || old.clouds != clouds || old.plants != plants;

  // ───────────────────────────── capa trasera ─────────────────────────────

  void _paintBack(Canvas canvas, Size size, CoverScene sc, double s) {
    final w = size.width;
    final h = size.height;
    final roadTop = h * roadFrac;

    _sky(canvas, size, sc);
    _stars(canvas, size, sc, s);
    _sun(canvas, size, sc);
    _moon(canvas, size, sc);
    _rainbow(canvas, size, sc);
    _clouds(canvas, size, sc, s);
    _festivalSky(canvas, size, sc, s);

    // Ciudad: capa lejana (con la masa base que oculta el sol al ponerse) y capa cercana.
    canvas.drawRect(Rect.fromLTRB(0, h * CoverScene.horizon, w, roadTop), Paint()..color = sc.skyBottom); // tapa el sol bajo el horizonte
    _farSkyline(canvas, size, sc, s);
    final roofs = _skyline(canvas, size, sc, s);

    _ground(canvas, size, sc, s);
    _festivalBack(canvas, size, sc, s, roofs);
  }

  void _sky(Canvas canvas, Size size, CoverScene sc) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height * CoverScene.horizon), [sc.skyTop, sc.skyMid, sc.skyBottom], const [0.0, .55, 1.0]),
    );
    // Velo muy suave arriba: el texto blanco de la cabecera se lee igual de día que de noche.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * .5),
      Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height * .5), [Colors.black.withOpacity(.16), Colors.black.withOpacity(0)]),
    );
  }

  void _stars(Canvas canvas, Size size, CoverScene sc, double s) {
    final a = ((sc.night - .35) / .65).clamp(0.0, 1.0).toDouble() * (1 - sc.cloudiness);
    if (a <= .01) return;
    final moon = Offset(sc.moonX * size.width, sc.moonY * size.height);
    final moonR = size.height * .075;
    const periods = [4.0, 5.0, 6.0, 8.0];
    for (var i = 0; i < 36; i++) {
      final p = Offset(_h(i, 1) * size.width, _h(i, 2) * size.height * .38);
      if ((p - moon).distance < moonR * 1.8) continue;
      final period = periods[(_h(i, 3) * 4).floor() % 4];
      final tw = .6 + .4 * math.sin(2 * math.pi * (s / period + _h(i, 4)));
      final r = .7 + _h(i, 5) * 1.1;
      canvas.drawCircle(p, r, Paint()..color = Colors.white.withOpacity(a * tw * (.4 + .5 * _h(i, 6))));
    }
  }

  void _sun(Canvas canvas, Size size, CoverScene sc) {
    final alpha = sc.sunAlpha * (1 - sc.night * .85);
    if (alpha <= .01) return;
    final h = size.height;
    final c = Offset(sc.sunX * size.width, sc.sunY * h);
    final low = ((sc.sunY - .24) / (CoverScene.horizon - .24)).clamp(0.0, 1.0).toDouble(); // 1 = en el horizonte
    final r = h * .09 * (1 + .2 * low);
    canvas.drawCircle(c, r, Paint()..color = sc.sun.withOpacity(alpha));
  }

  void _moon(Canvas canvas, Size size, CoverScene sc) {
    final alpha = sc.moonAlpha;
    if (alpha <= .01) return;
    final h = size.height;
    final c = Offset(sc.moonX * size.width, sc.moonY * h);
    final r = h * .075;
    const color = Color(0xFFFFF3F8);
    // Disco apagado: deja ver la forma aunque sea luna nueva.
    canvas.drawCircle(c, r, Paint()..color = color.withOpacity(.16 * alpha));

    final phase = sc.moonPhase;
    final k = math.cos(2 * math.pi * phase); // 1 nueva … -1 llena
    final tx = (k.abs() * r).clamp(.01, r).toDouble();
    canvas.save();
    if (phase >= .5) {
      // Menguante: la parte iluminada queda a la izquierda (se refleja el dibujo).
      canvas.translate(c.dx, 0);
      canvas.scale(-1, 1);
      canvas.translate(-c.dx, 0);
    }
    final lit = Path()
      ..moveTo(c.dx, c.dy - r)
      ..arcToPoint(Offset(c.dx, c.dy + r), radius: Radius.circular(r), clockwise: true)
      ..arcToPoint(Offset(c.dx, c.dy - r), radius: Radius.elliptical(tx, r), clockwise: k < 0)
      ..close();
    canvas.drawPath(lit, Paint()..color = color.withOpacity(alpha));
    canvas.save();
    canvas.clipPath(lit);
    final crater = Paint()..color = const Color(0xFF8A6A7C).withOpacity(.2 * alpha);
    canvas.drawCircle(c.translate(-r * .3, -r * .2), r * .22, crater);
    canvas.drawCircle(c.translate(r * .25, r * .3), r * .16, crater);
    canvas.drawCircle(c.translate(r * .38, -r * .35), r * .12, crater);
    canvas.restore();
    canvas.restore();
  }

  /// Arcoíris tenue: aparece solo con sol y lluvia a la vez, en el lado opuesto al sol.
  void _rainbow(Canvas canvas, Size size, CoverScene sc) {
    final a = (sc.rain * 2).clamp(0.0, 1.0) * ((.85 - sc.cloudiness) / .4).clamp(0.0, 1.0) * sc.sunAlpha * (1 - sc.night);
    if (a <= .02) return;
    final w = size.width;
    final h = size.height;
    final cx = (1 - sc.sunX).clamp(.25, .75).toDouble() * w;
    final r0 = h * .62;
    final center = Offset(cx, h * CoverScene.horizon + r0 * .35);
    final t = h * .018;
    const colors = [
      Color(0xFFE5383B), Color(0xFFF58A07), Color(0xFFFFD166), Color(0xFF2FBF71),
      Color(0xFF4DA8DA), Color(0xFF5B5BD6), Color(0xFF9B5DE5),
    ];
    for (var i = 0; i < colors.length; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r0 - i * t),
        math.pi,
        math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = t
          ..color = colors[i].withOpacity(.3 * a),
      );
    }
  }

  /// Nubes del modo oscuro: pasa el SVG a escala de grises y lo multiplica por el color de la hora,
  /// así ninguna nube conserva un tinte rosa aunque el dibujo original lo tenga.
  ColorFilter _grayCloudFilter(Color c) {
    final r = c.red / 255, g = c.green / 255, b = c.blue / 255;
    return ColorFilter.matrix(<double>[
      .2126 * r, .7152 * r, .0722 * r, 0, 0,
      .2126 * g, .7152 * g, .0722 * g, 0, 0,
      .2126 * b, .7152 * b, .0722 * b, 0, 0,
      0, 0, 0, 1, 0,
    ]);
  }

  /// Nubes SVG de muchos tamaños: de grandes y cercanas (arriba, rápidas) a diminutas y lejanas (pegadas
  /// al horizonte, lentas y veladas por la bruma, como la ciudad del fondo). Todos los periodos dividen
  /// [loopSeconds], así que el ciclo no da saltos.
  void _clouds(Canvas canvas, Size size, CoverScene sc, double s) {
    if (sc.cloud.opacity <= .02) return;
    final w = size.width;
    final h = size.height;
    // Escala de cada nube (1 = tamaño de siempre). Cuanto más chica, más lejos: más abajo y más lenta.
    const scales = [1.3, 1.0, .85, .7, .55, .45, .38, .3, .24, .2, .16, .13, .1, .08, .14, .2];
    const types = [0, 1, 2, 1, 2, 0, 1, 0, 2, 1, 0, 2, 1, 0, 2, 1];
    // Nublado: más nubes y las grandes crecen; despejado: 11 de todos los tamaños.
    final count = 11 + (sc.cloudiness * 5).round();
    final grow = 1 + .45 * sc.cloudiness;

    for (var i = count - 1; i >= 0; i--) { // las lejanas primero, las grandes quedan delante
      final sz = scales[i];
      final far = sz < .3;
      final haze = far ? (1 - sz / .3) * .45 : 0.0; // las más lejanas se funden con el cielo del horizonte
      final mixed = Color.lerp(sc.cloud.withOpacity(1), sc.skyBottom, haze)!;
      final color = darkBackground.value ? grayCool(mixed, 1) : mixed; // modo oscuro: nubes grises
      final alpha = (sc.cloud.opacity * 1.8).clamp(0.0, 1.0).toDouble() * (far ? .85 : 1);
      final period = sz > .8 ? (i.isEven ? 120.0 : 150.0) : sz > .5 ? 200.0 : sz > .25 ? 300.0 : 600.0;
      final cw = 140 * h / 300 * sz * (sz > .5 ? grow : 1 + .2 * sc.cloudiness);
      final q = (s / period + _h(i, 7)) % 1.0;
      final x = -cw + q * (w + 2 * cw);
      // Grandes arriba; chicas cerca del horizonte (con un poco de desorden para que no formen fila).
      final y = h * (.05 + (1 - sz / 1.3) * .5 + .04 * _h(i, 8));

      if (clouds.isNotEmpty) {
        final pic = clouds[types[i] % clouds.length];
        final ch = cw * pic.size.height / pic.size.width;
        final tint = Paint()
          ..colorFilter = darkBackground.value ? _grayCloudFilter(color) : ColorFilter.mode(color, BlendMode.modulate)
          ..color = Colors.white.withOpacity(alpha);
        canvas.saveLayer(Rect.fromLTWH(x, y, cw, ch), tint);
        canvas.translate(x, y);
        canvas.scale(cw / pic.size.width);
        canvas.drawPicture(pic.picture);
        canvas.restore();
      } else {
        // Sin SVG cargados: nube sencilla dibujada en código.
        final paint = Paint()..color = color.withOpacity(alpha);
        final k = cw / 90;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, cw, 18 * k), Radius.circular(9 * k)), paint);
        canvas.drawCircle(Offset(x + 34 * k, y + 4 * k), 15 * k, paint);
        canvas.drawCircle(Offset(x + 58 * k, y + 6 * k), 11 * k, paint);
      }
    }
  }

  /// Filtro de color de TODA la ciudad (edificios del fondo, casas, árboles y postes) para que combine con la
  /// interfaz: rosa en el modo claro y blanquecino en el modo oscuro. De noche se atenúa para que siga oscura.
  Color _city(CoverScene sc, Color c, [double strength = 1]) {
    final tint = darkBackground.value ? const Color(0xFFEDEBEC) : const Color(0xFFF7B5CD);
    final a = (.28 * (1 - .55 * sc.night) * strength).clamp(0.0, 1.0).toDouble();
    return Color.lerp(c, tint, a)!;
  }

  // ───────────────────────────── la ciudad (composición fija) ─────────────────────────────
  //
  // Casas, edificios del fondo, Ángel, cúpula y farolas siguen la ilustración de referencia, medida
  // sobre 719 × 386. Las posiciones horizontales se reparten por el ancho real de la portada y las
  // alturas por su alto, así que se ve igual en cualquier pantalla. Las nubes (SVG), los árboles y
  // el bus (PNG) NO se dibujan aquí: son los assets del proyecto.

  static const _refW = 719.0;
  static const _refH = 386.0;

  /// Línea del suelo (fracción del alto): ahí se apoyan casas, árboles, farolas y el bus.
  static const roadFrac = 375 / 386;

  /// Cuánto pesa el amanecer/atardecer (0 de día pleno y de noche cerrada, 1 a media transición).
  double _twilight(CoverScene sc) => (4 * sc.night * (1 - sc.night)).clamp(0.0, 1.0).toDouble();

  /// Color de la ciudad del fondo según la hora y el clima: periwinkle de día, con el brillo del
  /// horizonte al amanecer y al atardecer, azul oscuro de noche, y gris si hay nubes o lluvia.
  Color _far(CoverScene sc, Color c) {
    if (darkBackground.value) c = grayCool(c, .95); // modo oscuro: ciudad gris-blanca, sin rosa ni morado
    final glow = Color.lerp(c, sc.skyBottom, .38 * _twilight(sc))!;
    final grayT = (sc.cloudiness * .6 + sc.rain * .2).clamp(0.0, 1.0).toDouble();
    final cloudy = Color.lerp(glow, sc.far, grayT)!;
    // De noche la ciudad sigue al cielo: en modo oscuro, un poco más clara que el horizonte.
    final nightC = darkBackground.value ? Color.lerp(sc.skyBottom, const Color(0xFFFFFFFF), .07)! : Color.lerp(const Color(0xFF252A55), sc.skyMid, .25)!;
    return Color.lerp(cloudy, nightC, (.85 * sc.night).clamp(0.0, 1.0).toDouble())!;
  }

  /// Igual para las casas rosa: se calientan con el horizonte, se apagan con las nubes y la lluvia,
  /// y de noche pasan a un morado oscuro.
  Color _hue(CoverScene sc, Color c) {
    if (darkBackground.value) c = Color.lerp(grayCool(c, 1), Colors.white, .08)!; // modo oscuro: casas gris claro
    final glow = Color.lerp(c, sc.skyBottom, .22 * _twilight(sc))!;
    final grayT = (sc.cloudiness * .55 + sc.rain * .2).clamp(0.0, 1.0).toDouble();
    final cloudy = Color.lerp(glow, const Color(0xFF8C8390), grayT)!;
    final nightH = darkBackground.value ? Color.lerp(sc.skyBottom, const Color(0xFFFFFFFF), .13)! : const Color(0xFF3A2C42);
    return Color.lerp(cloudy, nightH, (.8 * sc.night).clamp(0.0, 1.0).toDouble())!;
  }

  /// Capa cercana: tres casas rosa (de dos pisos con ventanas cuadradas, de un piso con ventanas
  /// pequeñas y colonial con arcos). Las ventanas se encienden al anochecer. Devuelve los aleros
  /// (para las luces de fiesta).
  List<Rect> _skyline(Canvas canvas, Size size, CoverScene sc, double s) {
    final sx = size.width / _refW;
    final sy = size.height / _refH;
    final p = Paint();
    // Las casas se agrandan por [g] alrededor del centro de cada una y apoyadas en el suelo.
    const g = 1.0;
    var ax = 0.0;
    double X(double d) => (ax + (d - ax) * g) * sx;
    double Y(double d) => (375 - (375 - d) * g) * sy;

    void fill(double x0, double y0, double x1, double y1, Color c, {double r = 0}) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(X(x0), Y(y0), X(x1), Y(y1)), Radius.circular(r * sy * g)), p..color = _hue(sc, c));
    }

    void win(double x0, double y0, double x1, double y1, Color day, int i, {bool arch = false}) {
      final on = ((sc.lit * .7 - ((i * .37) % 1.0)) * 6).clamp(0.0, 1.0).toDouble();
      final col = Color.lerp(_hue(sc, day), _warm, on * .95)!;
      final rc = Rect.fromLTRB(X(x0), Y(y0), X(x1), Y(y1));
      final rr = arch
          ? RRect.fromRectAndCorners(rc, topLeft: Radius.circular(rc.width / 2), topRight: Radius.circular(rc.width / 2))
          : RRect.fromRectAndRadius(rc, Radius.circular(2.5 * sy * g));
      canvas.drawRRect(rr, p..color = col);
    }

    const wallPink = Color(0xFFEDBADB);
    const wallDeep = Color(0xFFEE97C4);
    const stripe = Color(0xFFE9A5CB);
    const base = 375.0;

    // Muro rosa de relleno entre la casa 1 y la 2 (casi todo queda detrás del árbol).
    ax = 195;
    fill(158, 300, 232, base, const Color(0xFFE8AFCF));

    // ── Casa 1: dos pisos, cuatro ventanas cuadradas y dos altas abajo ──
    ax = 106.5;
    fill(55, 237, 158, base, wallPink);
    fill(55, 237, 158, 241, const Color(0xFFEFA6CA));
    fill(55, 317, 158, 323, stripe);
    const upper = Color(0xFF5E6EA6);
    win(78, 256, 98, 275, upper, 1);
    win(115, 256, 136, 275, upper, 2);
    win(78, 286, 98, 306, upper, 3);
    win(115, 286, 136, 306, upper, 4);
    const lower = Color(0xFF7E89C6);
    win(79, 334, 102, 366, lower, 5);
    win(111, 334, 136, 366, lower, 6);

    // ── Casa 2: un piso largo con cuatro ventanas pequeñas arriba ──
    ax = 297;
    fill(228, 291, 366, base, const Color(0xFFEDB6D6));
    fill(228, 291, 366, 296, const Color(0xFFF0A0C4));
    fill(228, 334, 366, 339, stripe);
    const small = Color(0xFF6470A4);
    win(237, 303, 249, 317, small, 7);
    win(262, 303, 275, 317, small, 8);
    win(285, 303, 298, 317, small, 9);
    win(310, 303, 323, 317, small, 10);
    win(230, 349, 249, 370, small, 11);
    win(265, 349, 280, 370, small, 12);

    // ── Casa 3: colonial, rosa fuerte, con ventana y puerta en arco (la tapa casi toda el bus) ──
    ax = 432.5;
    fill(365, 270, 500, base, wallDeep);
    fill(383, 262, 461, 270, const Color(0xFFEBA1C6));
    fill(365, 270, 500, 277, const Color(0xFFE787B5));
    fill(365, 330, 500, 336, const Color(0xFFF5B2D3));
    fill(390, 290, 414, 325, const Color(0xFFFFC9E4), r: 12); // marco claro de la ventana
    win(392, 292, 412, 323, const Color(0xFF4F5A92), 13, arch: true);
    win(392, 346, 412, base, const Color(0xFF7080BC), 14, arch: true);

    double roofX(double a, double d) => (a + (d - a) * g) * sx;
    double roofY(double d) => (375 - (375 - d) * g) * sy;
    return [
      Rect.fromLTRB(roofX(106.5, 55), roofY(237), roofX(106.5, 158), roofY(237) + 3),
      Rect.fromLTRB(roofX(297, 228), roofY(291), roofX(297, 366), roofY(291) + 3),
      Rect.fromLTRB(roofX(432.5, 365), roofY(270), roofX(432.5, 500), roofY(270) + 3),
    ];
  }

  /// Capa lejana: edificios, torre con antena, Ángel de la Independencia y una cúpula, en periwinkle
  /// (se funden con el cielo). Una sola antena, con su luz roja de noche.
  void _farSkyline(Canvas canvas, Size size, CoverScene sc, double s) {
    final sx = size.width / _refW;
    final sy = size.height / _refH;
    final base = size.height * roadFrac;
    final p = Paint();
    double X(double d) => d * sx;
    double Y(double d) => d * sy;

    void block(double x0, double x1, double top, Color c) {
      final rc = Rect.fromLTRB(X(x0), Y(top), X(x1), base);
      canvas.drawRRect(RRect.fromRectAndCorners(rc, topLeft: Radius.circular(1.5 * sy), topRight: Radius.circular(1.5 * sy)), p..color = _far(sc, c));
    }

    const hazy = Color(0xFF9EA2E2);
    block(384, 412, 250, hazy);
    block(19, 62, 217, const Color(0xFF8B98E7));
    block(72, 90, 227, const Color(0xFFA3ADE8));
    block(101, 131, 207, const Color(0xFFA1ABE8));
    block(159, 207, 214, const Color(0xFF96A3E7));
    block(207, 220, 239, const Color(0xFF9AACEC));
    block(348, 383, 215, const Color(0xFF99ABEB));
    block(389, 433, 226, const Color(0xFF8598E7));
    block(401, 427, 217, const Color(0xFF99AEEF));
    block(645, 694, 224, const Color(0xFF919FE8));
    block(451, 481, 167, const Color(0xFF8294E6)); // torre

    // Antena de la torre (la única del horizonte) con su luz roja de noche.
    final ax = X(468);
    canvas.drawRect(Rect.fromLTRB(ax - X(1.5), Y(143.6), ax + X(1.5), Y(167) + 1), p..color = _far(sc, const Color(0xFF8097E5)));
    final blink = .5 + .5 * math.sin(2 * math.pi * s / 2);
    canvas.drawCircle(Offset(ax, Y(143.6)), 2.2 * sy, Paint()..color = const Color(0xFFFF5A7A).withOpacity(sc.night * (.35 + .65 * blink)));

    // ── Ángel de la Independencia ──
    final mon = _far(sc, const Color(0xFF9395DF));
    final monBase = _far(sc, const Color(0xFFA096D6));
    void col(double hw, double y0, double y1, Color c) =>
        canvas.drawRect(Rect.fromLTRB(X(285 - hw), Y(y0), X(285 + hw), Y(y1)), p..color = c);
    canvas.drawRRect(
      RRect.fromRectAndCorners(Rect.fromLTRB(X(242), Y(280), X(328), base), topLeft: Radius.circular(8 * sy), topRight: Radius.circular(4 * sy)),
      p..color = monBase,
    );
    col(33, 272, 281, monBase);
    col(24, 266, 273, mon);
    col(11, 254, 267, mon);
    col(14.5, 248, 255, mon);
    col(8, 206, 249, mon);
    col(13, 196, 207, mon);
    col(7.5, 189, 197, mon);
    canvas.drawOval(Rect.fromLTRB(X(279), Y(170), X(291), Y(191)), p..color = mon);
    canvas.drawCircle(Offset(X(285), Y(167)), 4 * sy, p..color = mon);
    for (final m in [1.0, -1.0]) {
      double wx(double d) => X(285 + (d - 285) * m);
      final wing = Path()
        ..moveTo(wx(285), Y(178))
        ..lineTo(wx(264), Y(164))
        ..lineTo(wx(266), Y(158))
        ..lineTo(wx(274), Y(162))
        ..lineTo(wx(278), Y(157))
        ..lineTo(wx(285), Y(168))
        ..close();
      canvas.drawPath(wing, p..color = mon);
    }

    // ── Cúpula: dome, tambor con tres ventanas, cornisa y base con arcos ──
    final domeC = _far(sc, const Color(0xFF7F8DD6));
    canvas.drawRect(Rect.fromLTRB(X(620), Y(266), X(640), base), p..color = _far(sc, const Color(0xFF94A0EA)));
    canvas.drawRRect(
      RRect.fromRectAndCorners(Rect.fromLTRB(X(492), Y(250), X(620), base), topLeft: Radius.circular(26 * sy)),
      p..color = _far(sc, const Color(0xFF9A9CE6)),
    );
    canvas.drawRect(Rect.fromLTRB(X(517), Y(251), X(618), Y(254)), p..color = _far(sc, const Color(0xFF8E8FD8)));
    canvas.drawRect(Rect.fromLTRB(X(517), Y(220), X(611), Y(252)), p..color = _far(sc, const Color(0xFF8390DF)));
    canvas.drawRect(Rect.fromLTRB(X(530), Y(220), X(598), Y(252)), p..color = _far(sc, const Color(0xFF9F9CE3)));
    for (final cx in [545.0, 564.0, 583.0]) {
      final w = Rect.fromLTRB(X(cx - 5), Y(229), X(cx + 5), Y(252));
      canvas.drawRRect(RRect.fromRectAndCorners(w, topLeft: Radius.circular(w.width / 2), topRight: Radius.circular(w.width / 2)), p..color = _far(sc, const Color(0xFF7387D0)));
      final a = Rect.fromLTRB(X(cx - 6.5), Y(262), X(cx + 6.5), base);
      canvas.drawRRect(RRect.fromRectAndCorners(a, topLeft: Radius.circular(a.width / 2), topRight: Radius.circular(a.width / 2)), p..color = _far(sc, const Color(0xFF7087CA)));
    }
    canvas.drawArc(Rect.fromLTRB(X(523), Y(192), X(604), Y(248)), math.pi, math.pi, true, p..color = domeC);
  }

  void _ground(Canvas canvas, Size size, CoverScene sc, double s) {
    final w = size.width;
    final h = size.height;
    final roadTop = h * roadFrac;
    final sy = h / _refH;
    final sx = w / _refW;

    // Banqueta: de la línea del suelo hasta abajo (la calle es el fondo de la pantalla).
    canvas.drawRect(Rect.fromLTWH(0, roadTop, w, h - roadTop), Paint()..color = sc.ground);

    _vegetation(canvas, size, sc, s, roadTop);

    // Farolas: poste oscuro, farol crema que se enciende con la luz que baja.
    final dark = sc.night * .35;
    Color c(Color x) => Color.lerp(x, Colors.black, dark)!;
    final p = Paint();
    final on = ((sc.lit - .1) / .5).clamp(0.0, 1.0).toDouble();
    for (final lx in const [42.0, 336.5, 700.0]) {
      final cx = lx * sx;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(cx - 6.5 * sy, roadTop - 9 * sy, cx + 6.5 * sy, roadTop), Radius.circular(2 * sy)), p..color = c(const Color(0xFF312E4D)));
      canvas.drawRect(Rect.fromLTRB(cx - 1.8 * sy, roadTop - 64 * sy, cx + 1.8 * sy, roadTop - 8 * sy), p..color = c(const Color(0xFF393149)));
      canvas.drawRect(Rect.fromLTRB(cx - 6.5 * sy, roadTop - 66 * sy, cx + 6.5 * sy, roadTop - 62 * sy), p..color = c(const Color(0xFF3E3457)));
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTRB(cx - 5.5 * sy, roadTop - 78 * sy, cx + 5.5 * sy, roadTop - 66 * sy)),
        p..color = Color.lerp(const Color(0xFFFFF3D9), _warm, on)!,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTRB(cx - 8.5 * sy, roadTop - 86 * sy, cx + 8.5 * sy, roadTop - 77 * sy), topLeft: Radius.circular(6 * sy), topRight: Radius.circular(6 * sy), bottomLeft: Radius.circular(2 * sy), bottomRight: Radius.circular(2 * sy)),
        p..color = c(const Color(0xFF3E3457)),
      );
    }
  }

  /// Filtro de color de la vegetación: la misma luz de la escena (más oscuro y frío de noche,
  /// cálido al amanecer y atardecer). Así los PNG cambian solos con la hora del día.
  ColorFilter _treeFilter(CoverScene sc) {
    final dim = (.12 + .6 * sc.night).clamp(0.0, 1.0).toDouble();
    final tint = _city(sc, Color.lerp(sc.skyBottom, sc.near, dim)!, 1.6);
    final amount = (.10 + .58 * sc.night + .12 * (1 - sc.night)).clamp(0.0, 1.0).toDouble();
    return ColorFilter.mode(tint.withOpacity(amount), BlendMode.srcATop);
  }

  /// Dibuja [img] apoyado en [base], con la altura [height] (mantiene la proporción) y un balanceo
  /// leve con el viento. Devuelve el ancho dibujado.
  double _plant(Canvas canvas, ui.Image img, Offset base, double height, double sway, Paint paint) {
    final w = height * img.width / img.height;
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(sway * .006);
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(-w / 2, -height, w, height),
      paint,
    );
    canvas.restore();
    return w;
  }

  /// Árboles y arbustos (PNG) en las posiciones de la ilustración de referencia (x y alto en 719 × 386),
  /// teñidos con la luz del momento. Si los PNG aún no cargaron no se dibuja nada.
  /// Orden de `plants`: árbol, pino, palmera, arbusto.
  void _vegetation(Canvas canvas, Size size, CoverScene sc, double s, double roadTop) {
    if (plants.length < 4) return;
    final sx = size.width / _refW;
    final sy = size.height / _refH;
    final paint = Paint()
      ..colorFilter = _treeFilter(sc)
      ..filterQuality = FilterQuality.medium;

    // (imagen, x centro, alto)
    const items = <(int, double, double)>[
      (0, 33, 118), // árbol grande, a la izquierda
      (0, 200, 84),
      (0, 293, 58),
      (0, 507, 110), // detrás del bus
      (0, 699, 120), // grande, a la derecha del bus
      (3, 78, 20), // arbustos
      (3, 165, 10),
      (3, 359, 7),
    ];
    for (var i = 0; i < items.length; i++) {
      final (img, x, hh) = items[i];
      final sway = math.sin(2 * math.pi * (s / 6 + i * .23)) * 1.2 * sy * (img == 3 ? .5 : 1);
      _plant(canvas, plants[img], Offset(x * sx, roadTop + 1), hh * sy, sway, paint);
    }
  }

  // ───────────────────────────── capa delantera ─────────────────────────────

  void _paintFront(Canvas canvas, Size size, CoverScene sc, double s) {
    _rain(canvas, size, sc, s);
    sc.festivals.forEach((f, weight) {
      _fade(canvas, size, weight, () => _festivalFront(canvas, size, sc, s, f));
    });
  }

  // ───────────────────────────── el bus (las salpicaduras no lo tocan) ─────────────────────────────

  /// Dónde queda el bus en la portada (misma cuenta que `CoverImage`). Null si no se dibuja.
  Rect? _busRect(Size size) {
    if (!showBus) return null;
    final busW = (size.width * (compact ? .5 : .56) * busScale).clamp(60.0, 300.0).toDouble();
    final right = size.width - size.width * .04;
    final bottom = size.height - size.height * (compact ? .004 : -.012);
    return Rect.fromLTRB(right - busW, bottom - busW * busAspect, right, bottom);
  }

  /// Techo del bus, donde caen parte de la lluvia, la nieve y lo demás que baja del cielo: franja de X
  /// que cubre y Y de la lámina de arriba (un poco por dentro del PNG, que deja aire). Null sin bus.
  (double, double, double)? _busRoof(Size size) {
    final r = _busRect(size);
    if (r == null) return null;
    return (r.left + r.width * .04, r.right - r.width * .03, r.top + r.height * .05);
  }

  /// ¿Esta partícula [i] cae sobre el techo del bus y ya lo tocó? Más o menos la mitad se posa en el
  /// techo (y deja de verse); la otra mitad pasa por delante del bus hasta la calle.
  bool _landedOnBus((double, double, double)? roof, int i, double x, double y) =>
      roof != null && _h(i, 14) < .55 && x >= roof.$1 && x <= roof.$2 && y >= roof.$3;

  // ───────────────────────────── lluvia ─────────────────────────────

  /// Gotas inclinadas que caen delante del camión hasta la calle, donde cada una se estrella y
  /// deja su salpicadura justo en el punto de caída (nunca sobre el bus); un velo azul-gris y, con tormenta, relámpagos.
  /// Los periodos dividen exactamente [loopSeconds], así el ciclo no da saltos.
  void _rain(Canvas canvas, Size size, CoverScene sc, double s) {
    final r = sc.rain;
    if (r <= .02) return;
    final w = size.width;
    final h = size.height;
    final k = (h / 300).clamp(.5, 1.4).toDouble();
    canvas.drawRect(Offset.zero & size, Paint()..color = CoverScene.rainVeil.withOpacity(CoverScene.rainVeilOpacity(r)));

    // La calle ocupa de roadTop + 12 % hasta abajo (ver `_ground`): ahí caen las gotas.
    final roadTop = h * roadFrac;
    final bandTop = roadTop + (h - roadTop) * .16;
    final bandH = math.max(h - bandTop - 3 * k, 1.0);

    const periods = [.625, .75, .9375, 1.25];
    const fall = .72; // parte del ciclo que la gota va cayendo; el resto es la salpicadura
    // En Navidad no llueve: la lluvia se cambia por una nevada más intensa (ver `_snow`).
    final snowy = (sc.festivals[Festival.navidad] ?? 0).clamp(0.0, 1.0).toDouble();
    final n = ((40 + 130 * r) * (1 - snowy)).round();
    final len = 16 * k;
    const slant = .22;
    const tone = Color(0xFFDCE6F2);
    // La lluvia cae por delante del bus (se ve completa), pero las salpicaduras son del suelo: se
    // recortan donde está el bus (salvo las del techo) para que no aparezcan sobre su cuerpo.
    final busRect = _busRect(size);
    final roof = _busRoof(size);
    final paths = _RainPaths(); // gotas y salpicaduras de la calle
    final onTop = _RainPaths(); // salpicaduras del techo del bus (esas sí van sobre él)
    final belowBus = busRect == null ? bandTop : math.max(bandTop, busRect.bottom + 4 * k); // la calle de abajo del bus
    for (var i = 0; i < n; i++) {
      final q = (s / periods[i % 4] + _h(i, 11)) % 1.0;
      final landX = _h(i, 12) * w;
      // Frente al bus la gota sigue hasta la calle que queda debajo de él.
      final overBus = busRect != null && landX >= busRect.left - 10 * k && landX <= busRect.right + 10 * k;
      // Sobre el bus: unas gotas se quedan en el techo y otras siguen hasta la calle de abajo.
      final onRoof = roof != null && landX >= roof.$1 && landX <= roof.$2 && _h(i, 14) < .55;
      final landY = onRoof ? roof!.$3 : h - 1; // techo del bus, o la línea de la carretera (donde acaba la banqueta gris)
      final into = onRoof ? onTop : paths;
      if (q < fall) {
        // La cabeza de la gota baja del borde de arriba hasta tocar el suelo en (landX, landY).
        final headY = -len + (q / fall) * (landY + len);
        final headX = landX + (landY - headY) * slant;
        paths.drops.moveTo(headX + len * slant, headY - len);
        paths.drops.lineTo(headX, headY);
      } else {
        // Salpicadura: un anillo aplanado (perspectiva del suelo) que se abre y unas gotitas que saltan.
        final t = (q - fall) / (1 - fall);
        final rx = (1.5 + 6.5 * t) * k;
        final ry = onRoof ? rx * .22 : .25 * k; // en el suelo, plana (una línea); en el techo como antes
        (t < .5 ? into.rings : into.ringsFading).addOval(Rect.fromCenter(center: Offset(landX, landY), width: rx * 2, height: ry * 2));
        if (t < .7) {
          final up = math.sin(math.pi * t / .7) * 6 * k;
          for (final side in const [-1.0, 1.0]) {
            final dx = side * (1.5 + 5 * t) * k;
            into.bits.addOval(Rect.fromCircle(center: Offset(landX + dx, landY - up - 1), radius: .8 * k));
          }
          into.bits.addOval(Rect.fromCircle(center: Offset(landX, landY - up * 1.2 - 1), radius: .7 * k));
        }
      }
    }

    canvas.drawPath(
      paths.drops,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.1 * k
        ..color = tone.withOpacity(.30 + .30 * r),
    );
    canvas.save();
    if (busRect != null) canvas.clipPath(Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), Path()..addRect(busRect)));
    canvas.drawPath(
      paths.rings,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9 * k
        ..color = tone.withOpacity(.32 + .25 * r),
    );
    canvas.drawPath(
      paths.ringsFading,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7 * k
        ..color = tone.withOpacity((.32 + .25 * r) * .45),
    );
    canvas.drawPath(paths.bits, Paint()..color = tone.withOpacity(.45 + .25 * r));
    canvas.restore();
    // Salpicaduras del techo: sin recorte, justo donde la gota toca la lámina.
    canvas.drawPath(
      onTop.rings,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9 * k
        ..color = tone.withOpacity(.32 + .25 * r),
    );
    canvas.drawPath(
      onTop.ringsFading,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7 * k
        ..color = tone.withOpacity((.32 + .25 * r) * .45),
    );
    canvas.drawPath(onTop.bits, Paint()..color = tone.withOpacity(.45 + .25 * r));

    if (sc.storm) {
      // Destello breve cada 6 s (6 divide 600).
      final t = s % 6.0;
      final flash = t < .12 ? 1 - t / .12 : (t > .3 && t < .4 ? .6 * (1 - (t - .3) / .1) : 0.0);
      if (flash > 0) canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white.withOpacity(.35 * flash));
    }
  }

  // ───────────────────────────── fiestas ─────────────────────────────

  /// Dibuja [draw] con opacidad de grupo [weight] (para que una fiesta entre y salga suave).
  void _fade(Canvas canvas, Size size, double weight, VoidCallback draw) {
    if (weight >= .995) {
      draw();
      return;
    }
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withOpacity(weight.clamp(0.0, 1.0)));
    draw();
    canvas.restore();
  }

  /// Decoración que va detrás de los edificios (cielo).
  void _festivalSky(Canvas canvas, Size size, CoverScene sc, double s) {
    sc.festivals.forEach((f, weight) {
      _fade(canvas, size, weight, () {
        switch (f) {
          case Festival.anioNuevo:
            _fireworks(canvas, size, sc, s, const [Color(0xFFFFD166), Color(0xFFF7B5CD), Colors.white, Color(0xFF7BDFF2)]);
          case Festival.independencia:
            _fireworks(canvas, size, sc, s, const [Color(0xFF2FBF71), Colors.white, Color(0xFFE5383B)]);
          case Festival.reyes:
            _bethlehemStar(canvas, size, s);
          default:
            break;
        }
      });
    });
  }

  /// Decoración que va delante de los edificios pero detrás del camión.
  void _festivalBack(Canvas canvas, Size size, CoverScene sc, double s, List<Rect> roofs) {
    sc.festivals.forEach((f, weight) {
      _fade(canvas, size, weight, () {
        switch (f) {
          case Festival.navidad:
            _snowGround(canvas, size, sc);
          case Festival.reyes:
            _roofLights(canvas, sc, roofs, s, const [Color(0xFFFFD166), Color(0xFFFFF1B8)]);
          case Festival.cincoMayo:
          case Festival.independencia:
            _bunting(canvas, size, const [Color(0xFF2FBF71), Colors.white, Color(0xFFE5383B)], rows: 2);
          case Festival.muertos:
            _bunting(canvas, size, const [Color(0xFFFF9F1C), Color(0xFFE63B8B), Color(0xFF8E5BD9), Color(0xFFFFD166), Color(0xFF4CC9F0)], rows: 2);
          default:
            break;
        }
        // Objetos chicos sobre la banqueta, a la escala de árboles y arbustos.
        _groundProps(canvas, size, sc, s, f);
      });
    });
  }

  /// Partículas y adornos que pasan por delante de todo.
  void _festivalFront(Canvas canvas, Size size, CoverScene sc, double s, Festival f) {
    switch (f) {
      case Festival.navidad:
        _snowRoof(canvas, size, sc);
        _snow(canvas, size, s, heavy: sc.rain);
      case Festival.anioNuevo:
        _confetti(canvas, size, s, const [Color(0xFFFFD166), Color(0xFFF7B5CD), Colors.white, Color(0xFF7BDFF2)]);
      case Festival.reyes:
        _sparkles(canvas, size, s);
      case Festival.amor:
        _hearts(canvas, size, s);
      case Festival.ninos:
        _balloons(canvas, size, s);
      case Festival.cincoMayo:
      case Festival.independencia:
        _confetti(canvas, size, s, const [Color(0xFF2FBF71), Colors.white, Color(0xFFE5383B)]);
      case Festival.madres:
        _petals(canvas, size, s, const [Color(0xFFF7B5CD), Colors.white, Color(0xFFE97FA7), Color(0xFFFFE3EE)]);
      case Festival.halloween:
        _bats(canvas, size, s);
      case Festival.muertos:
        _petals(canvas, size, s, const [Color(0xFFFF9F1C), Color(0xFFFFB627), Color(0xFFFFD166), Color(0xFFFF7B00)]);
      case Festival.guadalupe:
        _petals(canvas, size, s, const [Color(0xFFE63B5E), Color(0xFFF7B5CD), Colors.white, Color(0xFFD94F86)]);
    }
  }

  /// Foco de luces a lo largo de los techos de los edificios cercanos.
  void _roofLights(Canvas canvas, CoverScene sc, List<Rect> roofs, double s, List<Color> colors) {
    final wire = Paint()
      ..color = Colors.black.withOpacity(.3)
      ..strokeWidth = 1;
    for (var i = 0; i < roofs.length; i++) {
      final r = roofs[i];
      canvas.drawLine(Offset(r.left + 2, r.top - 1), Offset(r.right - 2, r.top - 1), wire);
      var j = 0;
      for (var x = r.left + 5; x < r.right - 3; x += 9) {
        final tw = .55 + .45 * math.sin(2 * math.pi * (s / 3 + i * .37 + j * .19));
        final c = colors[(i + j) % colors.length];
        canvas.drawCircle(Offset(x, r.top - 1), 4, Paint()..color = c.withOpacity(.22 * tw * (.4 + .6 * sc.night)));
        canvas.drawCircle(Offset(x, r.top - 1), 1.9, Paint()..color = c.withOpacity(.55 + .45 * tw));
        j++;
      }
    }
  }

  /// Banderines de papel picado colgados de lado a lado.
  void _bunting(Canvas canvas, Size size, List<Color> colors, {int rows = 1}) {
    final w = size.width;
    final h = size.height;
    final u = (h / 300).clamp(.6, 1.4).toDouble();
    for (var r = 0; r < rows; r++) {
      final y0 = h * (.27 + r * .08);
      final sag = h * (.07 - r * .015);
      final string = Path()..moveTo(0, y0);
      string.quadraticBezierTo(w / 2, y0 + 2 * sag, w, y0);
      canvas.drawPath(
        string,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withOpacity(.6),
      );
      final step = 26 * u;
      var i = 0;
      for (var x = step / 2 + r * step / 2; x < w; x += step) {
        final t = x / w;
        final y = y0 + 4 * sag * t * (1 - t);
        final fw = 8 * u;
        final fh = 18 * u;
        final flag = Path()
          ..moveTo(x - fw, y)
          ..lineTo(x + fw, y)
          ..lineTo(x + fw, y + fh)
          ..lineTo(x + fw / 2, y + fh + 4 * u)
          ..lineTo(x, y + fh)
          ..lineTo(x - fw / 2, y + fh + 4 * u)
          ..lineTo(x - fw, y + fh)
          ..close();
        canvas.drawPath(flag, Paint()..color = colors[i % colors.length]);
        // Calados del papel picado.
        canvas.drawCircle(Offset(x, y + fh * .42), 2.2 * u, Paint()..color = Colors.black.withOpacity(.14));
        i++;
      }
    }
  }

  /// Fuegos artificiales: solo se ven cuando oscurece.
  void _fireworks(Canvas canvas, Size size, CoverScene sc, double s, List<Color> colors) {
    final vis = ((sc.night - .3) / .5).clamp(0.0, 1.0).toDouble();
    if (vis <= .01) return;
    final w = size.width;
    final h = size.height;
    const xs = [.18, .46, .74];
    const ys = [.3, .2, .28];
    for (var i = 0; i < 3; i++) {
      final p = ((s + i * 2.0) / 6.0) % 1.0;
      if (p > .85) continue;
      final q = p / .85;
      final inv = 1 - q;
      final ease = 1 - inv * inv * inv;
      final r = h * .16 * ease;
      final alpha = vis * math.pow(inv, 1.4).toDouble();
      final cx = w * xs[i];
      final cy = h * ys[i];
      if (q < .1) canvas.drawCircle(Offset(cx, cy), 5 * (1 - q * 10), Paint()..color = Colors.white.withOpacity(vis));
      for (var k = 0; k < 16; k++) {
        final ang = k * 2 * math.pi / 16 + i * .4;
        final sag = q * q * h * .05;
        final c = colors[(k + i) % colors.length];
        final d = Offset(cx + math.cos(ang) * r, cy + math.sin(ang) * r + sag);
        final tail = Offset(cx + math.cos(ang) * r * .82, cy + math.sin(ang) * r * .82 + sag * .7);
        canvas.drawCircle(d, 1.7 * (1 - q * .5), Paint()..color = c.withOpacity(alpha));
        canvas.drawCircle(tail, 1.1, Paint()..color = c.withOpacity(alpha * .5));
      }
    }
  }

  /// Estrella de Belén con su resplandor.
  void _bethlehemStar(Canvas canvas, Size size, double s) {
    final c = Offset(size.width * .14, size.height * .36);
    final r = size.height * .07 * (1 + .08 * math.sin(2 * math.pi * s / 4));
    canvas.drawCircle(
      c,
      r * 3,
      Paint()..shader = ui.Gradient.radial(c, r * 3, [const Color(0xFFFFE08A).withOpacity(.5), const Color(0xFFFFE08A).withOpacity(0)]),
    );
    _star4(canvas, c, r, const Color(0xFFFFD166));
    _star4(canvas, c, r * .55, Colors.white);
  }

  /// Rayos dorados que salen del horizonte.

  // ───────────────────── objetos de fiesta en el suelo ─────────────────────

  /// Oscurece un color con la noche (igual que la vegetación) para que no brille sobre la ciudad.
  Color _dim(Color c, CoverScene sc) => Color.lerp(c, sc.near, (.55 * sc.night).clamp(0.0, 1.0).toDouble())!;

  /// Pone sobre la banqueta objetos chicos de la fiesta (calabazas, flores, regalos, banderitas…).
  /// Miden pocos píxeles (a escala de arbustos y farolas, no de edificios) y su reparto cambia cada
  /// año: la semilla incluye el año, así que cada temporada la ciudad se ve un poco distinta.
  void _groundProps(Canvas canvas, Size size, CoverScene sc, double s, Festival f) {
    switch (f) {
      case Festival.anioNuevo:
      case Festival.ninos:
        return; // esas fiestas son de cielo y partículas
      default:
        break;
    }
    final w = size.width;
    final h = size.height;
    final k = (h / 300).clamp(.4, 1.4).toDouble();
    final y = h * roadFrac + 2 * k;
    final rnd = _Rng(1000 + DateTime.now().year * 7 + f.index * 131);
    var x = (10 + rnd.next() * 30) * k;
    var i = 0;
    while (x < w - 8 * k) {
      final v = rnd.next();
      final sz = rnd.next();
      final base = Offset(x, y);
      var gap = 48 + rnd.next() * 70;
      switch (f) {
        case Festival.halloween:
          // Grupitos de 1 a 3 calabazas, unas con cara y otras lisas.
          final n = 1 + (v * 3).floor().clamp(0, 2);
          for (var j = 0; j < n; j++) {
            final r = (j == 0 ? 5.5 + sz * 2.5 : 3.6 + rnd.next() * 1.6) * k;
            _pumpkin(canvas, sc, Offset(x + j * 8 * k - (n - 1) * 4 * k, y + (j.isOdd ? 1.2 * k : 0)), r, face: r > 5.2 * k);
          }
          gap += 16;
        case Festival.muertos:
          _marigolds(canvas, sc, base, k, s, i, candle: v > .55);
          gap = 40 + rnd.next() * 50;
        case Festival.navidad:
          if (v < .5) {
            _poinsettia(canvas, sc, base, 4.4 * k);
          } else {
            _gift(canvas, sc, base, (5.5 + sz * 3) * k, const [Color(0xFFE5383B), Color(0xFF2FBF71), Color(0xFF4CC9F0), Color(0xFFFFD166)][(v * 40).floor() % 4]);
          }
        case Festival.reyes:
          _gift(canvas, sc, base, (5.5 + sz * 3) * k, const [Color(0xFFFFD166), Color(0xFF8E5BD9), Color(0xFFE63B8B)][(v * 30).floor() % 3]);
        case Festival.amor:
        case Festival.guadalupe:
          _rose(canvas, sc, base, k, f == Festival.amor ? const Color(0xFFE5383B) : (v > .5 ? const Color(0xFFE63B5E) : const Color(0xFFF7B5CD)));
        case Festival.madres:
          _daisy(canvas, sc, base, k, v > .5 ? Colors.white : const Color(0xFFF7B5CD));
        case Festival.cincoMayo:
        case Festival.independencia:
          _flag(canvas, sc, base, k, s, i);
          gap += 10;
        default:
          break;
      }
      x += gap * k;
      i++;
    }
  }

  /// Calabaza chica con costillas y, si es grande, cara que brilla de noche.
  void _pumpkin(Canvas canvas, CoverScene sc, Offset base, double r, {required bool face}) {
    final c = Offset(base.dx, base.dy - r * .8);
    canvas.drawOval(Rect.fromCenter(center: base, width: r * 2.2, height: r * .5), Paint()..color = Colors.black.withOpacity(.2));
    final body = _dim(const Color(0xFFFF8A1F), sc);
    final rib = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.6, r * .12)
      ..color = _dim(const Color(0xFFD96A00), sc);
    canvas.drawOval(Rect.fromCenter(center: c, width: r * 2, height: r * 1.7), Paint()..color = body);
    canvas.drawOval(Rect.fromCenter(center: c, width: r * 1.1, height: r * 1.7), rib);
    canvas.drawLine(Offset(c.dx, c.dy - r * .85), Offset(c.dx, c.dy + r * .85), rib);
    canvas.drawRect(Rect.fromLTWH(c.dx - r * .1, c.dy - r * 1.1, r * .22, r * .38), Paint()..color = _dim(const Color(0xFF3E7D32), sc));
    if (!face) return;
    final glow = Color.lerp(const Color(0xFF3B1A00), const Color(0xFFFFE08A), sc.night)!;
    if (sc.night > .3) canvas.drawCircle(c, r * 1.7, Paint()..color = const Color(0xFFFFB627).withOpacity(.16 * sc.night));
    final fp = Paint()..color = glow;
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - r * .55, c.dy - r * .05)
        ..lineTo(c.dx - r * .15, c.dy - r * .05)
        ..lineTo(c.dx - r * .35, c.dy - r * .45)
        ..close()
        ..moveTo(c.dx + r * .15, c.dy - r * .05)
        ..lineTo(c.dx + r * .55, c.dy - r * .05)
        ..lineTo(c.dx + r * .35, c.dy - r * .45)
        ..close()
        ..moveTo(c.dx - r * .5, c.dy + r * .22)
        ..lineTo(c.dx - r * .25, c.dy + r * .5)
        ..lineTo(c.dx, c.dy + r * .25)
        ..lineTo(c.dx + r * .25, c.dy + r * .5)
        ..lineTo(c.dx + r * .5, c.dy + r * .22)
        ..lineTo(c.dx + r * .5, c.dy + r * .55)
        ..lineTo(c.dx - r * .5, c.dy + r * .55)
        ..close(),
      fp,
    );
  }

  /// Regalo chico con moño.
  void _gift(Canvas canvas, CoverScene sc, Offset base, double g, Color color) {
    final box = Rect.fromLTWH(base.dx - g / 2, base.dy - g, g, g);
    canvas.drawOval(Rect.fromCenter(center: base, width: g * 1.3, height: g * .25), Paint()..color = Colors.black.withOpacity(.2));
    canvas.drawRect(box, Paint()..color = _dim(color, sc));
    final ribbon = Paint()..color = _dim(Colors.white, sc).withOpacity(.9);
    canvas.drawRect(Rect.fromLTWH(base.dx - g * .08, box.top, g * .16, g), ribbon);
    canvas.drawRect(Rect.fromLTWH(box.left, base.dy - g * .58, g, g * .16), ribbon);
    canvas.drawCircle(Offset(base.dx - g * .16, box.top - g * .08), g * .15, ribbon);
    canvas.drawCircle(Offset(base.dx + g * .16, box.top - g * .08), g * .15, ribbon);
  }

  /// Nochebuena: hojas verdes y cinco pétalos rojos.
  void _poinsettia(Canvas canvas, CoverScene sc, Offset base, double r) {
    final c = Offset(base.dx, base.dy - r * .9);
    final leaf = Paint()..color = _dim(const Color(0xFF2E7D32), sc);
    final petal = Paint()..color = _dim(const Color(0xFFD7263D), sc);
    for (var a = 0; a < 3; a++) {
      canvas.save();
      canvas.translate(c.dx, c.dy + r * .3);
      canvas.rotate(-1.1 + a * 1.1);
      canvas.drawOval(Rect.fromCenter(center: Offset(0, -r * .5), width: r * .9, height: r * 1.5), leaf);
      canvas.restore();
    }
    for (var a = 0; a < 5; a++) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(a * 2 * math.pi / 5);
      canvas.drawOval(Rect.fromCenter(center: Offset(0, -r * .55), width: r * .8, height: r * 1.2), petal);
      canvas.restore();
    }
    canvas.drawCircle(c, r * .22, Paint()..color = const Color(0xFFFFD166));
  }

  /// Cempasúchil en montoncito; algunos llevan una veladora que parpadea de noche.
  void _marigolds(Canvas canvas, CoverScene sc, Offset base, double k, double s, int i, {required bool candle}) {
    canvas.drawOval(Rect.fromCenter(center: Offset(base.dx, base.dy - 1.5 * k), width: 14 * k, height: 4.5 * k), Paint()..color = _dim(const Color(0xFF2E7D32), sc));
    const spots = [Offset(-4.5, -3.8), Offset(0, -5.2), Offset(4.5, -3.6), Offset(-2, -2.6), Offset(2.4, -2.4)];
    for (var j = 0; j < spots.length; j++) {
      final c = base + spots[j] * k;
      canvas.drawCircle(c, 2.4 * k, Paint()..color = _dim(j.isEven ? const Color(0xFFFF9F1C) : const Color(0xFFFFB627), sc));
      canvas.drawCircle(c, 1.1 * k, Paint()..color = _dim(const Color(0xFFE67700), sc));
    }
    if (!candle) return;
    final cx = base.dx + 9 * k;
    canvas.drawRect(Rect.fromLTWH(cx - 1.1 * k, base.dy - 6 * k, 2.2 * k, 6 * k), Paint()..color = _dim(const Color(0xFFFFF1D6), sc));
    final fl = .75 + .25 * math.sin(2 * math.pi * (s / 1.4 + i * .31));
    final on = (.35 + .65 * sc.night);
    canvas.drawCircle(Offset(cx, base.dy - 7.6 * k), 3.2 * k, Paint()..color = const Color(0xFFFFB627).withOpacity(.2 * on * fl));
    canvas.drawOval(Rect.fromCenter(center: Offset(cx, base.dy - 7.6 * k), width: 1.6 * k, height: 2.8 * k * fl), Paint()..color = const Color(0xFFFFD166).withOpacity(on));
  }

  /// Rosa chica con tallo y dos hojas.
  void _rose(Canvas canvas, CoverScene sc, Offset base, double k, Color color) {
    final stem = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 * k
      ..color = _dim(const Color(0xFF2E7D32), sc);
    final top = Offset(base.dx, base.dy - 9 * k);
    canvas.drawLine(base, top, stem);
    canvas.drawOval(Rect.fromCenter(center: Offset(base.dx - 2 * k, base.dy - 4 * k), width: 3.4 * k, height: 1.6 * k), Paint()..color = _dim(const Color(0xFF2E7D32), sc));
    canvas.drawOval(Rect.fromCenter(center: Offset(base.dx + 2 * k, base.dy - 5.6 * k), width: 3.4 * k, height: 1.6 * k), Paint()..color = _dim(const Color(0xFF2E7D32), sc));
    canvas.drawCircle(top, 2.9 * k, Paint()..color = _dim(color, sc));
    canvas.drawArc(Rect.fromCenter(center: top, width: 3 * k, height: 3 * k), .4, 4.4, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7 * k
      ..color = Colors.black.withOpacity(.22));
  }

  /// Margarita chica (Día de las Madres).
  void _daisy(Canvas canvas, CoverScene sc, Offset base, double k, Color petals) {
    final top = Offset(base.dx, base.dy - 8 * k);
    canvas.drawLine(base, top, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 * k
      ..color = _dim(const Color(0xFF2E7D32), sc));
    for (var a = 0; a < 6; a++) {
      final ang = a * math.pi / 3;
      canvas.drawCircle(top + Offset(math.cos(ang), math.sin(ang)) * 1.9 * k, 1.5 * k, Paint()..color = _dim(petals, sc));
    }
    canvas.drawCircle(top, 1.2 * k, Paint()..color = _dim(const Color(0xFFFFC145), sc));
  }

  /// Banderita tricolor en un palito, con un vaivén leve.
  void _flag(Canvas canvas, CoverScene sc, Offset base, double k, double s, int i) {
    final top = Offset(base.dx, base.dy - 15 * k);
    canvas.drawLine(base, top, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 * k
      ..color = _dim(const Color(0xFF8D6E63), sc));
    final wave = math.sin(2 * math.pi * (s / 2.5 + i * .27)) * .9 * k;
    const colors = [Color(0xFF2FBF71), Colors.white, Color(0xFFE5383B)];
    for (var j = 0; j < 3; j++) {
      canvas.drawRect(
        Rect.fromLTWH(top.dx + 1 * k + j * 2.8 * k + (j == 2 ? wave : wave * .4), top.dy + (j == 1 ? .4 * k : 0), 2.9 * k, 5.6 * k),
        Paint()..color = _dim(colors[j], sc),
      );
    }
  }

  // ───────────────────────────── partículas ─────────────────────────────

  /// Nieve: cae hasta el mismo nivel donde cae la lluvia. Parte se posa en el techo del bus (donde
  /// forma su capita de nieve), parte pasa por delante hasta la calle de abajo y el resto llega a la
  /// calle; al tocar el suelo se funde con la nieve acumulada (ver [_snowGround] y [_snowRoof]).
  ///
  /// [heavy] (0 … 1) es la lluvia que habría: en Navidad no llueve, se vuelve nevada más intensa
  /// (hasta 3 veces más copos, y más grandes).
  void _snow(Canvas canvas, Size size, double s, {double heavy = 0}) {
    const periods = [10.0, 12.0, 15.0, 20.0];
    final h = size.height;
    final k = (h / 300).clamp(.5, 1.4).toDouble();
    final roadTop = h * roadFrac;
    final bandTop = roadTop + (h - roadTop) * .16;
    final bandH = math.max(h - bandTop - 3 * k, 1.0);
    final busRect = _busRect(size);
    final roof = _busRoof(size);
    final belowBus = busRect == null ? bandTop : math.max(bandTop, busRect.bottom + 4 * k);
    const settle = .9; // parte del ciclo que cae; el resto es el copo ya posado, que se funde
    final count = (46 * (1 + 2 * heavy.clamp(0.0, 1.0))).round();
    for (var i = 0; i < count; i++) {
      final r = (1.2 + _h(i, 2) * 2.2) * (1 + .25 * heavy);
      final period = periods[r > 2.4 ? 0 : (r > 1.9 ? 1 : (r > 1.5 ? 2 : 3))];
      final q = (s / period + _h(i, 3)) % 1.0;
      final x0 = _h(i, 1) * size.width;
      final overBus = busRect != null && x0 >= busRect.left - 10 * k && x0 <= busRect.right + 10 * k;
      final onRoof = roof != null && x0 >= roof.$1 && x0 <= roof.$2 && _h(i, 14) < .55;
      final landY = onRoof ? roof!.$3 : h - 1; // techo del bus, o la línea de la carretera (donde acaba la banqueta gris)
      final fallQ = (q / settle).clamp(0.0, 1.0).toDouble();
      final x = x0 + math.sin(2 * math.pi * (fallQ * 3 + _h(i, 4))) * 8 * (1 - fallQ * .6); // el vaivén se calma al llegar
      final y = -6 + fallQ * (landY + 6);
      final fade = q < settle ? 1.0 : 1 - (q - settle) / (1 - settle);
      final base = .55 + .4 * _h(i, 5);
      canvas.drawCircle(Offset(x, y), r * (q < settle ? 1.0 : 1 + .5 * (1 - fade)), Paint()..color = Colors.white.withOpacity(base * fade));
    }
  }

  /// Nieve acumulada en el suelo: banqueta blanca, bordo en la orilla de la calle y montoncitos
  /// sobre el asfalto. Va detrás del bus (en la capa trasera).
  void _snowGround(Canvas canvas, Size size, CoverScene sc) {
    final w = size.width;
    final h = size.height;
    final k = (h / 300).clamp(.4, 1.4).toDouble();
    final roadTop = h * roadFrac;
    final surface = roadTop + (h - roadTop) * .12; // donde empieza el asfalto
    // De noche la nieve no es blanca pura: toma el color del cielo.
    final snow = Color.lerp(Colors.white, sc.skyBottom, .1 + .4 * sc.night)!;

    canvas.drawRect(Rect.fromLTRB(0, roadTop - 2 * k, w, surface + 1), Paint()..color = snow.withOpacity(.92));

    final edge = Path()..moveTo(0, surface + 3 * k);
    var i = 0;
    for (var x = 0.0; x < w; x += 9 * k, i++) {
      edge.quadraticBezierTo(x + 4.5 * k, surface - (1.0 + _h(i, 31) * 2.2) * k, x + 9 * k, surface + 1.5 * k);
    }
    edge
      ..lineTo(w, surface + 3.5 * k)
      ..close();
    canvas.drawPath(edge, Paint()..color = snow.withOpacity(.95));

    final drift = Paint()..color = snow.withOpacity(.6);
    for (var j = 0; j < 30; j++) {
      final cx = _h(j, 32) * w;
      final cy = surface + (h - surface) * (.3 + .62 * _h(j, 33));
      final rx = (5 + 9 * _h(j, 34)) * k;
      canvas.drawOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: rx * .6), drift);
    }
  }

  /// Capa de nieve sobre el techo del bus. Va delante (sobre el PNG del bus).
  void _snowRoof(Canvas canvas, Size size, CoverScene sc) {
    final roof = _busRoof(size);
    if (roof == null) return;
    final k = (size.height / 300).clamp(.5, 1.4).toDouble();
    final snow = Color.lerp(Colors.white, sc.skyBottom, .1 + .4 * sc.night)!;
    final x1 = roof.$1;
    // Se recorta un pedacito del lado derecho.
    final x2 = roof.$2 - (roof.$2 - roof.$1) * .08;
    // Más abajo que el techo calculado.
    final y = roof.$3 + 6 * k;
    // Base: franja con extremos redondeados; encima, bultitos para que no quede plana.
    final cap = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x1, y - 2.2 * k, x2, y + 1.6 * k), Radius.circular(2 * k)));
    final n = math.max(((x2 - x1) / (14 * k)).floor(), 3);
    for (var j = 0; j < n; j++) {
      final cx = x1 + (x2 - x1) * (j + .5) / n;
      final rx = (x2 - x1) / n * (.55 + .25 * _h(j, 35));
      cap.addOval(Rect.fromCenter(center: Offset(cx, y - 2.2 * k), width: rx * 2, height: (2.2 + 2.2 * _h(j, 36)) * k * 1.6));
    }
    canvas.drawPath(cap, Paint()..color = snow.withOpacity(.97));
    // Sombra azulada bajo la nieve para despegarla de la lámina.
    canvas.drawLine(Offset(x1 + 2 * k, y + 1.9 * k), Offset(x2 - 2 * k, y + 1.9 * k), Paint()
      ..color = const Color(0xFF9BB3D1).withOpacity(.45)
      ..strokeWidth = 1 * k);
  }

  /// Dónde termina de caer la partícula [i] que sale en [x0]: la misma regla que la lluvia y la nieve.
  /// En el techo del bus si cae sobre él (parte de ellas), en la calle de abajo del bus si pasa por
  /// delante, y en cualquier otro lado en la calle.
  double _landY(Size size, int i, double x0) {
    final h = size.height;
    final k = (h / 300).clamp(.5, 1.4).toDouble();
    final roadTop = h * roadFrac;
    final bandTop = roadTop + (h - roadTop) * .16;
    final bandH = math.max(h - bandTop - 3 * k, 1.0);
    final busRect = _busRect(size);
    final roof = _busRoof(size);
    final belowBus = busRect == null ? bandTop : math.max(bandTop, busRect.bottom + 4 * k);
    final overBus = busRect != null && x0 >= busRect.left - 10 * k && x0 <= busRect.right + 10 * k;
    final onRoof = roof != null && x0 >= roof.$1 && x0 <= roof.$2 && _h(i, 14) < .55;
    return onRoof ? roof!.$3 : h - 1; // techo del bus, o la línea de la carretera
  }

  /// Ciclo de una partícula que cae y se posa: [fall] 0 … 1 mientras baja, [lie] 0 … 1 al irse
  /// acostando sobre el suelo y [fade] 1 … 0 al apagarse suavemente ya en la calle (como los copos).
  (double fall, double lie, double fade) _settleCycle(double q) {
    const settle = .88; // parte del ciclo que cae; el resto está posada y se desvanece
    final fall = (q / settle).clamp(0.0, 1.0).toDouble();
    final lie = ((q - settle * .9) / (settle * .1)).clamp(0.0, 1.0).toDouble();
    final f = q < settle ? 1.0 : 1 - (q - settle) / (1 - settle);
    return (fall, lie, f * f * (3 - 2 * f)); // desvanecido suave
  }

  void _confetti(Canvas canvas, Size size, double s, List<Color> colors) {
    const periods = [12.0, 15.0, 20.0, 24.0];
    for (var i = 0; i < 40; i++) {
      final q = (s / periods[i % 4] + _h(i, 3)) % 1.0;
      final (fall, lie, fade) = _settleCycle(q);
      final x0 = _h(i, 1) * size.width;
      final landY = _landY(size, i, x0);
      final x = x0 + math.sin(2 * math.pi * (fall * 2 + _h(i, 4))) * 12 * (1 - fall * .6);
      final y = -8 + fall * (landY + 8);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(2 * math.pi * (fall * 2 + _h(i, 5)));
      canvas.scale(1, 1 - .65 * lie); // al tocar el suelo se acuesta
      canvas.drawRect(const Rect.fromLTWH(-2.2, -4, 4.4, 8), Paint()..color = colors[i % colors.length].withOpacity(.9 * fade));
      canvas.restore();
    }
  }

  void _petals(Canvas canvas, Size size, double s, List<Color> colors) {
    const periods = [15.0, 20.0, 24.0, 30.0];
    for (var i = 0; i < 30; i++) {
      final q = (s / periods[i % 4] + _h(i, 3)) % 1.0;
      final (fall, lie, fade) = _settleCycle(q);
      final r = 3 + _h(i, 2) * 3;
      final x0 = _h(i, 1) * size.width;
      final landY = _landY(size, i, x0);
      final x = x0 + math.sin(2 * math.pi * (fall * 2 + _h(i, 4))) * 14 * (1 - fall * .6);
      final y = -8 + fall * (landY + 8);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(2 * math.pi * (fall + _h(i, 5)));
      canvas.scale(1, 1 - .6 * lie); // el pétalo se acuesta sobre la calle
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: r * 1.1, height: r * 1.8), Paint()..color = colors[i % colors.length].withOpacity(.9 * fade));
      canvas.restore();
    }
  }

  void _hearts(Canvas canvas, Size size, double s) {
    const periods = [12.0, 15.0, 20.0, 24.0];
    const colors = [Colors.white, Color(0xFFF7B5CD), Color(0xFFFFE3EE)];
    for (var i = 0; i < 16; i++) {
      final period = periods[i % 4];
      final q = (s / period + _h(i, 3)) % 1.0;
      final x = _h(i, 1) * size.width + math.sin(2 * math.pi * (q * 2 + _h(i, 4))) * 10;
      final y = size.height + 10 - q * (size.height + 20);
      final fade = math.sin(math.pi * q);
      _heart(canvas, Offset(x, y), 4 + _h(i, 2) * 6, colors[i % 3].withOpacity((.35 + .5 * _h(i, 5)) * fade));
    }
  }

  void _balloons(Canvas canvas, Size size, double s) {
    const periods = [20.0, 24.0, 30.0, 40.0];
    const colors = [Color(0xFFFFD166), Color(0xFF4CC9F0), Color(0xFFB5E48C), Colors.white, Color(0xFFF7B5CD), Color(0xFFB388EB)];
    for (var i = 0; i < 9; i++) {
      final period = periods[i % 4];
      final q = (s / period + _h(i, 3)) % 1.0;
      final r = 9 + _h(i, 2) * 6;
      final x = _h(i, 1) * size.width + math.sin(2 * math.pi * (q * 1.5 + _h(i, 4))) * 8;
      final y = size.height + r * 3 - q * (size.height + r * 6);
      final c = colors[i % colors.length];
      final string = Path()
        ..moveTo(x, y + r * 1.3)
        ..quadraticBezierTo(x + 5, y + r * 1.3 + 12, x - 2, y + r * 1.3 + 26);
      canvas.drawPath(
        string,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white.withOpacity(.7),
      );
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: r * 2, height: r * 2.4), Paint()..color = c);
      final knot = Path()
        ..moveTo(x, y + r * 1.15)
        ..lineTo(x - 2.4, y + r * 1.5)
        ..lineTo(x + 2.4, y + r * 1.5)
        ..close();
      canvas.drawPath(knot, Paint()..color = c);
      canvas.drawOval(Rect.fromCenter(center: Offset(x - r * .4, y - r * .5), width: r * .35, height: r * .6), Paint()..color = Colors.white.withOpacity(.4));
    }
  }

  void _bats(Canvas canvas, Size size, double s) {
    const periods = [20.0, 24.0, 30.0, 40.0, 50.0];
    for (var i = 0; i < 5; i++) {
      final q = (s / periods[i] + _h(i, 3)) % 1.0;
      final dir = i.isEven ? 1.0 : -1.0;
      final x = dir > 0 ? -40 + q * (size.width + 80) : size.width + 40 - q * (size.width + 80);
      final y = size.height * (.12 + .22 * _h(i, 2)) + math.sin(2 * math.pi * (q * 4 + _h(i, 4))) * 10;
      final b = 8 + _h(i, 5) * 5;
      final flap = .35 + .65 * math.sin(2 * math.pi * (s / .8 + _h(i, 6))).abs();
      final p = Path()
        ..moveTo(0, -b * .25)
        ..quadraticBezierTo(-b * .5, -b * .9 * flap, -b * 1.4, -b * .3 * flap)
        ..quadraticBezierTo(-b, 0, -b * .8, b * .35)
        ..quadraticBezierTo(-b * .5, b * .1, -b * .3, b * .45)
        ..quadraticBezierTo(-b * .1, b * .2, 0, b * .5)
        ..quadraticBezierTo(b * .1, b * .2, b * .3, b * .45)
        ..quadraticBezierTo(b * .5, b * .1, b * .8, b * .35)
        ..quadraticBezierTo(b, 0, b * 1.4, -b * .3 * flap)
        ..quadraticBezierTo(b * .5, -b * .9 * flap, 0, -b * .25)
        ..close();
      canvas.save();
      canvas.translate(x, y);
      canvas.drawPath(p, Paint()..color = const Color(0xFF1B1018).withOpacity(.92));
      canvas.restore();
    }
  }

  void _sparkles(Canvas canvas, Size size, double s) {
    const periods = [3.0, 4.0, 5.0, 6.0];
    for (var i = 0; i < 16; i++) {
      final t = math.sin(2 * math.pi * (s / periods[i % 4] + _h(i, 3)));
      if (t <= 0) continue;
      final p = Offset(_h(i, 1) * size.width, _h(i, 2) * size.height * .45);
      _star4(canvas, p, (3 + _h(i, 4) * 4) * t, (i.isEven ? const Color(0xFFFFD166) : Colors.white).withOpacity(t));
    }
  }

  // ───────────────────────────── formas ─────────────────────────────

  void _star4(Canvas canvas, Offset c, double r, Color color) {
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final ang = i * math.pi / 4 - math.pi / 2;
      final rad = i.isEven ? r : r * .22;
      final pt = Offset(c.dx + math.cos(ang) * rad, c.dy + math.sin(ang) * rad);
      if (i == 0) {
        p.moveTo(pt.dx, pt.dy);
      } else {
        p.lineTo(pt.dx, pt.dy);
      }
    }
    p.close();
    canvas.drawPath(p, Paint()..color = color);
  }

  void _heart(Canvas canvas, Offset c, double r, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy + r * .9)
      ..cubicTo(c.dx - r * 1.2, c.dy + r * .1, c.dx - r, c.dy - r * .9, c.dx, c.dy - r * .35)
      ..cubicTo(c.dx + r, c.dy - r * .9, c.dx + r * 1.2, c.dy + r * .1, c.dx, c.dy + r * .9)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }
}

/// Número pseudoaleatorio estable (0 … 1) para la posición `i` y el "canal" `k`: la misma
/// partícula cae siempre en el mismo sitio, sin guardar nada.
double _h(int i, int k) {
  final v = math.sin(i * 12.9898 + k * 78.233 + 4.1414) * 43758.5453;
  return v - v.floorToDouble();
}

/// Generador pseudoaleatorio simple y determinista (la ciudad no cambia entre pintados).
class _Rng {
  _Rng(this._s);
  int _s;
  double next() {
    _s = (_s * 1103515245 + 12345) & 0x7fffffff;
    return (_s % 10000) / 10000;
  }
}

/// Trazos de la lluvia por tipo, para dibujarlos de una sola vez cada uno.
class _RainPaths {
  final drops = Path();
  final rings = Path(); // anillos recién formados
  final ringsFading = Path(); // anillos ya abiertos, más tenues
  final bits = Path();
}
