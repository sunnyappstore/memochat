import 'package:bloc_test/bloc_test.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memokernel/core/config/app_branding.dart';
import 'package:memokernel/core/constants/app_assets.dart';
import 'package:memokernel/core/network/api_endpoints.dart';
import 'package:memokernel/core/network/api_exceptions.dart';
import 'package:memokernel/core/network/api_result.dart';
import 'package:memokernel/core/network/dio_client.dart';
import 'package:memokernel/features/auth/data/models/user_model.dart';
import 'package:memokernel/features/auth/domain/repositories/auth_repository.dart';
import 'package:memokernel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:memokernel/features/memories/data/models/memory_models.dart';
import 'package:memokernel/features/reminders/data/models/reminder_model.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  group('Centralized Config & Branding', () {
    test('exposes single source of truth for branding, assets, and API endpoints', () {
      expect(AppBranding.appName, 'MemoKernel');
      expect(AppAssets.logo, 'assets/images/logo.jpeg');
      expect(ApiEndpoints.baseUrl, startsWith('https://'));
      expect(ApiEndpoints.telegramConnectLink('u1'), '/api/users/u1/channels/telegram/connect-link');
    });
  });

  group('Null-Safe Data Models', () {
    test('UserModel handles missing and null fields safely', () {
      final user = UserModel.fromJson(const {'id': null, 'name': null, 'email': 'a@b.com'});
      expect(user.id, '');
      expect(user.name, 'User');
      expect(user.email, 'a@b.com');
      expect(user.timezone, 'UTC');
      expect(user.initials, 'U');
    });

    test('MemoryModel and ReminderModel parse malformed types without throwing', () {
      final mem = MemoryModel.fromJson(const {
        'id': 123,
        'importance': '0.9',
        'accessCount': '4',
        'content': 'Lives in Dhaka',
      });
      expect(mem.id, '123');
      expect(mem.importance, 0.9);
      expect(mem.accessCount, 4);

      final rem = ReminderModel.fromJson(const {
        'id': 'r1',
        'title': 'Drink water',
        'dueAt': 'invalid-date',
      });
      expect(rem.title, 'Drink water');
      expect(rem.status, 'pending');
    });
  });

  group('Dio Network Exception Mapping', () {
    final reqOpts = RequestOptions(path: '/api/chat');

    test('maps offline, timeout, 401, 402, 429, and 500 properly', () {
      expect(
        DioClient.mapDioException(
          DioException(requestOptions: reqOpts, type: DioExceptionType.connectionError),
        ),
        isA<NoInternetException>(),
      );
      expect(
        DioClient.mapDioException(
          DioException(requestOptions: reqOpts, type: DioExceptionType.connectionTimeout),
        ),
        isA<NetworkTimeoutException>(),
      );
      expect(
        DioClient.mapDioException(
          DioException(
            requestOptions: reqOpts,
            type: DioExceptionType.badResponse,
            response: Response(requestOptions: reqOpts, statusCode: 401, data: {'error': 'Bad JWT'}),
          ),
        ),
        isA<UnauthorizedException>(),
      );
      expect(
        DioClient.mapDioException(
          DioException(
            requestOptions: reqOpts,
            type: DioExceptionType.badResponse,
            response: Response(
              requestOptions: reqOpts,
              statusCode: 402,
              data: {'error': 'Free limit reached', 'code': 'QUOTA_EXCEEDED'},
            ),
          ),
        ),
        isA<QuotaExceededException>(),
      );
      expect(
        DioClient.mapDioException(
          DioException(
            requestOptions: reqOpts,
            type: DioExceptionType.badResponse,
            response: Response(requestOptions: reqOpts, statusCode: 429),
          ),
        ),
        isA<RateLimitException>(),
      );
      expect(
        DioClient.mapDioException(
          DioException(
            requestOptions: reqOpts,
            type: DioExceptionType.badResponse,
            response: Response(requestOptions: reqOpts, statusCode: 503),
          ),
        ),
        isA<ServerException>(),
      );
    });
  });

  group('AuthBloc', () {
    late _MockAuthRepository repo;
    final sampleUser = UserModel(
      id: 'usr_1',
      email: 'robiul@example.com',
      name: 'Robiul Suny',
      role: 'user',
      avatarColor: '#15803d',
      bio: '',
      timezone: 'Asia/Dhaka',
      createdAt: DateTime.utc(2026, 12, 16),
    );

    setUp(() {
      repo = _MockAuthRepository();
    });

    blocTest<AuthBloc, AuthState>(
      'emits [AuthLoading, AuthAuthenticated] on successful login',
      build: () {
        when(() => repo.login(email: 'robiul@example.com', password: 'password123'))
            .thenAnswer((_) async => ApiSuccess(AuthSessionModel(token: 'jwt', user: sampleUser)));
        return AuthBloc(repo);
      },
      act: (bloc) => bloc.add(
        const AuthLoginRequested(email: 'robiul@example.com', password: 'password123'),
      ),
      expect: () => [
        const AuthLoading(),
        AuthAuthenticated(sampleUser),
      ],
    );

    blocTest<AuthBloc, AuthState>(
      'emits [AuthLoading, AuthUnauthenticated] with offline message when NoInternetException occurs',
      build: () {
        when(() => repo.login(email: 'robiul@example.com', password: 'password123'))
            .thenAnswer((_) async => const ApiFailure(NoInternetException()));
        return AuthBloc(repo);
      },
      act: (bloc) => bloc.add(
        const AuthLoginRequested(email: 'robiul@example.com', password: 'password123'),
      ),
      expect: () => [
        const AuthLoading(),
        const AuthUnauthenticated(
          errorMessage: 'No internet connection. Please check your network and try again.',
        ),
      ],
    );
  });
}
