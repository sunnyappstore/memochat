import '../../../../core/network/api_result.dart';
import '../../data/models/user_model.dart';

abstract interface class AuthRepository {
  Future<ApiResult<UserModel?>> checkSession();
  Future<ApiResult<AuthSessionModel>> login({
    required String email,
    required String password,
    String? timezone,
  });
  Future<ApiResult<AuthSessionModel>> register({
    String? name,
    required String email,
    required String password,
    String? timezone,
  });
  Future<ApiResult<AuthSessionModel>> loginWithGoogle({String? timezone});
  Future<ApiResult<String>> requestPasswordReset({required String email});
  Future<ApiResult<String>> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  });
  Future<ApiResult<UserModel>> updateProfile({
    required String name,
    String? bio,
  });
  Future<ApiResult<String>> updateTimezone(String timezone);
  Future<ApiResult<void>> logout();
  Future<ApiResult<void>> purgeAccount();
}
