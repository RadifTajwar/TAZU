import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../auth/token_storage.dart';
import '../config/env.dart';

/// Error returned by the TAZU API (`{"error": "..."}`).
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Thin wrapper over Dio that adds the bearer token and maps errors to [ApiException].
class ApiClient {
  ApiClient({required TokenStorage tokens, String? baseUrl, this.onUnauthorized})
    : _dio = Dio(
        BaseOptions(
          baseUrl: '${baseUrl ?? Env.apiBaseUrl}/api/v1',
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
          contentType: 'application/json',
        ),
      ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await tokens.read();
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;

  /// Called on any 401, e.g. to sign the user out.
  void Function()? onUnauthorized;

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) =>
      _send(() => _dio.get(path, queryParameters: query));

  Future<Map<String, dynamic>> post(String path, [Object? body]) => _send(() => _dio.post(path, data: body));

  Future<Map<String, dynamic>> put(String path, [Object? body]) => _send(() => _dio.put(path, data: body));

  /// Posts multipart/form-data (file uploads). Uploads get more time than JSON calls.
  Future<Map<String, dynamic>> postForm(String path, FormData form) => _send(
    () => _dio.post(
      path,
      data: form,
      options: Options(contentType: 'multipart/form-data', sendTimeout: const Duration(minutes: 2)),
    ),
  );

  /// Downloads raw bytes, e.g. a picture only the signed-in user may see.
  Future<Uint8List> getBytes(String path) async {
    try {
      final res = await _dio.get<List<int>>(path, options: Options(responseType: ResponseType.bytes));
      return Uint8List.fromList(res.data ?? const []);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401) onUnauthorized?.call();
      throw ApiException(e.message ?? 'Network error', statusCode: status);
    }
  }

  Future<Map<String, dynamic>> _send(Future<Response<dynamic>> Function() request) async {
    try {
      final res = await request();
      final data = res.data;
      return data is Map<String, dynamic> ? data : const {};
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401) onUnauthorized?.call();
      final body = e.response?.data;
      final message = body is Map && body['error'] is String ? body['error'] as String : (e.message ?? 'Network error');
      throw ApiException(message, statusCode: status);
    }
  }
}
