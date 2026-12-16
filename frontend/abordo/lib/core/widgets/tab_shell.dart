import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../utils/motion.dart';
import '../theme/app_tones.dart';

/// Una pestaña de [TabShell]: título y par de iconos (normal / seleccionado).
class NavTab {
  const NavTab(this.title, this.icon, [IconData? selectedIcon]) : selectedIcon = selectedIcon ?? icon;
  final String title;
  final IconData icon;
  final IconData selectedIcon;
}

/// Estructura compartida de pasajero y dueño: barra superior compacta con el título de la pestaña
/// y, abajo, una barra flotante oscura donde la pestaña activa se abre en una píldora rosa.
/// Solo se construye [body] (la pestaña visible), así las demás liberan consultas y temporizadores.
class TabShell extends StatelessWidget {
  const TabShell({
    super.key,
    required this.tabs,
    required this.index,
    required this.onSelect,
    required this.body,
    this.selectedFraction = .4,
    this.topColor,
    this.bare = false,
  });

  /// Sin barra superior: la pestaña dibuja su propia cabecera hasta arriba de la pantalla.
  final bool bare;

  /// Color de la barra superior (incluida la zona de la hora y la batería). Null: la barra va al color del fondo,
  /// con texto de tinta. Si se pasa un color oscuro (negro), el texto y los iconos van en blanco.
  final Color? topColor;

  final List<NavTab> tabs;
  final int index;
  final ValueChanged<int> onSelect;
  final Widget body;

  /// Parte del ancho de la barra que ocupa la píldora de la pestaña activa.
  final double selectedFraction;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final fade = reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 220);

    return Scaffold(
      // Barra superior estándar (AppBar) con el estilo del tema (negra).
      appBar: bare ? null : AppBar(
        backgroundColor: topColor,
        // Con barra negra (topColor) el texto, los iconos y la hora/batería van en blanco.
        foregroundColor: topColor == null ? null : Colors.white,
        titleTextStyle: topColor == null ? null : Theme.of(context).textTheme.headlineSmall?.copyWith(color: Colors.white),
        systemOverlayStyle: topColor == null ? null : SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent),
        automaticallyImplyLeading: false,
        leading: canPop
            ? IconButton(
                tooltip: 'Regresar',
                onPressed: () => Navigator.of(context).maybePop(),
                // Solo el icono, sin círculo de fondo: tinta sobre el fondo, blanco sobre la barra negra.
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: topColor == null ? context.inkColor : Colors.white,
                ),
                icon: const Icon(AppIcons.back, size: 24),
              )
            : null,
        title: Semantics(
          header: true,
          child: Text(tabs[index].title, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: _Centered(
          child: Padding(
            padding: EdgeInsets.only(top: bare || topColor != null ? 0 : 6),
            child: KeyedSubtree(key: ValueKey(index), child: body),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Dimens.pagePadding, 6, Dimens.pagePadding, 12),
          child: Align(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: Dimens.maxContentWidth - 2 * Dimens.pagePadding),
              child: Container(
                height: 66,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(color: context.panelColor, borderRadius: BorderRadius.circular(99)),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final selected = c.maxWidth * selectedFraction;
                    final other = (c.maxWidth - selected) / (tabs.length - 1);
                    return Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          _NavItem(
                            tab: tabs[i],
                            selected: i == index,
                            width: i == index ? selected : other,
                            duration: fade,
                            onTap: () => onSelect(i),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Contenido arriba al centro con el ancho máximo de la app.
class _Centered extends StatelessWidget {
  const _Centered({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: Dimens.maxContentWidth), child: child),
      );
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.tab, required this.selected, required this.width, required this.duration, required this.onTap});
  final NavTab tab;
  final bool selected;
  final double width;
  final Duration duration;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? '${tab.title}, pestaña actual' : tab.title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: selected
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap();
              },
        child: AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          width: width,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: selected ? AppColors.rose : Colors.transparent, borderRadius: BorderRadius.circular(99)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? tab.selectedIcon : tab.icon, size: 24, color: selected ? AppColors.ink : Colors.white.withOpacity(.72)),
              if (selected) ...[
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    tab.title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(color: AppColors.ink),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
