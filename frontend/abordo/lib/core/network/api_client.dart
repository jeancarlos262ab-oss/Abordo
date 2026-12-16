import 'package:dio/dio.dart';

import '../config/app_config.dart';
import 'api_exception.dart';
import 'network_activity.dart';

typedef Json = Map<String, dynamic>;

/// Único punto de acceso HTTP de la app: agrega el token, traduce errores y decodifica JSON.
class ApiClient {
  ApiClient({
    required String? Function() getToken,
    required void Function() onUnauthorized,
    String Function()? getMode,
    Dio? dio,
  })  : _getToken = getToken,
        _onUnauthorized = onUnauthorized,
        _getMode = getMode,
        _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: '${AppConfig.apiUrl}/api',
                connectTimeout: AppConfig.connectTimeout,
                receiveTimeout: AppConfig.receiveTimeout,
                contentType: Headers.jsonContentType,
              ),
            ) {
    _dio.interceptors.add(NetworkActivity.interceptor);
  }

  final Dio _dio;
  final String? Function() _getToken;
  final void Function() _onUnauthorized;

  /// "demo" o "live": el servidor decide con qué dinero opera cada petición. Sin esto, siempre es demo.
  final String Function()? _getMode;

  Future<Json> get(String path, {Json? query}) => _send('GET', path, query: query);
  Future<Json> post(String path, {Object? body}) => _send('POST', path, body: body ?? <String, dynamic>{});
  Future<Json> put(String path, {Object? body}) => _send('PUT', path, body: body);
  Future<Json> patch(String path, {Object? body}) => _send('PATCH', path, body: body);
  Future<Json> delete(String path) => _send('DELETE', path);

  Future<Json> _send(String method, String path, {Object? body, Json? query}) async {
    try {
      final token = _getToken();
      final res = await _dio.request<Object?>(
        path,
        data: body,
        queryParameters: query,
        options: Options(method: method, headers: {
          if (token != null) 'Authorization': 'Bearer $token',
          if (_getMode != null) 'X-Abordo-Mode': _getMode(),
        }),
      );
      final data = res.data;
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw _translate(e);
    }
  }

  ApiException _translate(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    final error = data is Map ? data['error'] : null;

    if (status == 401 && _getToken() != null) _onUnauthorized();

    if (error is Map && error['message'] is String) {
      // Un 400 de validación trae el motivo concreto en `details` ("Ese PIN es muy fácil…"): es más útil que el genérico.
      final details = error['details'];
      final reason = details is List && details.isNotEmpty && details.first is Map ? (details.first as Map)['mensaje'] : null;
      final message = status == 400 && reason is String && reason.isNotEmpty ? reason : error['message'] as String;
      return ApiException(message, status: status, code: error['code'] as String?);
    }
    // Un 409 sin mensaje del servidor no dice qué chocó: no se asume que sea un usuario repetido.
    if (status == 409) return ApiException('Eso ya existe o está en uso. Revísalo e intenta de nuevo.', status: status, code: 'duplicate');
    return switch (e.type) {
      DioExceptionType.connectionError =>
        const ApiException('No hay conexión a internet. Revisa tu señal e intenta otra vez.'),
      DioExceptionType.connectionTimeout || DioExceptionType.sendTimeout || DioExceptionType.receiveTimeout =>
        const ApiException('El servidor tardó en responder. Intenta de nuevo en unos segundos.'),
      _ => ApiException('Algo salió mal. Intenta de nuevo.', status: status),
    };
  }
}
