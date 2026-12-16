import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/money.dart';
import '../../../core/widgets/dialogs.dart';
import '../domain/owner_models.dart';
import 'live_labels.dart';
import 'owner_widgets.dart';

/// Hoja con lo que lleva un turno abierto: quién maneja, en qué unidad y ruta, lo cobrado y cuándo fue el último cobro.
/// Es lo que antes iba en la tarjeta; ahora se abre desde "Ver detalles" del menú de la unidad o del chofer.
Future<void> openShiftDetails(BuildContext context, LiveShift shift) => showFormSheet<void>(
      context,
      title: 'Detalles del turno',
      builder: (_) => _ShiftDetails(shift: shift),
    );

class _ShiftDetails extends StatelessWidget {
  const _ShiftDetails({required this.shift});
  final LiveShift shift;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.palette.muted;
    final status = shift.offRoute ? 'Fuera de ruta' : (shift.noSignal ? 'Sin señal de GPS' : 'En ruta');

    Widget row(String label, String value, {bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 4, child: Text(label, style: text.bodyMedium?.copyWith(color: muted))),
              Expanded(flex: 6, child: Text(value, textAlign: TextAlign.end, style: big ? tabular(text.titleLarge) : text.titleMedium)),
            ],
          ),
        );

    final rows = [
      row('Estado', status),
      row('Unidad', shift.unitLabel),
      row('Chofer', shift.driverName),
      row('Ruta', shift.route),
      row('Cobrado en el turno', Money.format(shift.amountCents), big: true),
      row('Pasajeros', '${shift.count}'),
      row('Turno iniciado', AppDates.dayTime(shift.startedAt)),
      row('Último cobro', shift.lastPaidAt == null ? 'Aún no hay cobros' : liveAgo(shift.lastPaidAt!)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const OwnerDivider(),
          rows[i],
        ],
        const SizedBox(height: 8),
      ],
    );
  }
}
