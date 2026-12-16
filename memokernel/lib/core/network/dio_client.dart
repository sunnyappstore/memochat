import 'dart:io';
import 'package:dio/dio.dart';
import '../storage/token_storage.dart';
import '../utils/json_parsers.dart';
import 'api_endpoints.dart';
import 'api_exceptions.dart';
import 'network_info.dart';

/// Centralized Dio HTTP client with:
/// - Offline connectivity pre-check
/// - Automatic Bearer JWT injection
/// - Full try/catch exception normalization into typed [ApiException]s
class DioClient {
  final Dio _dio;
  final NetworkInfo _networkInfo;
  final TokenStorage _tokenStorage;

  DioClient({
    required NetworkInfo networkInfo,
    required TokenStorage tokenStorage,
    Dio? dio,
  })  : _networkInfo = networkInfo,
        _tokenStorage = tokenStorage,
        _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: ApiEndpoints.baseUrl,
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 90),
                sendTimeout: const Duration(seconds: 60),
                headers: const {
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            final token = await _tokenStorage.getToken();
            if (token != null && token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer $token';
            }
          } catch (_) {
            // proceed without auth header
          }
          handler.next(options);
        },
      ),
    );
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    return _execute(() => _dio.get<dynamic>(path, queryParameters: queryParameters));
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
  }) async {
    return _execute(
      () => _dio.post<dynamic>(path, data: data, queryParameters: queryParameters),
    );
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Object? data,
  }) async {
    return _execute(() => _dio.patch<dynamic>(path, data: data));
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    Object? data,
  }) async {
    return _execute(() => _dio.delete<dynamic>(path, data: data));
  }

  Future<Map<String, dynamic>> _execute(Future<Response<dynamic>> Function() request) async {
    final online = await _networkInfo.isConnected;
    if (!online) {
      throw const NoInternetException();
    }

    try {
      final response = await request();
      return JsonParsers.safeMap(response.data);
    } on DioException catch (e) {
      throw mapDioException(e);
    } on SocketException {
      throw const NoInternetException();
    } on ApiException {
      rethrow;
    } catch (e) {
      throw UnknownNetworkException(message: e.toString());
    }
  }

  /// Maps any [DioException] into a strongly-typed [ApiException].
  static ApiException mapDioException(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const NetworkTimeoutException();

      case DioExceptionType.connectionError:
        return const NoInternetException();

      case DioExceptionType.cancel:
        return const UnknownNetworkException(message: 'Request was cancelled.', code: 'CANCELLED');

      case DioExceptionType.badCertificate:
        return const ServerException(
          message: 'Secure connection could not be verified.',
          code: 'BAD_CERTIFICATE',
        );

      case DioExceptionType.badResponse:
        return _mapStatusCode(e.response?.statusCode, e.response?.data);

      case DioExceptionType.unknown:
        if (e.error is SocketException) {
          return const NoInternetException();
        }
        return UnknownNetworkException(
          message: e.message ?? 'Unexpected network error occurred.',
        );
    }
  }

  static ApiException _mapStatusCode(int? statusCode, dynamic data) {
    final body = JsonParsers.safeMap(data);
    final serverMsg = JsonParsers.safeNullableString(body['error']) ??
        JsonParsers.safeNullableString(body['message']);
    final serverCode = JsonParsers.safeNullableString(body['code']);

    return switch (statusCode) {
      400 || 422 => ValidationException(
          message: serverMsg ?? 'Please check your input and try again.',
          statusCode: statusCode,
          code: serverCode ?? 'VALIDATION_ERROR',
        ),
      401 => UnauthorizedException(
          message: serverMsg ?? 'Authentication failed. Please sign in again.',
          code: serverCode ?? 'UNAUTHORIZED',
        ),
      402 => QuotaExceededException(
          message: serverMsg ?? 'Free plan limit reached. Upgrade to MemoKernel Pro.',
          code: serverCode ?? 'QUOTA_EXCEEDED',
        ),
      403 => ForbiddenException(
          message: serverMsg ?? 'Access denied.',
          code: serverCode ?? 'FORBIDDEN',
        ),
      404 => NotFoundException(
          message: serverMsg ?? 'Requested resource was not found.',
          code: serverCode ?? 'NOT_FOUND',
        ),
      409 => ConflictException(
          message: serverMsg ?? 'This resource already exists.',
          code: serverCode ?? 'CONFLICT',
        ),
      429 => RateLimitException(
          message: serverMsg ?? 'Too many requests. Please wait a moment.',
          code: serverCode ?? 'RATE_LIMITED',
        ),
      final int s when s >= 500 => ServerException(
          message: serverMsg ?? 'Server error ($s). Please try again shortly.',
          statusCode: s,
          code: serverCode ?? 'SERVER_ERROR',
        ),
      _ => UnknownNetworkException(
          message: serverMsg ?? 'Unexpected error occurred.',
          statusCode: statusCode,
          code: serverCode ?? 'UNKNOWN',
        ),
    };
  }
}
