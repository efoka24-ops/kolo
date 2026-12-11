import 'package:dio/dio.dart';

/// Erreur au format du contrat (`{code, message, field?}`), message déjà localisé par le serveur.
class ApiError implements Exception {
  ApiError(this.status, this.code, this.message, {this.field});
  final int status;
  final String code;
  final String message;
  final String? field;

  bool get isNetwork => status == 0;

  @override
  String toString() => 'ApiError($status, $code): $message';
}

/// Client de l'API Kolo (contracts/api-mobile.openapi.yaml).
class ApiClient {
  ApiClient({required String baseUrl, this.locale = 'fr', Dio? dio, this.token})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 40),
              contentType: 'application/json',
              responseType: ResponseType.json,
              validateStatus: (_) => true,
            ));

  final Dio _dio;
  String locale;
  String? token;

  Future<Map<String, dynamic>> get(String path, {Map<String, Object?>? query}) =>
      _send(() => _dio.get(path, queryParameters: query, options: _options()));

  Future<Map<String, dynamic>> post(String path, Object? body) =>
      _send(() => _dio.post(path, data: body, options: _options()));

  Options _options() => Options(headers: {
        'Accept': 'application/json',
        'Accept-Language': locale,
        if (token != null) 'Authorization': 'Bearer $token',
      });

  Future<Map<String, dynamic>> _send(Future<Response<dynamic>> Function() call) async {
    final Response<dynamic> r;
    try {
      r = await call();
    } on DioException catch (e) {
      throw ApiError(0, 'network', locale == 'en' ? 'No connection. Your data is safe on the phone.' : 'Pas de connexion. Tes données restent sur le téléphone.',
          field: e.type.name);
    }
    final data = r.data is Map ? (r.data as Map).cast<String, dynamic>() : <String, dynamic>{};
    final status = r.statusCode ?? 0;
    if (status >= 200 && status < 300) return data;
    throw ApiError(status, (data['code'] ?? 'http_$status') as String, (data['message'] ?? 'Erreur $status') as String,
        field: data['field'] as String?);
  }
}
