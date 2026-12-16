import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/state/app_mode.dart';
import 'core/state/dark_background.dart';
import 'core/widgets/app_restart.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es_MX');
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await loadSavedDarkBackground(); // el fondo guardado (rosa o gris) ya está listo en la primera pantalla
  final mode = await loadSavedAppMode(); // el modo guardado ya está listo cuando sale la primera petición
  runApp(AppRestart(initialMode: mode, child: const AbordoApp()));
}
