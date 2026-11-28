import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Cuenta las peticiones en curso. La UI lo usa para el indicador de carga de la esquina,
/// sin tocar el resto de la pantalla (como WhatsApp: "actualizando…").
class NetworkActivity {
  NetworkActivity._();

  static final ValueNotifier<int> pending = ValueNotifier<int>(0);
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

/// Ruedita discreta en la esquina superior derecha. No es un botón: no recibe toques.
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
  }

  @override
  void dispose() {
    NetworkActivity.pending.removeListener(_onChange);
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
    return Positioned(
      top: top + 6,
      right: 10,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: _show ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.rose),
          ),
        ),
      ),
    );
  }
}
