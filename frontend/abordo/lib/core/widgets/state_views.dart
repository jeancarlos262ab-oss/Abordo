import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/api_exception.dart';
import '../theme/app_colors.dart';

import '../theme/app_theme.dart';
import '../theme/app_tones.dart';
import 'ajolote_pattern.dart';
import 'app_button.dart';
import 'shine.dart';
import '../theme/app_icons.dart';

/// Carga: un girador en el centro. Anuncia [message] a los lectores de pantalla.
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message = 'Cargando…'});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: message,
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

/// Pantalla de mensaje con un icono grande, sin contenedor (vacío, error, aviso).
class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.icon, required this.message, this.actionLabel, this.onAction, this.shine = false, this.face});
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Brillo en el botón: para acciones de primera vez ("Agrega la primera unidad"), no para "Reintentar".
  final bool shine;

  /// Pantalla vacía: en lugar del [icon] se dibuja la cara triste del ajolote de este rol.
  final AjoloteVariant? face;

  @override
  Widget build(BuildContext context) {
    // Siempre centrado en vertical. Con alto acotado (pantalla completa, pestaña) el Center ocupa todo el espacio; dentro de un
    // scroll el alto no tiene límite y Center se encogería al contenido, así que se le da media pantalla para centrarse.
    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.hasBoundedHeight ? 0 : MediaQuery.sizeOf(context).height * .5),
        child: _centered(context),
      ),
    );
  }

  Widget _centered(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Solo el icono, sin círculo: un tono de tinta parecido al fondo pero que no se pierde
            // (≈3:1 de contraste en el tema claro y el gris, ≈4:1 en el oscuro).
            if (face != null)
              AjoloteFace(variant: face!)
            else
              ExcludeSemantics(child: Icon(icon, size: 56, color: context.inkAt(context.isDarkTheme ? .42 : .55))),
            const SizedBox(height: 20),
            Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5)),
            if (onAction != null) ...[
              const SizedBox(height: 26),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: shine
                    ? ShineSweep(child: AppButton(label: actionLabel ?? 'Reintentar', icon: AppIcons.refresh, onPressed: onAction))
                    : AppButton(label: actionLabel ?? 'Reintentar', icon: AppIcons.refresh, onPressed: onAction),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Convierte un AsyncValue en carga / error con "Reintentar" / contenido.
/// Mantiene el dato anterior visible mientras se refresca (sin parpadeos).
class AsyncValueView<T> extends StatelessWidget {
  const AsyncValueView({super.key, required this.value, required this.data, this.onRetry});
  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => value.when(
        skipLoadingOnReload: true,
        data: data,
        loading: () => const LoadingView(),
        error: (e, _) => MessageView(icon: AppIcons.wifiSlash, message: friendlyError(e), onAction: onRetry),
      );
}
