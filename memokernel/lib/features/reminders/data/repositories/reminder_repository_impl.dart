import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/api_result.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/utils/json_parsers.dart';
import '../../domain/repositories/reminder_repository.dart';
import '../models/reminder_model.dart';

class ReminderRepositoryImpl implements ReminderRepository {
  final DioClient _dioClient;

  ReminderRepositoryImpl(this._dioClient);

  @override
  Future<ApiResult<List<ReminderModel>>> listReminders(String userId) async {
    try {
      final data = await _dioClient.get(ApiEndpoints.reminders(userId));
      return ApiSuccess(JsonParsers.safeList(data['reminders'], ReminderModel.fromJson));
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<ReminderModel>> createReminder({
    required String userId,
    required String title,
    required DateTime dueAt,
    String recurrence = 'none',
  }) async {
    try {
      final data = await _dioClient.post(
        ApiEndpoints.reminders(userId),
        data: {
          'title': title.trim(),
          'dueAt': dueAt.toUtc().toIso8601String(),
          'recurrence': recurrence,
        },
      );
      return ApiSuccess(ReminderModel.fromJson(JsonParsers.safeMap(data['reminder'])));
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<ReminderModel>> snoozeReminder(
    String userId,
    String reminderId,
    int minutes,
  ) async {
    try {
      final data = await _dioClient.post(
        ApiEndpoints.snoozeReminder(userId, reminderId),
        data: {'minutes': minutes},
      );
      return ApiSuccess(ReminderModel.fromJson(JsonParsers.safeMap(data['reminder'])));
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<ReminderModel>> completeReminder(String userId, String reminderId) async {
    try {
      final data = await _dioClient.post(ApiEndpoints.completeReminder(userId, reminderId));
      return ApiSuccess(ReminderModel.fromJson(JsonParsers.safeMap(data['reminder'])));
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<void>> cancelReminder(String userId, String reminderId) async {
    try {
      await _dioClient.delete(ApiEndpoints.reminderById(userId, reminderId));
      return const ApiSuccess<void>(null);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }
}
