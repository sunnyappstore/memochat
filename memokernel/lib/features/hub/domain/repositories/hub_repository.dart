import '../../../../core/network/api_result.dart';
import '../../data/models/hub_models.dart';

abstract interface class HubRepository {
  Future<ApiResult<HubOverviewModel>> loadHub(String userId);
  Future<ApiResult<String>> createTelegramConnectLink(String userId);
  Future<ApiResult<void>> disconnectChannel(String userId, String platform);
  Future<ApiResult<String>> getCalendarAuthUrl(String userId);
  Future<ApiResult<String>> syncGoogleCalendar(String userId);
  Future<ApiResult<void>> disconnectGoogleCalendar(String userId);
  Future<ApiResult<VaultFileModel>> uploadVaultFile({
    required String userId,
    required String filename,
    required String mimeType,
    required String dataBase64,
  });
  Future<ApiResult<void>> deleteVaultFile(String userId, String fileId);
  Future<ApiResult<FinanceTransactionModel>> createTransaction({
    required String userId,
    required String type,
    required double amount,
    required String currency,
    required String category,
    String note = '',
  });
  Future<ApiResult<void>> deleteTransaction(String userId, String txId);
}
