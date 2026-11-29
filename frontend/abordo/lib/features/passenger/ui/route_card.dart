import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_dot.dart';
import '../../../core/widgets/route_map.dart';
import '../domain/passenger_models.dart';
import '../state/passenger_providers.dart';

/// Mapa con el camino por donde va la ruta que el pasajero está pagando.
class PassengerRouteCard extends ConsumerWidget {
  const PassengerRouteCard({super.key, required this.charge});
  final Charge charge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = charge.routePath;
    // La unidad en vivo: se consulta cada pocos segundos mientras esta pantalla está abierta.
    final code = charge.unitCode;
    final bus = code == null ? null : ref.watch(liveBusProvider(code)).valueOrNull;
    if (path == null && bus == null) return const SizedBox.shrink(); // sin recorrido ni unidad en vivo: no se muestra mapa de ejemplo
    final p = context.palette;
    final text = Theme.of(context).textTheme;
    final route = charge.route.isEmpty ? null : charge.route;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: bus == null ? 'Mapa del camino de la ruta ${charge.route}' : 'Mapa de la ruta ${charge.route} con tu unidad en vivo',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Dimens.rXl),
            child: DecoratedBox(
              decoration: BoxDecoration(border: Border.all(color: p.border), borderRadius: BorderRadius.circular(Dimens.rXl)),
              child: RouteMap(
                path: path,
                stops: charge.routeStops,
                height: 300,
                caption: route,
                buses: bus == null ? const [] : [bus],
              ),
            ),
          ),
        ),
        if (code != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              if (bus != null) const PulseDot(size: 7, color: AppColors.success) else Icon(Icons.location_searching, size: 16, color: p.muted),
              SizedBox(width: bus != null ? 2 : 8),
              Expanded(
                child: Text(
                  bus != null ? 'Tu unidad en vivo. Toca el botón del bus para seguirla.' : 'Esta unidad no está compartiendo su ubicación ahora.',
                  style: text.bodySmall?.copyWith(color: p.muted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
