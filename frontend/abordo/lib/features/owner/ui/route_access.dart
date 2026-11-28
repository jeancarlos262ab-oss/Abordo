import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/utils/route_info.dart';
import '../../../core/widgets/dialogs.dart';
import '../domain/owner_models.dart';
import '../state/owner_providers.dart';
import 'route_editor_page.dart';

/// Abre el editor de rutas **solo si la cuenta de cobro ya está verificada**. Si no, avisa desde el principio
/// (y ofrece ir a Ajustes) en lugar de dejar que la persona trace todo y se entere al guardar.
///
/// Devuelve la ruta guardada, o null si no se abrió o se cerró sin guardar.
Future<RouteInfo?> openRouteEditor(BuildContext context, WidgetRef ref, {RouteInfo? route}) async {
  final OwnerSettings settings;
  try {
    final cached = ref.read(settingsProvider).valueOrNull;
    if (cached != null && cached.ready) {
      settings = cached;
    } else {
      // Los datos en caché pueden estar viejos (quizá ya se verificó): antes de bloquear se pide el estado actual.
      ref.invalidate(settingsProvider);
      settings = await ref.read(settingsProvider.future);
    }
  } catch (e) {
    if (context.mounted) showMessage(context, friendlyError(e), error: true);
    return null;
  }
  if (!context.mounted) return null;

  if (!settings.ready) {
    await _explainAndOffer(context, ref, settings);
    return null;
  }
  return Navigator.of(context).push<RouteInfo?>(RouteEditorPage.open(route: route));
}

Future<void> _explainAndOffer(BuildContext context, WidgetRef ref, OwnerSettings settings) async {
  final missing = settings.missing;
  final message = settings.verification.message ??
      (missing.isNotEmpty
          ? 'Te falta: ${missing.join(' y ')}. Complétalo en Ajustes para poder trazar rutas.'
          : 'Estamos verificando tus datos con pey. Cuando termine podrás trazar tus rutas.');
  final goSettings = await confirm(
    context,
    title: 'Primero verifica tu cuenta de cobro',
    message: message,
    confirmLabel: 'Ir a Ajustes',
    cancelLabel: 'Ahora no',
    icon: AppIcons.warning,
  );
  if (!goSettings || !context.mounted) return;
  // Se toman antes de cerrar pantallas (si esto se abrió desde una hoja, al cerrarla su `ref` deja de servir).
  final tab = ref.read(ownerTabRequestProvider.notifier);
  Navigator.of(context).popUntil((r) => r.isFirst);
  tab.state = _settingsTab;
}

const _settingsTab = 3;
