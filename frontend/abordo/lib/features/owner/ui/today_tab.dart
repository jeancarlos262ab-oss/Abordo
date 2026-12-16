import 'package:flutter/material.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/config/app_config.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/motion.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/fade_slide_in.dart';
import '../../../core/widgets/sparkline.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'history_page.dart';
import 'owner_widgets.dart';
import '../../../core/theme/app_tones.dart';

String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Cuadre del día. De arriba abajo: el mes y la semana para cambiar de día, la cifra del día
/// (con su comparación contra ayer y la curva del día), y luego quién y qué unidad cobró cuánto.
class TodayTab extends ConsumerWidget {
  const TodayTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(selectedDayProvider);
    final summary = ref.watch(summaryProvider);
    final isToday = day == AppDates.todayKey();

    // Entra un cobro nuevo: se actualiza la cifra del día al instante, sin esperar al siguiente ciclo.
    ref.listen<AsyncValue<LiveBoard>>(liveProvider, (prev, next) {
      final before = prev?.valueOrNull?.count;
      final after = next.valueOrNull?.count;
      if (isToday && before != null && after != null && before != after) ref.invalidate(summaryProvider);
    });

    return RefreshIndicator(
      color: AppColors.rose,
      backgroundColor: context.panelColor,
      onRefresh: () async {
        ref.invalidate(summaryProvider);
        ref.invalidate(previousSummaryProvider);
        ref.invalidate(liveProvider);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(Dimens.pagePadding, 2, Dimens.pagePadding, 28),
        children: [
          _DayHeader(day: day),
          const SizedBox(height: 2),
          _WeekStrip(day: day),
          const SizedBox(height: 16),
          OwnerAsync<DaySummary>(
            value: summary,
            onRetry: () => ref.invalidate(summaryProvider),
            data: (s) => _Content(summary: s, isToday: isToday),
          ),
        ],
      ),
    );
  }
}

Future<void> _openCalendar(BuildContext context, WidgetRef ref, String day) async {
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.palette.background,
    constraints: const BoxConstraints(maxWidth: Dimens.maxContentWidth),
    builder: (_) => _CalendarSheet(selected: day),
  );
  if (picked != null) ref.read(selectedDayProvider.notifier).state = picked;
}

/// Mes y año del día que se ve, con flechas para saltar de semana y el botón del calendario completo.
class _DayHeader extends ConsumerWidget {
  const _DayHeader({required this.day});
  final String day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final today = AppDates.todayKey();
    final selected = AppDates.fromKey(day);
    final monday = DateTime(selected.year, selected.month, selected.day - (selected.weekday - 1));
    final canNext = !DateTime(monday.year, monday.month, monday.day + 7).isAfter(AppDates.fromKey(today));

    // Una semana atrás o adelante, el mismo día de la semana; nunca más allá de hoy.
    void jump(int weeks) {
      final target = AppDates.shiftKey(day, weeks * 7);
      ref.read(selectedDayProvider.notifier).state = target.compareTo(today) > 0 ? today : target;
    }

    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            liveRegion: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(_cap(DateFormat('MMMM yyyy', 'es_MX').format(selected)), style: text.headlineSmall, maxLines: 1),
            ),
          ),
        ),
        _RoundIcon(icon: AppIcons.caretLeft, tooltip: 'Semana anterior', onTap: () => jump(-1)),
        _RoundIcon(icon: AppIcons.caretRight, tooltip: 'Semana siguiente', onTap: canNext ? () => jump(1) : null),
        const SizedBox(width: 6),
        _RoundIcon(icon: AppIcons.calendar, tooltip: 'Abrir el calendario', filled: true, onTap: () => _openCalendar(context, ref, day)),
      ],
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.tooltip, required this.onTap, this.filled = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: filled ? context.buttonBg : Colors.transparent,
        foregroundColor: filled ? context.buttonFg : context.inkColor,
        disabledBackgroundColor: Colors.transparent,
        disabledForegroundColor: context.inkAt(.3),
        fixedSize: const Size.square(44),
        shape: const CircleBorder(),
      ),
      icon: Icon(icon, size: filled ? 20 : 22),
    );
  }
}

/// La semana (lunes a domingo) del día que se ve: un toque cambia de día. El elegido va relleno de tinta,
/// hoy lleva un aro y los días que todavía no llegan quedan apagados.
class _WeekStrip extends ConsumerWidget {
  const _WeekStrip({required this.day});
  final String day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final selected = AppDates.fromKey(day);
    final today = AppDates.fromKey(AppDates.todayKey());
    final monday = DateTime(selected.year, selected.month, selected.day - (selected.weekday - 1));

    Widget cell(DateTime d) {
      final future = d.isAfter(today);
      final sel = isSameDay(d, selected);
      final isNow = isSameDay(d, today);
      final label = _cap(DateFormat.E('es_MX').format(d).substring(0, 3));
      final fg = sel ? context.buttonFg : (future ? context.inkAt(.3) : context.inkColor);
      return Expanded(
        child: Semantics(
          button: true,
          selected: sel,
          enabled: !future,
          label: '${AppDates.longDay(AppDates.key(d))}${isNow ? ', hoy' : ''}',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(Dimens.rMd),
            onTap: future || sel ? null : () => ref.read(selectedDayProvider.notifier).state = AppDates.key(d),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: text.labelSmall?.copyWith(color: future ? context.inkAt(.3) : context.palette.muted)),
                  const SizedBox(height: 6),
                  AnimatedContainer(
                    duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 180),
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: sel ? context.buttonBg : Colors.transparent,
                      border: !sel && isNow ? Border.all(color: context.inkColor, width: 1.6) : null,
                    ),
                    child: Text('${d.day}', style: tabular(text.titleMedium).copyWith(color: fg, fontWeight: sel || isNow ? FontWeight.w800 : FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(children: [for (var i = 0; i < 7; i++) cell(DateTime(monday.year, monday.month, monday.day + i))]);
  }
}

/// Calendario de la app: mes con flechas y los días del mes en una lista horizontal de círculos
/// (hoy con borde grueso y el día elegido relleno). No deja elegir el futuro.
class _CalendarSheet extends StatefulWidget {
  const _CalendarSheet({required this.selected});
  final String selected;

  @override
  State<_CalendarSheet> createState() => _CalendarSheetState();
}

class _CalendarSheetState extends State<_CalendarSheet> {
  late final DateTime _today = AppDates.fromKey(AppDates.todayKey());
  late DateTime _selected = AppDates.fromKey(widget.selected);
  late DateTime _focused = _selected;

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static const _itemW = 58.0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerSelected());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Lleva el día elegido al centro de la lista horizontal.
  void _centerSelected() {
    if (!_scroll.hasClients) return;
    final inMonth = _selected.year == _focused.year && _selected.month == _focused.month;
    final idx = (inMonth ? _selected.day : 1) - 1;
    final target = idx * _itemW - (_scroll.position.viewportDimension - _itemW) / 2;
    _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
  }

  void _page(int delta) {
    final next = DateTime(_focused.year, _focused.month + delta, 1);
    if (next.isAfter(DateTime(_today.year, _today.month, 1))) return;
    setState(() => _focused = next);
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerSelected());
  }

  /// Lista horizontal con un círculo por día del mes (el futuro aparece apagado y no se puede elegir).
  Widget _daysStrip(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final count = DateUtils.getDaysInMonth(_focused.year, _focused.month);
    return SizedBox(
      height: 84,
      child: ListView.builder(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        itemExtent: _itemW,
        itemCount: count,
        itemBuilder: (ctx, i) {
          final d = DateTime(_focused.year, _focused.month, i + 1);
          final future = d.isAfter(_today);
          final sel = isSameDay(d, _selected);
          final isNow = isSameDay(d, _today);
          final label = DateFormat.E('es_MX').format(d).substring(0, 3);
          return Semantics(
            button: true,
            selected: sel,
            enabled: !future,
            label: AppDates.longDay(AppDates.key(d)),
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: future ? null : () => setState(() => _selected = d),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(_cap(label), style: text.labelSmall?.copyWith(color: future ? p.borderStrong : p.muted)),
                  const SizedBox(height: 8),
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: sel ? context.buttonBg : Colors.transparent,
                      border: sel ? null : Border.all(color: isNow ? context.inkColor : context.inkAt(future ? .12 : .32), width: isNow ? 1.5 : 1),
                    ),
                    child: Text(
                      '${d.day}',
                      style: text.titleMedium?.copyWith(
                        color: sel ? context.buttonFg : (future ? p.borderStrong : context.inkColor),
                        fontWeight: sel || isNow ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = context.palette;
    final canNext = DateTime(_focused.year, _focused.month + 1, 1).isBefore(DateTime(_today.year, _today.month + 1, 1));

    Widget nav(IconData icon, String tip, VoidCallback? onTap) => IconButton(
          tooltip: tip,
          onPressed: onTap,
          style: IconButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: context.inkColor,
            disabledBackgroundColor: Colors.transparent,
            disabledForegroundColor: context.inkColor.withOpacity(.3),
            fixedSize: const Size.square(40),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dimens.rSm)),
          ),
          icon: Icon(icon, size: 24),
        );

    Widget chip(String label, DateTime day) {
      final on = isSameDay(_selected, day);
      return Expanded(
        child: GestureDetector(
          onTap: () {
            setState(() => _selected = _focused = day);
            WidgetsBinding.instance.addPostFrameCallback((_) => _centerSelected());
          },
          child: Container(
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? context.buttonBg : context.buttonBg.withOpacity(.55),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(label, style: text.labelLarge?.copyWith(color: context.buttonFg)),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(Dimens.pagePadding, 0, Dimens.pagePadding, 12 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(_cap(DateFormat('MMMM yyyy', 'es_MX').format(_focused)), style: text.titleLarge),
                ),
              ),
              nav(AppIcons.caretLeft, 'Mes anterior', () => _page(-1)),
              const SizedBox(width: 8),
              nav(AppIcons.caretRight, 'Mes siguiente', canNext ? () => _page(1) : null),
            ],
          ),
          const SizedBox(height: 2),
          _daysStrip(context),
          const SizedBox(height: 4),
          Row(
            children: [
              chip('Hoy', _today),
              const SizedBox(width: 10),
              chip('Ayer', _today.subtract(const Duration(days: 1))),
              const SizedBox(width: 10),
              chip('Hace 7 días', _today.subtract(const Duration(days: 7))),
            ],
          ),
          const SizedBox(height: 10),
          AppButton(
            label: 'Ver ${AppDates.longDay(AppDates.key(_selected))}',
            icon: AppIcons.check,
            onPressed: () => Navigator.of(context).pop(AppDates.key(_selected)),
          ),
        ],
      ),
    );
  }
}


class _Content extends ConsumerWidget {
  const _Content({required this.summary, required this.isToday});
  final DaySummary summary;
  final bool isToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (summary.count == 0) return _EmptyDay(isToday: isToday);
    final before = ref.watch(previousSummaryProvider).valueOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FadeSlideIn(child: _Hero(summary: summary, isToday: isToday, compare: _Compare.of(summary, before, isToday))),
        const SizedBox(height: 36),
        FadeSlideIn(
          delay: const Duration(milliseconds: 90),
          child: _RankSection(
            title: 'Por chofer',
            byUnit: false,
            total: summary.totalCents,
            items: [for (final r in summary.byDriver) RankedRow(name: r.name, cents: r.totalCents, caption: _count(r.count, 'pasajero', 'pasajeros'))],
          ),
        ),
        const SizedBox(height: 32),
        FadeSlideIn(
          delay: const Duration(milliseconds: 160),
          child: _RankSection(
            title: 'Por unidad',
            byUnit: true,
            total: summary.totalCents,
            items: [for (final r in summary.byUnit) RankedRow(name: r.name, cents: r.totalCents, caption: _count(r.count, 'pasajero', 'pasajeros'))],
          ),
        ),
        const SizedBox(height: 28),
        _AllChargesRow(day: summary.date, count: summary.count),
      ],
    );
  }
}

/// Día sin cobros: la mascota del dueño y un mensaje amable. Si hoy ya hay unidades en ruta, se avisa que pronto habrá cobros.
class _EmptyDay extends ConsumerWidget {
  const _EmptyDay({required this.isToday});
  final bool isToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final onRoute = isToday ? ref.watch(liveProvider.select((a) => a.valueOrNull?.shifts.length ?? 0)) : 0;
    // Siempre centrado en vertical: con alto acotado ocupa todo el espacio; dentro de un scroll, media pantalla.
    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : MediaQuery.sizeOf(context).height * .55),
        child: Center(child: _body(context, text, onRoute)),
      ),
    );
  }

  Widget _body(BuildContext context, TextTheme text, int onRoute) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Center(child: AjoloteFace(variant: AjoloteVariant.dueno, width: 220)),
          const SizedBox(height: 34),
          Semantics(
            liveRegion: true,
            child: Text(isToday ? 'Todavía no hay cobros hoy' : 'No hubo cobros este día', style: text.headlineSmall, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 8),
          Text(
            isToday ? 'Aparecerán aquí en cuanto un pasajero pague.' : 'Elige otro día en la semana de arriba.',
            style: text.bodyLarge?.copyWith(color: context.palette.muted, height: 1.5),
            textAlign: TextAlign.center,
          ),
          if (onRoute > 0) ...[
            const SizedBox(height: 20),
            OutlineChip(icon: AppIcons.bus, label: onRoute == 1 ? '1 unidad en ruta ahora' : '$onRoute unidades en ruta ahora'),
          ],
        ],
      ),
    );
  }
}

/// Cuánto más o menos se lleva que el día anterior. Hoy se compara solo hasta la hora de ahora (si no, la mañana
/// siempre perdería contra un día completo); un día pasado se compara contra el día entero anterior.
class _Compare {
  const _Compare({required this.diffCents, required this.suffix});
  final int diffCents;

  /// "ayer a esta hora" o "el día anterior".
  final String suffix;

  bool get same => diffCents == 0;
  bool get up => diffCents > 0;

  String get text => same ? 'Igual que $suffix' : '${Money.format(diffCents.abs())} ${up ? 'más' : 'menos'} que $suffix';
  String get spoken => same ? 'Igual que $suffix' : '${Money.spoken(diffCents.abs())} ${up ? 'más' : 'menos'} que $suffix';

  static _Compare? of(DaySummary now, DaySummary? before, bool isToday) {
    if (before == null) return null;
    var base = before.totalCents;
    if (isToday) {
      final mx = DateTime.now().toUtc().add(const Duration(hours: AppConfig.mxUtcOffsetHours));
      var sum = 0;
      for (var h = 0; h < mx.hour && h < before.hourly.length; h++) {
        sum += before.hourly[h];
      }
      // La hora en curso cuenta en proporción a los minutos que van.
      if (mx.hour < before.hourly.length) sum += (before.hourly[mx.hour] * mx.minute / 60).round();
      base = sum;
    }
    if (base <= 0) return null; // sin nada con qué comparar
    return _Compare(diffCents: now.totalCents - base, suffix: isToday ? 'ayer a esta hora' : 'el día anterior');
  }
}

/// La hora (0–23) en que más se cobró, o null si no hubo nada.
int? _peakHour(List<int> hourly) {
  var best = 0;
  int? at;
  for (var h = 0; h < hourly.length; h++) {
    if (hourly[h] > best) {
      best = hourly[h];
      at = h;
    }
  }
  return at;
}

/// La cifra del día, sin caja: qué es (y si va en vivo), el total, la comparación con ayer,
/// la curva del día y tres datos sueltos. Todo sobre el fondo, sin contornos.
class _Hero extends StatelessWidget {
  const _Hero({required this.summary, required this.isToday, required this.compare});
  final DaySummary summary;
  final bool isToday;
  final _Compare? compare;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final peak = _peakHour(summary.hourly);
    final drivers = summary.byDriver.length;
    final units = summary.byUnit.length;
    final title = isToday ? 'Cobrado hoy' : _cap(AppDates.longDay(summary.date));

    return Semantics(
      container: true,
      label: '$title: ${Money.spoken(summary.totalCents)}, ${_count(summary.count, 'pasaje cobrado', 'pasajes cobrados')}. '
          '${compare == null ? '' : '${compare!.spoken}. '}'
          '${_count(drivers, 'chofer', 'choferes')} y ${_count(units, 'unidad', 'unidades')}.'
          '${peak == null ? '' : ' Hora pico: ${AppDates.hourLabel(peak)}.'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: text.titleSmall?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
              if (isToday) const _LiveStatus(),
            ],
          ),
          const SizedBox(height: 4),
          _Amount(cents: summary.totalCents, color: context.inkColor),
          if (compare != null) ...[
            const SizedBox(height: 6),
            _DeltaLine(compare: compare!),
          ],
          const SizedBox(height: 22),
          Sparkline(values: summary.cumulative, height: 84, color: context.inkColor, grid: false, semanticLabel: 'Gráfica del dinero acumulado durante el día'),
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final h in const [0, 12, 23]) Text(AppDates.hourLabel(h), style: text.labelSmall?.copyWith(color: muted)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Container(height: .8, color: context.hairline),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Stat(value: '${summary.count}', label: summary.count == 1 ? 'pasaje' : 'pasajes')),
              Expanded(child: _Stat(value: '$drivers', label: drivers == 1 ? 'chofer' : 'choferes')),
              Expanded(child: _Stat(value: '$units', label: units == 1 ? 'unidad' : 'unidades')),
              if (peak != null) Expanded(child: _Stat(value: AppDates.hourLabel(peak), label: 'hora pico')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Total del día en grande. Cuando llega un cobro, la cifra sube contando en vez de saltar.
class _Amount extends StatelessWidget {
  const _Amount({required this.cents, required this.color});
  final int cents;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = tabular(Theme.of(context).textTheme.displayLarge).copyWith(color: color, fontSize: 54, height: 1.05, letterSpacing: -1.8);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: cents.toDouble()),
      duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(Money.format(v.round()), style: style),
      ),
    );
  }
}

/// "↗ $120 más que ayer a esta hora": la flecha y la palabra dicen si sube o baja (no solo el color).
class _DeltaLine extends StatelessWidget {
  const _DeltaLine({required this.compare});
  final _Compare compare;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final icon = compare.same ? Icons.trending_flat_rounded : (compare.up ? Icons.trending_up_rounded : Icons.trending_down_rounded);
    return Row(
      children: [
        Icon(icon, size: 18, color: compare.up ? context.inkColor : context.palette.muted),
        const SizedBox(width: 6),
        Flexible(child: Text(compare.text, style: text.bodyMedium?.copyWith(color: context.inkAt(.72)), maxLines: 2, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// "● 2 en ruta": un punto y una frase corta, sin píldora. Escucha solo su propio dato, para que la pantalla
/// no se reconstruya cada vez que llega el estado de las unidades.
class _LiveStatus extends ConsumerWidget {
  const _LiveStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(liveProvider.select((a) => a.valueOrNull?.shifts.length ?? 0));
    final muted = context.palette.muted;
    return Semantics(
      liveRegion: true,
      label: n == 0 ? 'Ninguna unidad en ruta ahora' : '${_count(n, 'unidad', 'unidades')} en ruta ahora',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: n == 0 ? context.inkAt(.3) : context.inkColor)),
          const SizedBox(width: 7),
          Text(n == 0 ? 'Sin unidades en ruta' : '$n en ruta', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: muted)),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: tabular(text.titleLarge).copyWith(fontWeight: FontWeight.w800))),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: text.bodySmall?.copyWith(color: context.palette.muted))),
      ],
    );
  }
}

class RankedRow {
  const RankedRow({required this.name, required this.cents, required this.caption});
  final String name;
  final int cents;
  final String caption;
}

/// Ranking sin caja: título con la cantidad a la derecha y filas separadas por una línea fina.
/// Muestra los primeros [_top]; si hay más, un renglón al pie los despliega.
class _RankSection extends StatefulWidget {
  const _RankSection({required this.title, required this.byUnit, required this.items, required this.total});
  final String title;

  /// true: avatar con el icono de camión (unidades); false: iniciales (choferes).
  final bool byUnit;
  final List<RankedRow> items;
  final int total;

  @override
  State<_RankSection> createState() => _RankSectionState();
}

class _RankSectionState extends State<_RankSection> {
  static const _top = 4;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final items = widget.items;
    final shown = _all || items.length <= _top ? items : items.sublist(0, _top);
    final max = items.fold<int>(1, (m, i) => i.cents > m ? i.cents : m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Semantics(header: true, child: Text(widget.title, style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)))),
            Text('${items.length}', style: tabular(text.bodyMedium).copyWith(color: context.palette.muted)),
          ],
        ),
        const SizedBox(height: 4),
        for (var n = 0; n < shown.length; n++) ...[
          if (n > 0) const OwnerDivider(indent: 50),
          _RankTile(item: shown[n], rank: n, max: max, total: widget.total, byUnit: widget.byUnit),
        ],
        if (items.length > _top)
          Semantics(
            button: true,
            label: _all ? 'Ver menos' : 'Ver los ${items.length}',
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(Dimens.rMd),
              onTap: () => setState(() => _all = !_all),
              child: SizedBox(
                height: 48,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(_all ? 'Ver menos' : 'Ver los ${items.length}', style: text.labelLarge?.copyWith(color: context.palette.muted)),
                    const SizedBox(width: 4),
                    Icon(_all ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 20, color: context.palette.muted),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _RankTile extends StatelessWidget {
  const _RankTile({required this.item, required this.rank, required this.max, required this.total, required this.byUnit});
  final RankedRow item;
  final int rank;
  final int max;
  final int total;
  final bool byUnit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final pct = total > 0 ? (item.cents * 100 / total).round() : 0;
    return Semantics(
      label: '${rank + 1}. ${item.name}: ${Money.spoken(item.cents)}, ${item.caption}, $pct por ciento del total',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: context.inkAt(.08)),
              child: byUnit
                  ? Icon(AppIcons.bus, size: 18, color: context.inkColor)
                  : Text(initialsOf(item.name), style: text.labelLarge?.copyWith(fontWeight: FontWeight.w800, fontSize: 13)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(item.name, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 10),
                      Text(Money.format(item.cents), style: tabular(text.titleSmall).copyWith(fontWeight: FontWeight.w800)),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text('${item.caption} · $pct %', style: text.bodySmall?.copyWith(color: muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: (item.cents / max).clamp(0.0, 1.0),
                      minHeight: 3,
                      color: rank == 0 ? context.inkColor : context.inkAt(.4),
                      backgroundColor: context.inkAt(.08),
                    ),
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

/// Entrada al detalle de cobros: un renglón con línea fina arriba, sin caja ni botón pesado.
class _AllChargesRow extends StatelessWidget {
  const _AllChargesRow({required this.day, required this.count});
  final String day;
  final int count;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: 'Ver todos los cobros: ${_count(count, 'cobro', 'cobros')}, uno por uno, con hora y chofer.',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: .8, color: context.hairline),
          InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HistoryPage(day: day))),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Row(
                children: [
                  Icon(AppIcons.receipt, size: 20, color: context.inkColor),
                  const SizedBox(width: 14),
                  Expanded(child: Text('Todos los cobros', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
                  Text('$count', style: tabular(text.bodyMedium).copyWith(color: context.palette.muted)),
                  const SizedBox(width: 8),
                  Icon(AppIcons.arrowRight, size: 18, color: context.palette.muted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
