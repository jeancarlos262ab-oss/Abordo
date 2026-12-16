import 'package:flutter/material.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/state_views.dart';
import '../state/owner_providers.dart';
import '../../../core/theme/app_tones.dart';

/// Línea fina entre filas de una lista abierta.
class OwnerDivider extends StatelessWidget {
  const OwnerDivider({super.key, this.indent = 0});
  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: indent),
        child: Container(height: .8, color: context.hairline),
      );
}

/// "Juan Pérez" -> "JP". Con [max] = 1 devuelve solo la inicial.
String initialsOf(String name, {int max = 2}) {
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  final buf = StringBuffer();
  for (final w in parts.take(max)) {
    buf.write(w[0]);
  }
  return buf.toString().toUpperCase();
}

/// Iniciales sobre un círculo de tinta (o apagado si la persona no tiene acceso).
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 56, this.active = true, this.letters = 2});
  final String name;
  final double size;
  final bool active;
  final int letters;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: active ? context.buttonBg : context.inkAt(.1)),
        child: Text(
          initialsOf(name, max: letters),
          style: text.titleLarge?.copyWith(
            color: active ? context.buttonFg : context.inkAt(.55),
            fontSize: size * .36,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// Estado con punto de color y texto (nunca solo color).
class StateTag extends StatelessWidget {
  const StateTag({super.key, required this.label, required this.on});
  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 5, 12, 5),
      decoration: BoxDecoration(color: context.inkAt(.08), borderRadius: BorderRadius.circular(99)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: on ? AppColors.success : context.inkAt(.35)),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: context.inkColor),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Etiqueta con solo contorno y un icono.
class OutlineChip extends StatelessWidget {
  const OutlineChip({super.key, required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 13, 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: context.inkAt(.3), width: .8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: context.inkColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: context.inkColor),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón grande de ancho completo: tinta con texto rosa.
class InkButton extends StatelessWidget {
  const InkButton({super.key, required this.label, required this.onPressed, this.icon, this.loading = false});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final bg = context.buttonBg;
    final fg = context.buttonFg;
    final enabled = onPressed != null && !loading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: 54,
        width: double.infinity,
        child: Material(
          color: (enabled || loading) ? bg : bg.withOpacity(.4),
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled
                ? () {
                    HapticFeedback.lightImpact();
                    onPressed!();
                  }
                : null,
            child: Center(
              child: loading
                  ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.6, color: fg))
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
                        Flexible(
                          child: Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg), overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pareja secundaria de [InkButton]: mismo alto y ancho completo, pero sin fondo y con contorno
/// negro (p. ej. "Cancelar" debajo de "Vincular cuenta").
class InkOutlineButton extends StatelessWidget {
  const InkOutlineButton({super.key, required this.label, required this.onPressed, this.icon});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = context.inkColor;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        height: 54,
        width: double.infinity,
        child: Material(
          color: Colors.transparent,
          shape: StadiumBorder(side: BorderSide(color: fg, width: 1.2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onPressed!();
                  },
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
                  Flexible(child: Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg), overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Botón compacto en forma de píldora: negro sólido si [filled]; si no, sin fondo y con contorno
/// negro (así dos botones juntos nunca son los dos negros).
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, required this.onPressed, this.icon, this.filled = false, this.dense = false});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool filled;

  /// Versión baja (34 de alto) para filas compactas de las listas.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? context.buttonFg : context.inkColor;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: filled ? context.buttonBg : Colors.transparent,
        shape: StadiumBorder(side: filled ? BorderSide.none : BorderSide(color: context.inkColor, width: 1.2)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: dense ? 34 : 44),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[Icon(icon, size: dense ? 16 : 18, color: fg), SizedBox(width: dense ? 6 : 8)],
                  Flexible(child: Text(label, style: (dense ? Theme.of(context).textTheme.labelMedium : Theme.of(context).textTheme.labelLarge)?.copyWith(color: fg), overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Acción rápida: icono en un círculo y su nombre debajo. Sin contenedor alrededor.
class QuickAction extends StatelessWidget {
  const QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.semanticLabel,
    this.primary = false,
    this.loading = false,
    this.compact = false,
  });

  /// Versión chica: solo el círculo (sin texto), para ponerla en una esquina.
  final bool compact;
  final IconData icon;
  final String label;
  final String? semanticLabel;
  final VoidCallback onTap;
  final bool primary;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final fg = context.buttonFg;
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: loading
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        radius: compact ? 28 : 44,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 0 : 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: compact ? 42 : 54,
                height: compact ? 42 : 54,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: context.buttonBg),
                child: loading
                    ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
                    : Icon(icon, size: compact ? 20 : 22, color: fg),
              ),
              if (!compact) ...[
              const SizedBox(height: 6),
              Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: context.inkColor), maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Acción de fila: icono sin fondo con su nombre escrito debajo, para que se entienda qué hace.
class MiniIconButton extends StatelessWidget {
  const MiniIconButton({super.key, required this.icon, required this.label, required this.caption, required this.onTap, this.loading = false});
  final IconData icon;

  /// Descripción larga para lectores de pantalla y tooltip.
  final String label;

  /// Nombre corto visible bajo el icono.
  final String caption;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(Dimens.rSm),
          onTap: (onTap == null || loading)
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
          child: RowActionBox(
            caption: caption,
            child: loading ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: context.inkColor)) : Icon(icon, size: 22, color: context.inkColor),
          ),
        ),
      ),
    );
  }
}

/// Caja de 52 de ancho: un control arriba (icono o interruptor) y su nombre debajo.
class RowActionBox extends StatelessWidget {
  const RowActionBox({super.key, required this.child, required this.caption});
  final Widget child;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 52,
      height: 50,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(height: 28, child: Center(child: child)),
          const SizedBox(height: 1),
          Text(caption, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.inkColor), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

/// Una opción del menú de una fila.
class RowMenuItem {
  const RowMenuItem({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

/// Botón "Más" (sin fondo): abre una lista vertical con el nombre de cada acción.
class RowMenu extends StatelessWidget {
  const RowMenu({super.key, required this.items, this.loading = false});
  final List<RowMenuItem> items;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return RowActionBox(caption: 'Imprimiendo', child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: context.inkColor)));
    }
    final text = Theme.of(context).textTheme;
    return PopupMenuButton<int>(
      tooltip: 'Más acciones',
      padding: EdgeInsets.zero,
      color: context.strongFill,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dimens.rMd), side: BorderSide(color: context.inkAt(.32), width: 1)),
      onSelected: (i) {
        HapticFeedback.selectionClick();
        items[i].onTap();
      },
      itemBuilder: (_) => [
        for (var i = 0; i < items.length; i++)
          PopupMenuItem<int>(
            value: i,
            child: Row(
              children: [
                Icon(items[i].icon, size: 20, color: context.inkColor),
                const SizedBox(width: 12),
                Text(items[i].label, style: text.titleSmall),
              ],
            ),
          ),
      ],
      child: RowActionBox(caption: 'Más', child: Icon(Icons.more_vert, size: 22, color: context.inkColor)),
    );
  }
}

/// Punto de estado con texto en una línea (nunca solo color): la versión compacta de [StateTag].
class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.label, required this.on});
  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(shape: BoxShape.circle, color: on ? AppColors.success : context.inkAt(.35)),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: context.inkColor), maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// Contorno de cada elemento de una lista: solo borde (sin relleno), para no perder dónde
/// empieza y termina cada unidad o chofer.
class OwnerItemBox extends StatelessWidget {
  const OwnerItemBox({super.key, required this.child, this.compact = false});
  final Widget child;

  /// Menos margen interior y esquinas más cerradas (listas del dueño).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(compact ? Dimens.rMd : Dimens.rLg),
        border: Border.all(color: context.inkAt(.32), width: 1),
      ),
      child: child,
    );
  }
}

/// Título de una lista: cantidad grande y una línea de apoyo.
class OwnerListHeader extends StatelessWidget {
  const OwnerListHeader({super.key, required this.title, this.subtitle, this.compact = false});
  final String title;
  final String? subtitle;

  /// Título y apoyo en una sola línea (listas del dueño).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (compact) {
      return Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(title, style: text.titleLarge),
            if (subtitle != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: Text(subtitle!, style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant), maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ],
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 0, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.displaySmall),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle!, style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

/// Estilo de los campos sobre el fondo rosa: relleno suave de tinta en lugar de blanco.
InputDecorationTheme ownerInputTheme(BuildContext context) {
  final text = Theme.of(context).textTheme;
  final scheme = Theme.of(context).colorScheme;
  final danger = scheme.error;
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(Dimens.rMd),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecorationTheme(
    filled: true,
    fillColor: context.inkAt(.07),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
    border: border(Colors.transparent),
    enabledBorder: border(Colors.transparent),
    focusedBorder: border(context.inkColor, 1.5),
    errorBorder: border(danger),
    focusedErrorBorder: border(danger, 1.5),
    hintStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant.withOpacity(.75)),
    errorStyle: text.titleSmall?.copyWith(color: danger),
    errorMaxLines: 3,
    prefixIconColor: scheme.onSurfaceVariant,
    suffixIconColor: scheme.onSurfaceVariant,
  );
}

/// Carga del panel: un girador en el centro (sin esqueletos).
class OwnerSkeleton extends StatelessWidget {
  const OwnerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: 'Cargando…',
      child: const ExcludeSemantics(
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          ),
        ),
      ),
    );
  }
}

/// Como `AsyncValueView`, pero con la carga propia del panel (sin tarjetas blancas).
class OwnerAsync<T> extends StatelessWidget {
  const OwnerAsync({super.key, required this.value, required this.data, this.onRetry, this.loading});
  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;
  final Widget? loading;

  @override
  Widget build(BuildContext context) => value.when(
        skipLoadingOnReload: true,
        data: data,
        loading: () => loading ?? const OwnerSkeleton(),
        error: (e, _) => MessageView(icon: AppIcons.wifiSlash, message: friendlyError(e), onAction: onRetry),
      );
}

/// Lista abierta (unidades, choferes): encabezado con cantidades, filas separadas por una línea
/// fina, jalar para actualizar y un botón de tinta con TEXTO para agregar.
class OwnerList<T> extends StatelessWidget {
  const OwnerList({
    super.key,
    required this.value,
    required this.onRefresh,
    required this.header,
    required this.itemBuilder,
    required this.emptyIcon,
    required this.emptyMessage,
    required this.addLabel,
    required this.onAdd,
    this.filterBar,
    this.keep,
    this.filteredEmptyMessage = 'Ninguno coincide con este filtro.',
    this.hasMore = false,
    this.loadingMore = false,
    this.loadMoreFailed = false,
    this.onLoadMore,
    this.boxed = true,
  });

  /// true: cada fila va dentro de un [OwnerItemBox]. false: la fila dibuja su propio contorno (p. ej. [OwnerCard]).
  final bool boxed;

  /// Paginación: faltan elementos por traer. Se piden solos al acercarse al final del scroll; el botón del pie
  /// sirve para reintentar si falló (y para quien no puede hacer scroll, p. ej. con un filtro que deja pocas filas).
  final bool hasMore;
  final bool loadingMore;
  final bool loadMoreFailed;
  final VoidCallback? onLoadMore;

  /// Filtros (p. ej. [OwnerFilterChips]) bajo el encabezado, con la lista completa para contar.
  final Widget Function(BuildContext context, List<T> all)? filterBar;

  /// Qué elementos se muestran con el filtro actual (null = todos).
  final bool Function(T item)? keep;
  final String filteredEmptyMessage;

  final AsyncValue<List<T>> value;
  final Future<void> Function() onRefresh;
  final Widget Function(BuildContext context, List<T> items) header;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final IconData emptyIcon;
  final String emptyMessage;
  final String addLabel;
  final VoidCallback onAdd;

  Widget _footer(BuildContext context) {
    if (!hasMore) return const SizedBox(height: 4);
    if (loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.5))),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: TextButton.icon(
          onPressed: onLoadMore,
          icon: Icon(loadMoreFailed ? AppIcons.refresh : AppIcons.caretDown, size: 20),
          label: Text(loadMoreFailed ? 'No se pudo cargar. Reintentar' : 'Cargar más'),
        ),
      ),
    );
  }

  List<Widget> _rows(BuildContext context, List<T> shown) {
    if (shown.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
          child: Text(
            filteredEmptyMessage,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.palette.muted),
          ),
        ),
      ];
    }
    return [
      for (var i = 0; i < shown.length; i++) ...[
        if (i > 0) const SizedBox(height: 14),
        if (boxed) OwnerItemBox(compact: true, child: itemBuilder(context, shown[i])) else itemBuilder(context, shown[i]),
      ],
    ];
  }

  /// Filas visibles con el filtro actual. Si el filtro las deja en cero pero faltan páginas, se piden solas
  /// (así "En ruta" encuentra las unidades que no venían en la primera página).
  List<Widget> _shownRows(BuildContext context, List<T> items) {
    final shown = keep == null ? items : [for (final i in items) if (keep!(i)) i];
    if (shown.isEmpty && hasMore && !loadingMore && !loadMoreFailed && onLoadMore != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onLoadMore!());
      return const [];
    }
    return _rows(context, shown);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Stack(
      children: [
        OwnerAsync<List<T>>(
          value: value,
          onRetry: onRefresh,
          loading: const Padding(padding: EdgeInsets.symmetric(horizontal: Dimens.pagePadding), child: OwnerSkeleton()),
          data: (items) => items.isEmpty
              ? MessageView(face: AjoloteVariant.dueno, icon: emptyIcon, message: emptyMessage, actionLabel: addLabel, onAction: onAdd, shine: true)
              : RefreshIndicator(
                  color: AppColors.rose,
                  backgroundColor: context.panelColor,
                  onRefresh: onRefresh,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      // A 400 px del final se pide la siguiente página (sin interrumpir el scroll).
                      if (hasMore && !loadingMore && !loadMoreFailed && n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 400) {
                        onLoadMore?.call();
                      }
                      return false;
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(Dimens.pagePadding, 0, Dimens.pagePadding, 96),
                      children: [
                        header(context, items),
                        if (filterBar != null) ...[
                          const SizedBox(height: 14),
                          filterBar!(context, items),
                        ],
                        const SizedBox(height: 16),
                        ..._shownRows(context, items),
                        _footer(context),
                      ],
                    ),
                  ),
                ),
        ),
        if (value.valueOrNull?.isNotEmpty ?? false)
          Positioned(
            right: Dimens.pagePadding,
            bottom: 16,
            child: FloatingActionButton.extended(
              onPressed: onAdd,
              elevation: 0,
              focusElevation: 0,
              hoverElevation: 0,
              highlightElevation: 0,
              shape: const StadiumBorder(),
              backgroundColor: context.buttonBg,
              foregroundColor: context.buttonFg,
              icon: const Icon(AppIcons.plus, size: 22),
              label: Text(addLabel, style: text.labelLarge?.copyWith(color: context.buttonFg)),
            ),
          ),
      ],
    );
  }
}


/// Fichas para filtrar una lista del dueño: "Todas", "En ruta" y "Libres", cada una con su cantidad.
class OwnerFilterChips extends StatelessWidget {
  const OwnerFilterChips({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.total,
    required this.busy,
    required this.free,
  });

  final OwnerFilter selected;
  final ValueChanged<OwnerFilter> onSelected;
  final int total;
  final int busy;
  final int free;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget chip(OwnerFilter f, String label, int n, IconData icon) {
      final on = selected == f;
      final fg = on ? context.buttonFg : context.inkColor;
      return Semantics(
        button: true,
        selected: on,
        label: '$label, $n',
        excludeSemantics: true,
        child: Material(
          color: on ? context.buttonBg : Colors.transparent,
          shape: StadiumBorder(side: on ? BorderSide.none : BorderSide(color: context.inkColor, width: 1.2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onSelected(f);
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 34),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: fg),
                    const SizedBox(width: 5),
                    Text('$label  $n', style: text.labelMedium?.copyWith(color: fg)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(OwnerFilter.all, 'Todos', total, AppIcons.checklist),
          const SizedBox(width: 6),
          chip(OwnerFilter.busy, 'En ruta', busy, AppIcons.bus),
          const SizedBox(width: 6),
          chip(OwnerFilter.free, 'Libres', free, AppIcons.circleEmpty),
        ],
      ),
    );
  }
}


// ───────────────────────── Tarjetas del dueño (Unidades y Choferes) ─────────────────────────

/// Estado de una unidad o de un chofer. Cada tono se distingue por forma y texto, no solo por color.
enum PillTone { live, warn, idle, off }

/// Estado en una píldora: "En ruta" (rellena), "Fuera de ruta" (con aviso), "Libre" (hueca) y "Apagada" (tenue).
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.tone});
  final String label;
  final PillTone tone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ink = context.inkColor;
    Color bg = Colors.transparent;
    Color fg = ink;
    Color? border = context.inkAt(.4);
    Widget mark = const SizedBox.shrink();
    switch (tone) {
      case PillTone.live:
        bg = context.buttonBg;
        fg = context.buttonFg;
        border = null;
        mark = Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: fg));
      case PillTone.warn:
        fg = context.palette.danger;
        border = context.palette.danger;
        mark = Icon(AppIcons.warning, size: 14, color: fg);
      case PillTone.idle:
        mark = Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ink, width: 1.6)));
      case PillTone.off:
        bg = context.inkAt(.08);
        fg = context.palette.muted;
        border = null;
        mark = Container(width: 9, height: 2.5, decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(2)));
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: border == null ? null : Border.all(color: border, width: 1.2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 14, child: Center(child: mark)),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: text.labelMedium?.copyWith(color: fg), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}

/// Contorno de una tarjeta de unidad o de chofer: el mismo de siempre (solo borde, sin relleno).
/// A diferencia de [OwnerItemBox] no lleva margen interior, para que la barra de acciones llegue de lado a lado.
class OwnerCard extends StatelessWidget {
  const OwnerCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Dimens.rMd),
        border: Border.all(color: context.inkAt(.32), width: 1),
      ),
      child: child,
    );
  }
}

/// Lo que se está cobrando ahora, sobre la superficie oscura (la misma de la cifra del día).
/// Es lo único oscuro de una tarjeta: así se ve de un vistazo qué unidades y choferes están trabajando.
/// Al tocarla se abren los detalles del turno.
class LiveBand extends StatelessWidget {
  const LiveBand({
    super.key,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.onTap,
    required this.semanticLabel,
    this.avatarName,
    this.icon,
  });

  final String title;
  final String subtitle;
  final String amount;
  final VoidCallback onTap;
  final String semanticLabel;

  /// Iniciales en el círculo (un chofer). Si es null se usa [icon] (una unidad).
  final String? avatarName;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final on = context.isDarkTheme ? context.palette.text : Colors.white;
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Material(
        color: context.panelColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dimens.rSm)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: on.withOpacity(.14)),
                  child: avatarName != null
                      ? Text(initialsOf(avatarName!), style: text.labelLarge?.copyWith(color: on, fontWeight: FontWeight.w800))
                      : Icon(icon, size: 20, color: on),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: text.titleMedium?.copyWith(color: on), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(subtitle, style: text.bodySmall?.copyWith(color: on.withOpacity(.72)), maxLines: 2, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(amount, style: tabular(text.titleLarge?.copyWith(color: on, fontWeight: FontWeight.w800))),
                const SizedBox(width: 4),
                Icon(AppIcons.caretRight, size: 16, color: on.withOpacity(.55)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Una acción visible al pie de una tarjeta: icono y nombre escrito (nada de iconos sueltos).
class CardAction {
  const CardAction({required this.label, required this.icon, required this.onTap, this.loading = false});
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool loading;
}

/// Barra de acciones al pie de una tarjeta: celdas del mismo ancho, separadas por líneas finas,
/// cada una de al menos 50 de alto. Con [menu] se agrega al final una celda "Más" con acciones poco frecuentes.
class CardActionBar extends StatelessWidget {
  const CardActionBar({super.key, required this.actions, this.menu = const []});
  final List<CardAction> actions;
  final List<RowMenuItem> menu;

  @override
  Widget build(BuildContext context) {
    final cells = <Widget>[
      for (final a in actions) _ActionCell(action: a),
      if (menu.isNotEmpty) _MenuCell(items: menu),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: context.hairline, width: .8))),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(border: i == 0 ? null : Border(left: BorderSide(color: context.hairline, width: .8))),
                child: cells[i],
              ),
            ),
        ],
      ),
    );
  }
}

class _CellFace extends StatelessWidget {
  const _CellFace({required this.icon, required this.label, this.loading = false});
  final IconData icon;
  final String label;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final ink = context.inkColor;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (loading) SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: ink)) else Icon(icon, size: 18, color: ink),
              const SizedBox(width: 6),
              Flexible(child: Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: ink), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionCell extends StatelessWidget {
  const _ActionCell({required this.action});
  final CardAction action;

  @override
  Widget build(BuildContext context) {
    final enabled = action.onTap != null && !action.loading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: action.label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  action.onTap!();
                }
              : null,
          child: _CellFace(icon: action.icon, label: action.label, loading: action.loading),
        ),
      ),
    );
  }
}

class _MenuCell extends StatelessWidget {
  const _MenuCell({required this.items});
  final List<RowMenuItem> items;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PopupMenuButton<int>(
      tooltip: 'Más acciones',
      padding: EdgeInsets.zero,
      color: context.strongFill,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dimens.rMd), side: BorderSide(color: context.inkAt(.32), width: 1)),
      onSelected: (i) {
        HapticFeedback.selectionClick();
        items[i].onTap();
      },
      itemBuilder: (_) => [
        for (var i = 0; i < items.length; i++)
          PopupMenuItem<int>(
            value: i,
            child: Row(
              children: [
                Icon(items[i].icon, size: 20, color: context.inkColor),
                const SizedBox(width: 12),
                Text(items[i].label, style: text.titleSmall),
              ],
            ),
          ),
      ],
      child: const _CellFace(icon: Icons.more_horiz, label: 'Más'),
    );
  }
}

/// Resumen y filtro en uno: tres cifras grandes (todas, en ruta, libres) que además filtran la lista.
/// Reemplaza al título con cantidades y a las fichas de filtro, que decían lo mismo dos veces.
class OwnerSummaryTabs extends StatelessWidget {
  const OwnerSummaryTabs({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.total,
    required this.busy,
    required this.free,
    required this.allLabel,
    required this.busyLabel,
    required this.freeLabel,
    this.footnote,
  });

  final OwnerFilter selected;
  final ValueChanged<OwnerFilter> onSelected;
  final int total;
  final int busy;
  final int free;
  final String allLabel;
  final String busyLabel;
  final String freeLabel;

  /// Una línea de apoyo bajo las cifras (p. ej. cuántas unidades están apagadas).
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget tile(OwnerFilter f, String label, int n) {
      final on = selected == f;
      final fg = on ? context.buttonFg : context.inkColor;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: '$label, $n',
          excludeSemantics: true,
          child: Material(
            color: on ? context.buttonBg : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Dimens.rMd),
              side: on ? BorderSide.none : BorderSide(color: context.inkAt(.32), width: 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                HapticFeedback.selectionClick();
                onSelected(f);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$n', style: tabular(text.displaySmall?.copyWith(color: fg, height: 1.05))),
                    const SizedBox(height: 2),
                    Text(label, style: text.labelMedium?.copyWith(color: fg), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            tile(OwnerFilter.all, allLabel, total),
            const SizedBox(width: 8),
            tile(OwnerFilter.busy, busyLabel, busy),
            const SizedBox(width: 8),
            tile(OwnerFilter.free, freeLabel, free),
          ],
        ),
        if (footnote != null)
          Padding(
            padding: const EdgeInsets.only(top: 10, left: 2),
            child: Text(footnote!, style: text.bodySmall?.copyWith(color: context.palette.muted)),
          ),
      ],
    );
  }
}

/// Bloque de configuración que se abre y se cierra (rutas, quién escoge la unidad). Cerrado ocupa una sola
/// fila con su resumen, para que lo principal —las unidades o los choferes— quede a la vista al entrar.
class SetupPanel extends StatefulWidget {
  const SetupPanel({
    super.key,
    required this.icon,
    required this.title,
    required this.summary,
    required this.child,
    this.openByDefault = false,
  });

  final IconData icon;
  final String title;

  /// Estado actual en una línea, visible aun con el bloque cerrado.
  final String summary;
  final Widget child;

  /// Abierto mientras la persona no lo toque (p. ej. cuando aún no hay ninguna ruta).
  final bool openByDefault;

  @override
  State<SetupPanel> createState() => _SetupPanelState();
}

class _SetupPanelState extends State<SetupPanel> {
  bool? _open;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final open = _open ?? widget.openByDefault;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Dimens.rMd),
        border: Border.all(color: context.inkAt(.32), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            label: '${widget.title}. ${widget.summary}. ${open ? 'Toca para cerrar.' : 'Toca para abrir.'}',
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _open = !open);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 60),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                    child: Row(
                      children: [
                        Icon(widget.icon, size: 22, color: context.inkColor),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(widget.title, style: text.titleMedium),
                              Text(widget.summary, style: text.bodySmall?.copyWith(color: context.palette.muted), maxLines: 2, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        AnimatedRotation(
                          turns: open ? .5 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(AppIcons.caretDown, size: 20, color: context.inkColor),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(height: .8, color: context.hairline),
                        const SizedBox(height: 12),
                        widget.child,
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
