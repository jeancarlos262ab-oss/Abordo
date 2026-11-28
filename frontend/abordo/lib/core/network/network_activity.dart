import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/big_loader.dart';

/// Cuenta las peticiones en curso. La UI lo usa para el indicador de carga de la esquina,
/// sin tocar el resto de la pantalla (como WhatsApp: "actualizando…").
class NetworkActivity {
  NetworkActivity._();

  static final ValueNotifier<int> pending = ValueNotifier<int>(0);
  /// Cuántos giradores de mapa hay en pantalla: con alguno visible el indicador global se oculta.
  static final ValueNotifier<int> mapLoaders = ValueNotifier<int>(0);

  static void mapLoaderChange(int delta) {
    scheduleMicrotask(() => mapLoaders.value = (mapLoaders.value + delta).clamp(0, 99));
  }

  static const _silentKey = #abordoSilentNet;

  /// Ejecuta [fn] sin que sus peticiones cuenten para el indicador (sondeos periódicos en segundo plano).
  static Future<T> silent<T>(Future<T> Function() fn) =>
      runZoned(fn, zoneValues: {_silentKey: true});

  static bool get _isSilent => Zone.current[_silentKey] == true;

  static void _change(int delta) {
    // Se difiere para no notificar en medio de un build.
    scheduleMicrotask(() => pending.value = (pending.value + delta).clamp(0, 999));
  }

  static final Interceptor interceptor = InterceptorsWrapper(
    onRequest: (o, h) {
      if (!_isSilent) {
        o.extra['counted'] = true;
        _change(1);
      }
      h.next(o);
    },
    onResponse: (r, h) {
      if (r.requestOptions.extra['counted'] == true) _change(-1);
      h.next(r);
    },
    onError: (e, h) {
      if (e.requestOptions.extra['counted'] == true) _change(-1);
      h.next(e);
    },
  );
}

/// Girador grande (el mismo de los mapas) en la esquina superior derecha. No es un botón: no recibe toques.
/// Aparece tras una breve espera para no parpadear con respuestas rápidas.
class NetworkIndicator extends StatefulWidget {
  const NetworkIndicator({super.key});

  @override
  State<NetworkIndicator> createState() => _NetworkIndicatorState();
}

class _NetworkIndicatorState extends State<NetworkIndicator> {
  Timer? _delay;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    NetworkActivity.pending.addListener(_onChange);
    NetworkActivity.mapLoaders.addListener(_rebuild);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    NetworkActivity.pending.removeListener(_onChange);
    NetworkActivity.mapLoaders.removeListener(_rebuild);
    _delay?.cancel();
    super.dispose();
  }

  void _onChange() {
    final busy = NetworkActivity.pending.value > 0;
    if (busy && !_show) {
      _delay ??= Timer(const Duration(milliseconds: 350), () {
        _delay = null;
        if (mounted && NetworkActivity.pending.value > 0) setState(() => _show = true);
      });
    } else if (!busy) {
      _delay?.cancel();
      _delay = null;
      if (_show) setState(() => _show = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    // Misma posición que el girador de los mapas; si un mapa ya muestra el suyo, este no se dibuja.
    final visible = _show && NetworkActivity.mapLoaders.value == 0;
    return Positioned(
      top: top + 14,
      right: 8,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: const BigLoader(),
        ),
      ),
    );
  }
}
