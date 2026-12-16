import '../../../../core/network/api_result.dart';
import '../../data/models/reminder_model.dart';

abstract interface class ReminderRepository {
  Future<ApiResult<List<ReminderModel>>> listReminders(String userId);
  Future<ApiResult<ReminderModel>> createReminder({
    required String userId,
    required String title,
    required DateTime dueAt,
    String recurrence = 'none',
  });
  Future<ApiResult<ReminderModel>> snoozeReminder(String userId, String reminderId, int minutes);
  Future<ApiResult<ReminderModel>> completeReminder(String userId, String reminderId);
  Future<ApiResult<void>> cancelReminder(String userId, String reminderId);
}
