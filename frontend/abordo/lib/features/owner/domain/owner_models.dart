import '../../../core/utils/live_bus.dart';

/// Resultado de la verificación automática con pey. Hasta que sea `verified` el dueño no puede dar de alta
/// unidades ni cobrar.
class OwnerVerification {
  const OwnerVerification({required this.status, this.message});

  factory OwnerVerification.fromJson(Map<String, dynamic>? j) =>
      OwnerVerification(status: (j?['status'] as String?) ?? 'incomplete', message: j?['message'] as String?);

  /// `incomplete` (faltan datos), `pending` (verificando o pey no respondió), `rejected` (hay algo que corregir) o `verified`.
  final String status;

  /// Qué le pasa a la cuenta y qué hacer, en palabras sencillas (viene del servidor).
  final String? message;

  bool get verified => status == 'verified';
  bool get rejected => status == 'rejected';
  bool get suspended => status == 'suspended';
}

/// Resultado de comprobar si la llave de pey ya puede cobrar con CoDi (pey no tiene un estado que consultar: el servidor lo prueba).
class CodiCheck {
  const CodiCheck({required this.status, required this.message});

  factory CodiCheck.fromJson(Map<String, dynamic> j) =>
      CodiCheck(status: (j['status'] as String?) ?? 'unknown', message: (j['message'] as String?) ?? 'No pudimos comprobarlo. Intenta de nuevo.');

  /// `ready`, `codi_not_enabled`, `no_bank_account`, `invalid_credentials`, `no_key`, `demo` o `unknown` (pey no respondió).
  final String status;

  /// Qué pasa y qué hacer, en palabras sencillas (viene del servidor).
  final String message;

  bool get ready => status == 'ready';

  /// Solo `unknown` y `demo` no son un problema de la cuenta del dueño: no se pintan como error.
  bool get neutral => status == 'unknown' || status == 'demo';
}

class OwnerSettings {
  const OwnerSettings({
    required this.businessName,
    required this.clabe,
    required this.peyConfigured,
    required this.peyKeyHint,
    required this.verification,
    this.assignmentMode = 'driver_choice',
  });

  factory OwnerSettings.fromJson(Map<String, dynamic> j) => OwnerSettings(
        businessName: j['businessName'] as String,
        clabe: j['clabe'] as String,
        peyConfigured: j['peyConfigured'] as bool,
        peyKeyHint: j['peyKeyHint'] as String,
        verification: OwnerVerification.fromJson(j['verification'] as Map<String, dynamic>?),
        assignmentMode: (j['assignmentMode'] as String?) ?? 'driver_choice',
      );

  final String businessName;
  final String clabe;
  final bool peyConfigured;
  final String peyKeyHint;
  final OwnerVerification verification;

  /// Quién escoge la unidad del turno: `driver_choice` (cada chofer la escoge) u `owner_assigns` (el dueño se la asigna).
  final String assignmentMode;
  bool get ownerAssigns => assignmentMode == 'owner_assigns';

  /// Pasos pendientes para poder cobrar, en palabras sencillas.
  List<String> get missing => [if (clabe.isEmpty) 'Tu cuenta CLABE', if (!peyConfigured) 'Tus llaves de pey'];
  /// Puede cobrar solo cuando pey verificó sus datos (no basta con haberlos escrito).
  bool get ready => missing.isEmpty && verification.verified;
}

class OwnerUnit {
  const OwnerUnit({
    required this.id,
    required this.code,
    required this.label,
    required this.route,
    this.routeId,
    required this.fareCents,
    required this.active,
    required this.qrContent,
    this.assignedDriver,
  });

  factory OwnerUnit.fromJson(Map<String, dynamic> j) => OwnerUnit(
        id: j['id'] as int,
        code: j['code'] as String,
        label: j['label'] as String,
        route: j['route'] as String,
        routeId: j['routeId'] as int?,
        fareCents: j['fareCents'] as int,
        active: j['active'] as bool,
        qrContent: j['qrContent'] as String,
        assignedDriver: j['assignedDriver'] == null ? null : AssignedDriver.fromJson(j['assignedDriver'] as Map<String, dynamic>),
      );

  final int id;
  final String code;
  final String label;
  final String route;

  /// Ruta del mapa a la que está ligada (null si la ruta se escribió a mano).
  final int? routeId;
  final int fareCents;
  final bool active;
  final String qrContent;

  /// Chofer al que el dueño le asignó esta unidad (null: sin chofer asignado).
  final AssignedDriver? assignedDriver;

  /// "123456" -> "123 456", más fácil de leer y de teclear.
  String get spacedCode => code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;
}

/// Chofer que tiene asignada una unidad (lo que una unidad muestra de su chofer).
class AssignedDriver {
  const AssignedDriver({required this.id, required this.name});

  factory AssignedDriver.fromJson(Map<String, dynamic> j) => AssignedDriver(id: j['id'] as int, name: j['name'] as String);

  final int id;
  final String name;
}

/// Unidad asignada a un chofer, con su ruta y pasaje (lo que un chofer muestra de su unidad).
class AssignedUnit {
  const AssignedUnit({required this.id, required this.label, required this.route, required this.fareCents});

  factory AssignedUnit.fromJson(Map<String, dynamic> j) =>
      AssignedUnit(id: j['id'] as int, label: j['label'] as String, route: j['route'] as String, fareCents: j['fareCents'] as int);

  final int id;
  final String label;
  final String route;
  final int fareCents;
}

class DriverItem {
  const DriverItem({required this.id, required this.name, required this.login, required this.active, this.assignedUnit});

  factory DriverItem.fromJson(Map<String, dynamic> j) => DriverItem(
        id: j['id'] as int,
        name: j['name'] as String,
        login: j['login'] as String,
        active: j['active'] as bool,
        assignedUnit: j['assignedUnit'] == null ? null : AssignedUnit.fromJson(j['assignedUnit'] as Map<String, dynamic>),
      );

  final int id;
  final String name;
  final String login;
  final bool active;

  /// Unidad que el dueño le asignó (null: ninguna).
  final AssignedUnit? assignedUnit;
}

/// Un chofer con turno abierto (ya está manejando y cobrando) y lo que lleva en ese turno.
class LiveShift {
  const LiveShift({
    required this.shiftId,
    required this.startedAt,
    required this.unitId,
    required this.unitLabel,
    required this.route,
    required this.driverId,
    required this.driverName,
    required this.count,
    required this.amountCents,
    this.lastPaidAt,
    this.routeId,
    this.bus,
  });

  factory LiveShift.fromJson(Map<String, dynamic> j) {
    final unit = j['unit'] as Map<String, dynamic>;
    final driver = j['driver'] as Map<String, dynamic>;
    final pos = j['position'] as Map<String, dynamic>?;
    return LiveShift(
      shiftId: j['shiftId'] as int,
      startedAt: j['startedAt'] as String,
      unitId: unit['id'] as int,
      unitLabel: unit['label'] as String,
      route: unit['route'] as String,
      driverId: driver['id'] as int,
      driverName: driver['name'] as String,
      count: j['count'] as int,
      amountCents: j['amountCents'] as int,
      lastPaidAt: j['lastPaidAt'] as String?,
      routeId: unit['routeId'] as int?,
      bus: pos == null
          ? null
          : LiveBus.fromOwner(unitId: unit['id'] as int, label: unit['label'] as String, routeId: unit['routeId'] as int?, pos: pos),
    );
  }

  final int shiftId;
  final String startedAt;
  final int unitId;
  final String unitLabel;
  final String route;
  final int driverId;
  final String driverName;
  final int count;
  final int amountCents;
  final String? lastPaidAt;
  final int? routeId;

  /// Dónde va (null si el teléfono del chofer aún no manda ubicación).
  final LiveBus? bus;

  bool get offRoute => bus?.offRoute ?? false;
  bool get noSignal => bus?.stale ?? false;
}

/// Quién está en turno ahora mismo. Se consulta cada pocos segundos.
class LiveBoard {
  const LiveBoard(this.shifts);

  factory LiveBoard.fromJson(Map<String, dynamic> j) =>
      LiveBoard([for (final s in j['shifts'] as List) LiveShift.fromJson(s as Map<String, dynamic>)]);

  static const empty = LiveBoard([]);

  final List<LiveShift> shifts;

  LiveShift? byUnit(int unitId) {
    for (final s in shifts) {
      if (s.unitId == unitId) return s;
    }
    return null;
  }

  LiveShift? byDriver(int driverId) {
    for (final s in shifts) {
      if (s.driverId == driverId) return s;
    }
    return null;
  }

  /// Buses con ubicación, para dibujarlos en el mapa.
  List<LiveBus> get buses => [for (final s in shifts) if (s.bus != null) s.bus!];

  int get count => shifts.fold(0, (n, s) => n + s.count);
  int get amountCents => shifts.fold(0, (n, s) => n + s.amountCents);
}

class Ranked {
  const Ranked({required this.name, required this.totalCents, required this.count});

  factory Ranked.fromJson(Map<String, dynamic> j) =>
      Ranked(name: j['name'] as String, totalCents: j['totalCents'] as int, count: j['count'] as int);

  final String name;
  final int totalCents;
  final int count;
}

class DaySummary {
  const DaySummary({required this.date, required this.totalCents, required this.count, required this.hourly, required this.byDriver, required this.byUnit});

  factory DaySummary.fromJson(Map<String, dynamic> j) => DaySummary(
        date: j['date'] as String,
        totalCents: j['totalCents'] as int,
        count: j['count'] as int,
        hourly: [for (final h in j['hourly'] as List) (h as Map<String, dynamic>)['totalCents'] as int],
        byDriver: [for (final r in j['byDriver'] as List) Ranked.fromJson(r as Map<String, dynamic>)],
        byUnit: [for (final r in j['byUnit'] as List) Ranked.fromJson(r as Map<String, dynamic>)],
      );

  final String date;
  final int totalCents;
  final int count;
  final List<int> hourly; // 24 valores, uno por hora (hora de México)
  final List<Ranked> byDriver;
  final List<Ranked> byUnit;

  /// Acumulado hora por hora, para la gráfica de línea.
  List<double> get cumulative {
    var acc = 0;
    return [for (final v in hourly) (acc += v).toDouble()];
  }
}

class HistoryItem {
  const HistoryItem({required this.id, required this.amountCents, required this.paidAt, required this.unitLabel, required this.driverName});

  factory HistoryItem.fromJson(Map<String, dynamic> j) => HistoryItem(
        id: j['id'] as String,
        amountCents: j['amountCents'] as int,
        paidAt: j['paidAt'] as String,
        unitLabel: j['unitLabel'] as String,
        driverName: j['driverName'] as String,
      );

  final String id;
  final int amountCents;
  final String paidAt;
  final String unitLabel;
  final String driverName;
}

class History {
  const History({required this.total, required this.items, this.hasMore = false});

  factory History.fromJson(Map<String, dynamic> j) => History(
        total: j['total'] as int,
        hasMore: (j['hasMore'] as bool?) ?? false,
        items: [for (final i in j['items'] as List) HistoryItem.fromJson(i as Map<String, dynamic>)],
      );

  final int total;
  final bool hasMore;
  final List<HistoryItem> items;
}
