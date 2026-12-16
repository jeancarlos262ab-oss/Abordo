import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/app_button.dart';
import '../state/session_controller.dart';

/// Pregunta antes de cerrar sesión y la cierra. Compartida por chofer y dueño.
Future<void> confirmLogout(BuildContext context, WidgetRef ref) async {
  final ok = await confirm(
    context,
    title: '¿Salir de tu cuenta?',
    message: 'Tendrás que volver a escribir tu usuario.',
    confirmLabel: 'Sí, salir',
    icon: AppIcons.signOut,
  );
  if (ok) await ref.read(sessionProvider.notifier).logout();
}

/// Botón "Cerrar sesión" al final de los ajustes de pasajero, dueño y chofer: aparte de las filas, para no tocarlo sin querer.
class LogoutRow extends ConsumerWidget {
  const LogoutRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: AppButton(
        label: 'Cerrar sesión',
        icon: AppIcons.signOut,
        kind: ButtonKind.secondary,
        onPressed: () => confirmLogout(context, ref),
      ),
    );
  }
}
