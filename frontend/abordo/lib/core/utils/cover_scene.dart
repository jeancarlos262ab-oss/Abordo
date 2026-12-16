import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable;

import '../services/weather_service.dart';
import '../state/dark_background.dart';

/// Fiestas que la portada celebra sola. Solo hay una activa a la vez (la primera que coincida).
enum Festival {
  navidad('Navidad'),
  anioNuevo('Año Nuevo'),
  reyes('Día de Reyes'),
  amor('San Valentín'),
  ninos('Día del Niño'),
  cincoMayo('5 de Mayo'),
  madres('Día de las Madres'),
  independencia('Independencia'),
  halloween('Halloween'),
  muertos('Día de Muertos'),
  guadalupe('Virgen de Guadalupe');

  const Festival(this.label);
  final String label;

  /// Fiesta que corresponde a [d], o null si es un día normal.
  /// Las fechas son fijas (calendario de México); para cambiarlas basta editar esta lista.
  static Festival? on(DateTime d) {
    final x = d.month * 100 + d.day;
    bool within(int m1, int d1, int m2, int d2) {
      final a = m1 * 100 + d1;
      final b = m2 * 100 + d2;
      return a <= b ? (x >= a && x <= b) : (x >= a || x <= b); // el rango puede cruzar el año
    }

    if (within(12, 31, 1, 1)) return Festival.anioNuevo;
    if (within(1, 2, 1, 6)) return Festival.reyes;
    if (within(2, 12, 2, 14)) return Festival.amor;
    if (within(4, 30, 4, 30)) return Festival.ninos;
    if (within(5, 3, 5, 5)) return Festival.cincoMayo;
    if (within(5, 8, 5, 10)) return Festival.madres;
    if (within(9, 10, 9, 16)) return Festival.independencia;
    if (within(10, 24, 10, 30)) return Festival.halloween;
    if (within(10, 31, 11, 2)) return Festival.muertos;
    if (within(12, 10, 12, 12)) return Festival.guadalupe; // antes que Navidad: tiene prioridad
    if (within(12, 1, 12, 30)) return Festival.navidad;
    return null;
  }
}

/// Colores y luz de un momento del día (un fotograma clave).
@immutable
class _Look {
  const _Look({
    required this.skyTop,
    required this.skyMid,
    required this.skyBottom,
    required this.sun,
    required this.far,
    required this.near,
    required this.ground,
    required this.road,
    required this.cloud,
    required this.night,
    required this.lit,
  });

  final Color skyTop;

  /// Color intermedio del degradé (al 55 % de la altura del cielo): evita el gris apagado que sale
  /// de mezclar directo el azul de arriba con el naranja del horizonte al amanecer y al atardecer.
  final Color skyMid;
  final Color skyBottom;
  final Color sun;
  final Color far;
  final Color near;
  final Color ground;
  final Color road;
  final Color cloud;

  /// 0 = pleno día … 1 = noche cerrada (estrellas, luna, faros).
  final double night;

  /// 0 … 1: cuántas ventanas y farolas están encendidas.
  final double lit;

  static _Look lerp(_Look a, _Look b, double t) => _Look(
        skyTop: Color.lerp(a.skyTop, b.skyTop, t)!,
        skyMid: Color.lerp(a.skyMid, b.skyMid, t)!,
        skyBottom: Color.lerp(a.skyBottom, b.skyBottom, t)!,
        sun: Color.lerp(a.sun, b.sun, t)!,
        far: Color.lerp(a.far, b.far, t)!,
        near: Color.lerp(a.near, b.near, t)!,
        ground: Color.lerp(a.ground, b.ground, t)!,
        road: Color.lerp(a.road, b.road, t)!,
        cloud: Color.lerp(a.cloud, b.cloud, t)!,
        night: _mix(a.night, b.night, t),
        lit: _mix(a.lit, b.lit, t),
      );
}

double _mix(double a, double b, double t) => a + (b - a) * t;

/// Pasa un color a gris azulado (modo oscuro): conserva su luz pero casi nada de su tono,
/// así el cielo queda gris-azul claro, sin verse nublado.
/// Modo oscuro: el color original de cada hora (amanecer, atardecer, noche…) con un tono blanquecino encima.
/// De noche (night = 1) no se aplica el velo y el cielo se lleva a negro.
Color whitish(Color c, [double amount = .38, double night = 0]) {
  final veiled = Color.lerp(c, const Color(0xFFEDEBEC), amount * (1 - night))!;
  return Color.lerp(veiled, const Color(0xFF000000), (.9 * night).clamp(0.0, 1.0).toDouble())!;
}

Color grayCool(Color c, [double amount = .96]) {
  final l = c.red * .2126 + c.green * .7152 + c.blue * .0722;
  final g = Color.fromARGB(c.alpha, (l - 2).clamp(0, 255).round(), l.round(), (l + 12).clamp(0, 255).round());
  return Color.lerp(c, g, amount)!;
}

extension on _Look {
  /// Modo oscuro: de noche el cielo es negro grisáceo, también con nubes o lluvia.
  _Look _nightBlack() {
    // Negro con un dejo de gris (no negro puro): más claro hacia el horizonte.
    Color k(Color c, Color target) => Color.lerp(c, target, (.95 * night).clamp(0.0, 1.0).toDouble())!;
    return _Look(
      skyTop: k(skyTop, const Color(0xFF09090B)),
      skyMid: k(skyMid, const Color(0xFF101013)),
      skyBottom: k(skyBottom, const Color(0xFF18181C)),
      sun: sun,
      far: k(far, const Color(0xFF101013)),
      near: near,
      ground: ground,
      road: road,
      cloud: cloud,
      night: night,
      lit: lit,
    );
  }

  /// El mismo momento del día para el modo oscuro: calle de asfalto gris neutro y cielo, sol de
  /// la ciudad y banqueta en grises azulados (la ciudad se calcula a partir del cielo).
  _Look grayed({required Color road}) => _Look(
        skyTop: whitish(skyTop, .38, night),
        skyMid: whitish(skyMid, .38, night),
        skyBottom: whitish(skyBottom, .38, night),
        sun: sun,
        far: whitish(far, .38, night),
        near: near,
        ground: grayCool(ground, .95),
        road: road,
        cloud: grayCool(cloud, 1),
        night: night,
        lit: lit,
      );
}

// Cielo de cada momento del día (igual en modo claro y oscuro): como siempre, oscuro arriba (el texto blanco de las
// cabeceras se lee siempre) y con el color vivo en el horizonte, pero azul en lugar de rosa. De día el horizonte es
// azul cielo; al amanecer y en la hora dorada se vuelve ámbar; al atardecer, naranja; al anochecer, un resto de
// brasa; y de noche, azul marino. La ciudad cercana va en negro. (El campo `far` de cada paleta ya no se usa:
// los edificios del fondo se calculan a partir del horizonte en `CoverScene.at`.)
const _night = _Look(
  skyTop: Color(0xFF0A0D18), skyMid: Color(0xFF111A30), skyBottom: Color(0xFF1B2A4A), sun: Color(0xFFF3F6FF),
  far: Color(0xFF2A2326), near: Color(0xFF141112), ground: Color(0xFF2A2A2C),
  road: Color(0xFF110F10), cloud: Color(0x14B8C8F0), night: 1, lit: 1,
);
const _dawn = _Look(
  skyTop: Color(0xFF232B4D), skyMid: Color(0xFF5A6C9E), skyBottom: Color(0xFFF4B574), sun: Color(0xFFFFD6B0),
  far: Color(0xFF6B4A5E), near: Color(0xFF2A2126), ground: Color(0xFF9A9A9F),
  road: Color(0xFF231A20), cloud: Color(0x66FFE0B8), night: .55, lit: .55,
);
const _morning = _Look(
  skyTop: Color(0xFF2C3C5E), skyMid: Color(0xFF5C84B8), skyBottom: Color(0xFFA8D4F2), sun: Color(0xFFFFEBC4),
  far: Color(0xFF7A5568), near: Color(0xFF2B2327), ground: Color(0xFFBDBDC2),
  road: Color(0xFF231F20), cloud: Color(0x66FFFFFF), night: .05, lit: .08,
);
const _day = _Look(
  skyTop: Color(0xFF4A8FE6), skyMid: Color(0xFF7EB9F8), skyBottom: Color(0xFFB3D7FF), sun: Color(0xFFFFF1D6),
  far: Color(0xFF8A5F73), near: Color(0xFF231F20), ground: Color(0xFF9796BE),
  road: Color(0xFF231F20), cloud: Color(0x52FFFFFF), night: 0, lit: 0,
);
const _golden = _Look(
  skyTop: Color(0xFF2D3B5E), skyMid: Color(0xFF6A86B0), skyBottom: Color(0xFFF1C583), sun: Color(0xFFFFE2A8),
  far: Color(0xFF7E5266), near: Color(0xFF231A1E), ground: Color(0xFFB0B0B5),
  road: Color(0xFF231A1E), cloud: Color(0x66FFE2B0), night: .1, lit: .12,
);
const _sunset = _Look(
  skyTop: Color(0xFF252A52), skyMid: Color(0xFF6A5486), skyBottom: Color(0xFFEE8A44), sun: Color(0xFFFFC98A),
  far: Color(0xFF5E3F52), near: Color(0xFF1E171B), ground: Color(0xFF8F8F94),
  road: Color(0xFF1E161A), cloud: Color(0x70FFB67A), night: .3, lit: .4,
);
const _dusk = _Look(
  skyTop: Color(0xFF161B3A), skyMid: Color(0xFF363F73), skyBottom: Color(0xFF8A5240), sun: Color(0xFFFFD0B0),
  far: Color(0xFF3E2C3A), near: Color(0xFF1A1418), ground: Color(0xFF55555A),
  road: Color(0xFF181216), cloud: Color(0x40B5A8D8), night: .78, lit: .9,
);

// Modo oscuro: el cielo, las nubes y los edificios del fondo son los mismos (siguen la hora del día); solo la calle
// pasa a un asfalto gris neutro.
final _nightG = _night.grayed(road: const Color(0xFF0F0F0F));
final _dawnG = _dawn.grayed(road: const Color(0xFF1F1F1F));
final _morningG = _morning.grayed(road: const Color(0xFF212121));
final _dayG = _day.grayed(road: const Color(0xFF212121));
final _goldenG = _golden.grayed(road: const Color(0xFF1F1F1F));
final _sunsetG = _sunset.grayed(road: const Color(0xFF1B1B1B));
final _duskG = _dusk.grayed(road: const Color(0xFF161616));

/// Todo lo que la portada necesita para dibujarse en un instante: colores, luz, posición del
/// sol y de la luna y fiestas activas. Es una función continua del reloj, así que se puede
/// interpolar con [lerp] para que los cambios (amanecer, atardecer, una fiesta que empieza a
/// medianoche) ocurran de forma suave mientras la persona sigue en la pantalla.
@immutable
class CoverScene {
  const CoverScene({
    required this.skyTop,
    required this.skyMid,
    required this.skyBottom,
    required this.sun,
    required this.far,
    required this.near,
    required this.ground,
    required this.road,
    required this.cloud,
    required this.night,
    required this.lit,
    required this.sunX,
    required this.sunY,
    required this.sunAlpha,
    required this.moonX,
    required this.moonY,
    required this.moonAlpha,
    required this.moonPhase,
    required this.festivals,
    this.cloudiness = 0,
    this.rain = 0,
    this.storm = false,
  });

  final Color skyTop;

  /// Color intermedio del degradé (al 55 % de la altura del cielo): evita el gris apagado que sale
  /// de mezclar directo el azul de arriba con el naranja del horizonte al amanecer y al atardecer.
  final Color skyMid;
  final Color skyBottom;
  final Color sun;
  final Color far;
  final Color near;
  final Color ground;
  final Color road;
  final Color cloud;

  final double night;
  final double lit;

  /// Posiciones normalizadas (0 … 1 del ancho y del alto de la portada).
  final double sunX;
  final double sunY;
  final double sunAlpha;
  final double moonX;
  final double moonY;
  final double moonAlpha;

  /// 0 = luna nueva, .25 = cuarto creciente, .5 = llena, .75 = cuarto menguante.
  final double moonPhase;

  /// Peso (0 … 1) de cada fiesta activa; al cambiar de fiesta una sube y la otra baja.
  final Map<Festival, double> festivals;

  /// Clima: 0 … 1 de nubosidad y de lluvia (ver `Weather`); `storm` agrega relámpagos.
  final double cloudiness;
  final double rain;
  final bool storm;

  /// Velo azul-grisáceo que la lluvia pone sobre toda la ilustración (lo dibuja `CoverPainter`).
  static const rainVeil = Color(0xFF20252E);

  /// Opacidad del velo para una intensidad de lluvia [rain] (0 … 1).
  static double rainVeilOpacity(double rain) => rain <= .02 ? 0.0 : .10 + .12 * rain;

  /// Color de la calle tal como se ve en la portada, ya con el filtro azul de la lluvia encima.
  /// Úsalo de fondo del contenedor general para que se una con la calle también cuando llueve.
  Color get roadSeen {
    final a = rainVeilOpacity(rain);
    return a <= 0 ? road : Color.alphaBlend(rainVeil.withOpacity(a), road);
  }

  /// Línea del horizonte (fracción del alto): el sol y la luna se ocultan detrás de ella.
  static const horizon = .68;

  /// Punto más alto del arco del sol y la luna.
  static const _peak = .24;

  /// Aproximación del orto y el ocaso para el centro de México (Puebla), según el día del año.
  static (double, double) sunTimes(DateTime d) {
    final doy = d.difference(DateTime(d.year)).inDays;
    final s = math.cos(2 * math.pi * (doy - 172) / 365.25); // 1 en junio, -1 en diciembre
    final half = 6.08 + .52 * s; // medio día solar en horas
    const noon = 12.55;
    return (noon - half, noon + half);
  }

  /// Apaga el cielo según la nubosidad y la lluvia: grises, menos sol, nubes densas y luces encendidas.
  static _Look _applyWeather(_Look l, Weather? w) {
    if (w == null || (w.cloudiness <= .01 && w.rain <= .01)) return l;
    final o = w.cloudiness.clamp(0.0, 1.0).toDouble();
    final r = w.rain.clamp(0.0, 1.0).toDouble();
    final g = (o * .85 + r * .1).clamp(0.0, 1.0).toDouble(); // cuánto gris se le pone a la ciudad
    Color gray(Color day, Color night) => Color.lerp(day, night, l.night)!;
    Color dim(Color c) => Color.lerp(c, const Color(0xFF1C1A1D), .12 * o + .12 * r)!;
    return _Look(
      // Nublado o lluvia: el cielo se cubre y se apaga hacia el gris (de noche, casi negro).
      skyTop: Color.lerp(l.skyTop, gray(const Color(0xFF4A4650), const Color(0xFF1A1719)), o * .85)!,
      skyMid: Color.lerp(l.skyMid, gray(const Color(0xFF7D7881), const Color(0xFF2A2525)), o * .85)!,
      skyBottom: Color.lerp(l.skyBottom, gray(const Color(0xFFA7A1A9), const Color(0xFF38312F)), o * .85)!,
      sun: l.sun,
      // La ciudad se apaga hacia el gris cuanto más tapado está el sol; con sol y lluvia (o poca nube)
      // conserva su tono rosado.
      far: Color.lerp(dim(l.far), gray(const Color(0xFF6F6B73), const Color(0xFF2B282B)), g)!,
      near: Color.lerp(dim(l.near), gray(const Color(0xFF2A272A), const Color(0xFF141213)), g * .6)!,
      ground: dim(l.ground),
      road: dim(l.road),
      cloud: Color.lerp(l.cloud, gray(const Color(0xCC8E8A93), const Color(0x66555058)), o)!,
      night: l.night,
      lit: _mix(l.lit, 1, r * .55 + o * .1).clamp(0.0, 1.0).toDouble(),
    );
  }

  /// Fase de la luna (0 … 1) para la fecha [d].
  static double moonPhaseOf(DateTime d) {
    final days = d.toUtc().difference(DateTime.utc(2000, 1, 6, 18, 14)).inMinutes / 1440.0;
    return (days / 29.530588853) % 1.0;
  }

  static double _smooth(double t) => t * t * (3 - 2 * t);

  static _Look _lookAt(double h, double sr, double ss, {bool gray = false}) {
    _Look k(_Look pink, _Look grey) => gray ? grey : pink;
    final keys = <(double, _Look)>[
      (sr - 1.2, k(_night, _nightG)),
      (sr - .15, k(_dawn, _dawnG)),
      (sr + 1.2, k(_morning, _morningG)),
      (sr + 3.0, k(_day, _dayG)),
      (ss - 3.0, k(_day, _dayG)),
      (ss - 1.0, k(_golden, _goldenG)),
      (ss + .1, k(_sunset, _sunsetG)),
      (ss + .9, k(_dusk, _duskG)),
      (ss + 1.8, k(_night, _nightG)),
    ];
    if (h <= keys.first.$1 || h >= keys.last.$1) return k(_night, _nightG);
    for (var i = 0; i < keys.length - 1; i++) {
      final (ta, la) = keys[i];
      final (tb, lb) = keys[i + 1];
      if (h <= tb) {
        final t = ((h - ta) / (tb - ta)).clamp(0.0, 1.0).toDouble();
        return _Look.lerp(la, lb, _smooth(t));
      }
    }
    return k(_night, _nightG);
  }

  /// La escena que corresponde al momento [now] (hora local del teléfono).
  factory CoverScene.at(DateTime now, {Weather? weather}) {
    final h = now.hour + now.minute / 60 + now.second / 3600;
    final (sr, ss) = sunTimes(now);
    var look = _applyWeather(_lookAt(h, sr, ss, gray: darkBackground.value), weather);
    if (darkBackground.value) look = look._nightBlack();
    final o = weather?.cloudiness ?? 0;

    // Sol: sale por la izquierda, sube y se pone por la derecha detrás de los edificios.
    final u = (h - sr) / (ss - sr);
    final uc = u.clamp(-.15, 1.15).toDouble();
    final sunX = .28 + .64 * uc;
    final sunY = horizon - math.sin(math.pi * uc) * (horizon - _peak);
    final sunAlpha = (u > -.12 && u < 1.12) ? 1.0 - o * .95 : 0.0;

    // Luna: hace el mismo recorrido durante la noche.
    final len = 24 - (ss - sr);
    final v = h >= ss ? (h - ss) / len : (h + 24 - ss) / len;
    final vc = v.clamp(-.15, 1.15).toDouble();
    final moonX = .28 + .64 * vc;
    final moonY = horizon - math.sin(math.pi * vc) * (horizon - _peak);
    final moonAlpha = ((look.night - .25) / .5).clamp(0.0, 1.0).toDouble() * (1 - o * .85);

    final fest = Festival.on(now);
    return CoverScene(
      skyTop: look.skyTop,
      skyMid: look.skyMid,
      skyBottom: look.skyBottom,
      sun: look.sun,
      // Edificios del fondo: la mezcla a partes iguales de los dos colores del degradé del cielo (el de arriba y el
      // del horizonte). Así toman el tono del cielo a cualquier hora (azul de día, ámbar al amanecer, naranja al
      // atardecer…), igual en modo claro y oscuro, y con el clima (nublado = grisáceos).
      far: Color.lerp(look.skyTop, look.skyBottom, .5)!,
      near: look.near,
      ground: look.ground,
      road: look.road,
      cloud: look.cloud,
      night: look.night,
      lit: look.lit,
      sunX: sunX,
      sunY: sunY,
      sunAlpha: sunAlpha,
      moonX: moonX,
      moonY: moonY,
      moonAlpha: moonAlpha,
      moonPhase: moonPhaseOf(now),
      festivals: fest == null ? const {} : {fest: 1.0},
      cloudiness: o,
      rain: weather?.rain ?? 0,
      storm: weather?.storm ?? false,
    );
  }

  /// Interpola la fase por el camino corto (de .99 a .01 pasa por luna nueva, no por todas).
  static double _lerpPhase(double a, double b, double t) {
    var d = b - a;
    if (d > .5) d -= 1;
    if (d < -.5) d += 1;
    return (a + d * t) % 1.0;
  }

  static CoverScene lerp(CoverScene a, CoverScene b, double t) {
    final fest = <Festival, double>{};
    for (final k in {...a.festivals.keys, ...b.festivals.keys}) {
      final v = _mix(a.festivals[k] ?? 0, b.festivals[k] ?? 0, t);
      if (v > .001) fest[k] = v;
    }
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    double d(double x, double y) => _mix(x, y, t);
    return CoverScene(
      skyTop: c(a.skyTop, b.skyTop),
      skyMid: c(a.skyMid, b.skyMid),
      skyBottom: c(a.skyBottom, b.skyBottom),
      sun: c(a.sun, b.sun),
      far: c(a.far, b.far),
      near: c(a.near, b.near),
      ground: c(a.ground, b.ground),
      road: c(a.road, b.road),
      cloud: c(a.cloud, b.cloud),
      night: d(a.night, b.night),
      lit: d(a.lit, b.lit),
      sunX: d(a.sunX, b.sunX),
      sunY: d(a.sunY, b.sunY),
      sunAlpha: d(a.sunAlpha, b.sunAlpha),
      moonX: d(a.moonX, b.moonX),
      moonY: d(a.moonY, b.moonY),
      moonAlpha: d(a.moonAlpha, b.moonAlpha),
      moonPhase: _lerpPhase(a.moonPhase, b.moonPhase, t),
      festivals: fest,
      cloudiness: d(a.cloudiness, b.cloudiness),
      rain: d(a.rain, b.rain),
      storm: t < .5 ? a.storm : b.storm,
    );
  }
}
