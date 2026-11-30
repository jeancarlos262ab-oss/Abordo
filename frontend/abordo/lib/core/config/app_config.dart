/// Configuración en tiempo de compilación. Por defecto apunta al backend en AWS (API Gateway + Lambda); para otro
/// stage (por ejemplo producción), SIN `/api` al final:
///   `flutter run --dart-define=API_URL=https://otro-id.execute-api.us-east-2.amazonaws.com`
abstract final class AppConfig {
  static const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'https://o121hn7j39.execute-api.us-east-2.amazonaws.com');

  /// Lambda tarda un par de segundos en la primera petición tras un rato sin uso (arranque en frío) y API Gateway corta a
  /// los 30 s; con timeouts muy cortos la app mostraría un falso "sin internet". Sin señal el error es inmediato.
  static const connectTimeout = Duration(seconds: 15);
  static const receiveTimeout = Duration(seconds: 35);

  /// Zona horaria de operación: México (CDMX) no usa horario de verano, UTC−6 fijo.
  static const mxUtcOffsetHours = -6;

  /// Cada cuánto se consulta el estado de un pago, los pagos del chofer y el panel del dueño.
  static const payStatusPoll = Duration(seconds: 2);
  static const driverPaymentsPoll = Duration(seconds: 3);
  static const ownerPanelPoll = Duration(seconds: 10);

  /// Panel "en vivo" del dueño: qué choferes están manejando y cuánto llevan cobrado.
  static const ownerLivePoll = Duration(seconds: 4);

  /// Cada cuánto el teléfono del chofer reporta su posición, y cada cuánto el pasajero consulta dónde va su unidad.
  static const driverGpsEvery = Duration(seconds: 4);
  static const passengerLivePoll = Duration(seconds: 4);

  /// Largo del código público de cada unidad (el que va en el QR fijo).
  static const unitCodeMin = 4;
  static const unitCodeMax = 8;
}
