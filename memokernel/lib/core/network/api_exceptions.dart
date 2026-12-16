import 'package:equatable/equatable.dart';

/// Base sealed exception hierarchy for all network & API failures.
sealed class ApiException extends Equatable implements Exception {
  final String message;
  final int? statusCode;
  final String? code;

  const ApiException({
    required this.message,
    this.statusCode,
    this.code,
  });

  @override
  List<Object?> get props => [message, statusCode, code];

  @override
  String toString() => '$runtimeType(statusCode: $statusCode, code: $code, message: $message)';
}

final class NoInternetException extends ApiException {
  const NoInternetException({
    super.message = 'No internet connection. Please check your network and try again.',
  }) : super(code: 'NO_INTERNET');
}

final class NetworkTimeoutException extends ApiException {
  const NetworkTimeoutException({
    super.message = 'Request timed out. Please check your connection and retry.',
  }) : super(code: 'TIMEOUT');
}

final class UnauthorizedException extends ApiException {
  const UnauthorizedException({
    super.message = 'Your session has expired. Please sign in again.',
    super.code = 'UNAUTHORIZED',
  }) : super(statusCode: 401);
}

final class ForbiddenException extends ApiException {
  const ForbiddenException({
    super.message = 'You do not have permission to perform this action.',
    super.code = 'FORBIDDEN',
  }) : super(statusCode: 403);
}

final class QuotaExceededException extends ApiException {
  const QuotaExceededException({
    required super.message,
    super.code = 'QUOTA_EXCEEDED',
  }) : super(statusCode: 402);
}

final class ConflictException extends ApiException {
  const ConflictException({
    required super.message,
    super.code = 'CONFLICT',
  }) : super(statusCode: 409);
}

final class ValidationException extends ApiException {
  const ValidationException({
    required super.message,
    super.statusCode = 400,
    super.code = 'VALIDATION_ERROR',
  });
}

final class RateLimitException extends ApiException {
  const RateLimitException({
    super.message = 'Too many requests. Please wait a moment and try again.',
    super.code = 'RATE_LIMITED',
  }) : super(statusCode: 429);
}

final class NotFoundException extends ApiException {
  const NotFoundException({
    super.message = 'Requested resource was not found.',
    super.code = 'NOT_FOUND',
  }) : super(statusCode: 404);
}

final class ServerException extends ApiException {
  const ServerException({
    super.message = 'Server encountered an error. Please try again shortly.',
    super.statusCode = 500,
    super.code = 'SERVER_ERROR',
  });
}

final class UnknownNetworkException extends ApiException {
  const UnknownNetworkException({
    super.message = 'Something went wrong. Please try again.',
    super.statusCode,
    super.code = 'UNKNOWN',
  });
}
