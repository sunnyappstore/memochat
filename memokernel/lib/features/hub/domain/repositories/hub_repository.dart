import '../../../../core/network/api_result.dart';
import '../../data/models/hub_models.dart';

abstract interface class HubRepository {
  Future<ApiResult<HubOverviewModel>> loadHub(String userId);
  Future<ApiResult<String>> createTelegramConnectLink(String userId);
  Future<ApiResult<String>> getCalendarAuthUrl(String userId);
  Future<ApiResult<String>> syncGoogleCalendar(String userId);
  Future<ApiResult<void>> disconnectGoogleCalendar(String userId);
}
