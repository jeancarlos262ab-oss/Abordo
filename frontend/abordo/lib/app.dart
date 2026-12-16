import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/network/network_activity.dart';
import 'core/state/dark_background.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/mode_fab.dart';
import 'core/widgets/scroll_edges.dart';
import 'core/widgets/state_views.dart';
import 'features/auth/domain/session.dart';
import 'features/auth/state/session_controller.dart';
import 'features/driver/ui/driver_home_page.dart';
import 'features/auth/ui/role_select_page.dart';
import 'features/home/ui/home_page.dart';
import 'features/owner/ui/owner_shell.dart';

class AbordoApp extends StatefulWidget {
  const AbordoApp({super.key});

  @override
  State<AbordoApp> createState() => _AbordoAppState();
}

class _AbordoAppState extends State<AbordoApp> {
  @override
  void initState() {
    super.initState();
    darkBackground.addListener(_repaintAll);
  }

  @override
  void dispose() {
    darkBackground.removeListener(_repaintAll);
    super.dispose();
  }

  /// Los colores de [AppColors] no pasan por el tema: se marca toda la app para redibujarla (sin perder el estado).
  void _repaintAll() {
    void visit(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) {
    // Modo oscuro de los ajustes: todo lo rosa pasa a gris.
    return ValueListenableBuilder<bool>(
      valueListenable: darkBackground,
      builder: (context, dark, _) => MaterialApp(
      title: 'Abordo',
      navigatorKey: appNavigatorKey,
      navigatorObservers: [modeFabObserver],
      debugShowCheckedModeBanner: false,
      // Scroll sin rebote y con degradado en los bordes, en toda la app.
      scrollBehavior: const AppScrollBehavior(),
      // Modo oscuro: fondo negro y gris para todo lo demás. La pantalla de la ciudad no cambia (ver [AuthGate]).
      theme: dark ? AppTheme.dark : AppTheme.light,
      themeMode: ThemeMode.light,
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX'), Locale('es')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // El tamaño de letra es exactamente el del sistema (sin forzar mínimo ni máximo).
      // Encima de todo: el indicador de carga y el botón fijo de modo (demo / dinero real), visible en todas las pantallas.
      builder: (context, child) => Stack(children: [child ?? const SizedBox.shrink(), const NetworkIndicator(), const ModeFab()]),
      home: const AuthGate(),
      ),
    );
  }
}

/// Decide la pantalla raíz según la sesión: sin sesión -> elegir rol; usuario -> ciudad con el bus;
/// chofer -> turno; dueño -> panel.
/// Cuando la sesión cambia (entrar, salir o vencerse) cierra cualquier pantalla abierta encima.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AsyncValue<Session?>>(sessionProvider, (prev, next) {
      final changed = (prev?.valueOrNull?.user.id) != (next.valueOrNull?.user.id);
      if (changed) Navigator.of(context).popUntil((r) => r.isFirst);
    });

    final home = ref.watch(sessionProvider).when(
          loading: () => const Scaffold(key: ValueKey('loading'), body: LoadingView()),
          error: (_, __) => const RoleSelectPage(key: ValueKey('roles')),
          data: (session) => switch (session?.user.role) {
            Role.owner => const OwnerShell(key: ValueKey('owner')),
            Role.driver => const DriverHomePage(key: ValueKey('driver')),
            Role.passenger => const _CityTheme(key: ValueKey('home'), child: HomePage()),
            null => const RoleSelectPage(key: ValueKey('roles')),
          },
        );

    // Cambio de pantalla raíz con el mismo deslizamiento que el resto de la app.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(animation),
        child: child,
      ),
      layoutBuilder: (current, previous) => Stack(children: [...previous, if (current != null) current]),
      child: home,
    );
  }
}

/// La pantalla de la ciudad conserva exactamente su aspecto de siempre (con el modo oscuro de antes: fondo gris);
/// el resto de la app usa el tema negro. Las pantallas que se abren desde aquí sí usan el tema de la app.
class _CityTheme extends StatelessWidget {
  const _CityTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: darkBackground,
        builder: (context, dark, _) => Theme(data: dark ? AppTheme.grayBackground : AppTheme.light, child: child),
      );
}
