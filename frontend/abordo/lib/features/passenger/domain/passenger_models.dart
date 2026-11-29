import '../../../core/utils/route_info.dart' show RouteStop;
import '../../../core/utils/route_path.dart';

class UnitInfo {
  const UnitInfo({required this.code, required this.label, required this.route, required this.fareCents, required this.acceptsPayments, this.inService = true, this.payeeName});

  factory UnitInfo.fromJson(Map<String, dynamic> j) => UnitInfo(
        code: j['code'] as String,
        label: j['label'] as String,
        route: j['route'] as String,
        fareCents: j['fareCents'] as int,
        acceptsPayments: j['acceptsPayments'] as bool,
        inService: j['inService'] as bool? ?? true,
        payeeName: j['payeeName'] as String?,
      );

  final String code;
  final String label;
  final String route;
  final int fareCents;
  final bool acceptsPayments;

  /// Hay un chofer con turno abierto en la unidad. Sin él no se puede pagar el pasaje.
  final bool inService;

  /// Titular que confirmó pey: a nombre de quién se cobra. Sirve para que el pasajero note una unidad que no es de la ruta.
  final String? payeeName;
}

enum ChargeStatus {
  pending,
  paid,
  failed,
  expired;

  static ChargeStatus parse(String s) => ChargeStatus.values.firstWhere((v) => v.name == s, orElse: () => ChargeStatus.pending);
}

class Charge {
  const Charge({
    required this.id,
    required this.status,
    required this.amountCents,
    required this.unitLabel,
    required this.route,
    required this.expiresAt,
    this.unitCode,
    this.qrPayload,
    this.paymentLink,
    this.routePath,
    this.routeStops = const [],
    this.paidAt,
    this.tripFinishedAt,
    this.tripEndReason,
  });

  factory Charge.fromJson(Map<String, dynamic> j) => Charge(
        id: j['id'] as String,
        status: ChargeStatus.parse(j['status'] as String),
        amountCents: j['amountCents'] as int,
        unitLabel: (j['unitLabel'] as String?) ?? '',
        route: (j['route'] as String?) ?? '',
        expiresAt: DateTime.parse(j['expiresAt'] as String),
        unitCode: j['unitCode'] as String?,
        qrPayload: j['qrPayload'] as String?,
        paymentLink: j['paymentLink'] as String?,
        routePath: RoutePath.fromJson(j['routePath']),
        paidAt: j['paidAt'] as String?,
        tripFinishedAt: j['tripFinishedAt'] as String?,
        tripEndReason: j['tripEndReason'] as String?,
        routeStops: [
          for (final e in (j['stops'] as List? ?? const []))
            if (e is Map<String, dynamic>) RouteStop.fromJson(e),
        ],
      );

  final String id;
  final ChargeStatus status;
  final int amountCents;
  final String unitLabel;
  final String route;
  final DateTime expiresAt;

  /// Código público de la unidad (el del QR): sirve para verla en el mapa en vivo.
  final String? unitCode;
  final String? qrPayload;
  final String? paymentLink;

  /// Trazo de la ruta (si el servidor lo manda); si no, no se muestra mapa.
  final RoutePath? routePath;

  /// Inicio, paradas y fin que marcó el dueño (si el servidor los manda como `stops`).
  final List<RouteStop> routeStops;

  /// Fecha ISO (UTC) en que se confirmó el pago.
  final String? paidAt;

  /// Fecha ISO (UTC) en que el pasajero marcó el viaje como finalizado. Null con pago confirmado = viaje en curso.
  final String? tripFinishedAt;

  /// Por qué terminó el viaje: 'driver_shift_ended' = el chofer cerró su turno; null = lo finalizó el pasajero.
  final String? tripEndReason;

  bool get isFinal => status != ChargeStatus.pending;

  /// Pagado y todavía sin finalizar: el pasajero puede ver el estado del viaje.
  bool get tripActive => status == ChargeStatus.paid && tripFinishedAt == null;
  bool get tripFinished => status == ChargeStatus.paid && tripFinishedAt != null;

  /// El viaje se cerró porque el chofer terminó su turno (no porque el pasajero lo marcara).
  bool get endedByDriver => tripFinished && tripEndReason == 'driver_shift_ended';
}


/// Cuenta que el pasajero vinculó para pagar: el celular registrado en su banco para CoDi.
class LinkedAccount {
  const LinkedAccount({required this.holder, required this.phone, required this.bank});

  factory LinkedAccount.fromJson(Map<String, dynamic> j) => LinkedAccount(
        holder: (j['holder'] as String?) ?? '',
        phone: (j['phone'] as String?) ?? '',
        bank: (j['bank'] as String?) ?? '',
      );

  final String holder;

  /// Celular a 10 dígitos (el servidor puede mandarlo enmascarado: `••••••1234`).
  final String phone;
  final String bank;

  String get phoneHint => phone.length >= 4 ? '••••••${phone.substring(phone.length - 4)}' : phone;
}

/// Perfil del pasajero con sesión.
class PassengerProfile {
  const PassengerProfile({required this.name, required this.login, this.account});

  factory PassengerProfile.fromJson(Map<String, dynamic> j) => PassengerProfile(
        name: j['name'] as String,
        login: j['login'] as String,
        account: j['account'] == null ? null : LinkedAccount.fromJson(j['account'] as Map<String, dynamic>),
      );

  final String name;
  final String login;
  final LinkedAccount? account;

  bool get linked => account != null;
}

/// Un pago del historial del pasajero.
class PaymentItem {
  const PaymentItem({required this.id, required this.status, required this.amountCents, required this.unitLabel, required this.route, required this.createdAt, this.tripStatus, this.tripEndReason});

  factory PaymentItem.fromJson(Map<String, dynamic> j) => PaymentItem(
        id: j['id'] as String,
        status: ChargeStatus.parse(j['status'] as String),
        amountCents: j['amountCents'] as int,
        unitLabel: (j['unitLabel'] as String?) ?? '',
        route: (j['route'] as String?) ?? '',
        createdAt: j['createdAt'] as String,
        tripStatus: j['tripStatus'] as String?,
        tripEndReason: j['tripEndReason'] as String?,
      );

  final String id;
  final ChargeStatus status;
  final int amountCents;
  final String unitLabel;
  final String route;

  /// Fecha ISO en UTC.
  final String createdAt;

  /// 'active' (viaje en curso), 'finished' o null (no se pagó).
  final String? tripStatus;

  /// 'driver_shift_ended' si el chofer cerró su turno con el viaje en curso.
  final String? tripEndReason;

  bool get tripActive => tripStatus == 'active';
  bool get endedByDriver => tripStatus == 'finished' && tripEndReason == 'driver_shift_ended';
}

/// Historial: los pagos más recientes y el total gastado en lo que va del mes.
class PaymentHistory {
  const PaymentHistory({required this.items, required this.monthCents});

  factory PaymentHistory.fromJson(Map<String, dynamic> j) => PaymentHistory(
        items: [for (final e in (j['payments'] as List? ?? const [])) PaymentItem.fromJson(e as Map<String, dynamic>)],
        monthCents: (j['monthCents'] as int?) ?? 0,
      );

  final List<PaymentItem> items;
  final int monthCents;
}
