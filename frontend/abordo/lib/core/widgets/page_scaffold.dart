import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import '../theme/app_tones.dart';
import 'brand_hero.dart';

/// Esqueleto de pantalla: contenido centrado con ancho máximo y relleno uniforme.
///
/// * Sin `hero`: barra superior normal con `title` y `actions`.
/// * Con `hero`: cabecera de marca (tinta + resplandor + ruta punteada) con el botón de regreso,
///   el `title` y las `actions` dentro de ella, y `hero` como contenido debajo de la barra.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.child,
    this.title,
    this.actions,
    this.hero,
    this.scroll = true,
    this.bottomBar,
    this.floatingActionButton,
    this.showBack = true,
    this.overlap = true,
    this.cover = false,
    this.leading,
  });

  /// Con `hero`: widget de la esquina superior izquierda cuando no hay botón de regreso (p. ej. un menú).
  final Widget? leading;

  final Widget child;
  final String? title;
  final List<Widget>? actions;
  final Widget? hero;
  final bool scroll;
  final Widget? bottomBar;
  final Widget? floatingActionButton;
  final bool showBack;

  /// Con `hero`, el primer bloque del contenido sube y se monta sobre la cabecera (tarjeta flotante).
  final bool overlap;

  /// La cabecera usa la portada del usuario como fondo.
  final bool cover;

  @override
  Widget build(BuildContext context) {
    final hasHero = hero != null;
    final showBar = hasHero && (title != null || actions != null || leading != null || (showBack && Navigator.of(context).canPop()));

    final lift = hasHero && overlap ? Dimens.heroOverlap : 0.0;
    Widget constrainedBody = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Dimens.maxContentWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(Dimens.pagePadding, hasHero ? 0 : 8, Dimens.pagePadding, 24 + MediaQuery.paddingOf(context).bottom),
          child: child,
        ),
      ),
    );
    if (lift > 0) {
      // La cabecera reserva el espacio y el contenido se pinta (y recibe toques) encima de ella.
      constrainedBody = Transform.translate(offset: Offset(0, -lift), child: constrainedBody);
    }

    final body = hasHero
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BrandHero(
                cover: cover,
                padding: EdgeInsets.fromLTRB(Dimens.pagePadding, 0, Dimens.pagePadding, 24 + lift),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showBar) HeroTopBar(title: title, actions: actions, showBack: showBack, leading: leading) else const SizedBox(height: 12),
                    const SizedBox(height: 4),
                    hero!,
                  ],
                ),
              ),
              constrainedBody,
            ],
          )
        : constrainedBody;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: hasHero || (title == null && actions == null)
          ? null
          : AppBar(
              title: title == null ? null : Text(title!),
              actions: actions,
              automaticallyImplyLeading: false,
              leading: showBack && Navigator.of(context).canPop()
                  ? IconButton(
                      tooltip: 'Regresar',
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: IconButton.styleFrom(backgroundColor: Colors.transparent, foregroundColor: context.inkColor),
                      icon: const Icon(AppIcons.back, size: 24),
                    )
                  : null,
            ),
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark, // fondo claro o cabecera rosa: iconos oscuros; fondo oscuro: claros
        child: SafeArea(top: !hasHero, bottom: false, child: scroll ? SingleChildScrollView(child: body) : body),
      ),
      bottomNavigationBar: bottomBar,
      floatingActionButton: floatingActionButton,
    );
  }
}
