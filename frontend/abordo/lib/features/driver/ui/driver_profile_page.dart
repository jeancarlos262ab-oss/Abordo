import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/dark_mode_row.dart';
import '../../../core/widgets/ajolote_pattern.dart';
import '../../../core/widgets/settings_page.dart';
import '../../../core/widgets/settings_row.dart';
import '../../auth/state/session_controller.dart';
import '../../auth/ui/logout_button.dart';
import '../../auth/ui/profile_header.dart';
import '../state/driver_providers.dart';

/// Perfil del chofer: una lista simple con su turno de hoy, el modo oscuro y la salida de la cuenta.
class DriverProfilePage extends ConsumerWidget {
  const DriverProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull?.user;
    final shift = ref.watch(shiftProvider).valueOrNull;
    final active = shift?.isActive ?? false;

    final String shiftLine;
    if (shift == null) {
      shiftLine = 'Cargando…';
    } else {
      final pasajeros = shift.count == 1 ? 'pasajero' : 'pasajeros';
      shiftLine = 'Cobrado hoy ${Money.format(shift.amountCents)} con ${shift.count} $pasajeros';
    }

    return Scaffold(
      body: SettingsPage(
        variant: AjoloteVariant.chofer,
        header: user == null
            ? null
            : ProfileHeader(
                title: 'Mi perfil',
                name: user.name,
                login: user.login,
                roleLabel: 'Chofer',
                variant: AjoloteVariant.chofer,
              ),
        children: [
          SettingsRow(icon: AppIcons.bus, title: active ? 'En turno' : 'Sin turno', subtitle: shiftLine),
          const DarkModeRow(),
          const LogoutRow(),
        ],
      ),
    );
  }
}
