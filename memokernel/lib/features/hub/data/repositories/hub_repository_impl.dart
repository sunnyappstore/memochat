import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/api_result.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/utils/json_parsers.dart';
import '../../domain/repositories/hub_repository.dart';
import '../models/hub_models.dart';

class HubRepositoryImpl implements HubRepository {
  final DioClient _dioClient;

  HubRepositoryImpl(this._dioClient);

  Future<Map<String, dynamic>?> _safeGet(String path) async {
    try {
      return await _dioClient.get(path);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ApiResult<HubOverviewModel>> loadHub(String userId) async {
    try {
      final results = await Future.wait([
        _safeGet(ApiEndpoints.channels(userId)),
        _safeGet(ApiEndpoints.subscription(userId)),
        _safeGet(ApiEndpoints.calendarStatus(userId)),
        _safeGet(ApiEndpoints.files(userId)),
        _safeGet(ApiEndpoints.finance(userId)),
      ]);

      if (results.every((r) => r == null)) {
        return const ApiFailure(
          ServerException(message: 'Unable to reach server. Pull down to retry.'),
        );
      }

      final chData = results[0] ?? const <String, dynamic>{};
      final subData = results[1] ?? const <String, dynamic>{};
      final calData = results[2] ?? const <String, dynamic>{};
      final filesData = results[3] ?? const <String, dynamic>{};
      final finData = results[4] ?? const <String, dynamic>{};

      return ApiSuccess(
        HubOverviewModel(
          channels: JsonParsers.safeList(chData['channels'], ChannelLinkModel.fromJson),
          subscription: SubscriptionModel.fromJson(
            JsonParsers.safeMap(subData['subscription']),
          ),
          calendar: CalendarStatusModel.fromJson(calData),
          files: JsonParsers.safeList(filesData['files'], VaultFileModel.fromJson),
          finance: FinanceSummaryModel.fromJson(JsonParsers.safeMap(finData['summary'])),
          transactions: JsonParsers.safeList(
            finData['transactions'],
            FinanceTransactionModel.fromJson,
          ),
        ),
      );
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<String>> createTelegramConnectLink(String userId) async {
    try {
      final data = await _dioClient.post(ApiEndpoints.telegramConnectLink(userId));
      final url = JsonParsers.safeString(data['deepLink']);
      if (url.isEmpty) {
        return const ApiFailure(
          ServerException(message: 'Could not generate Telegram connect link.'),
        );
      }
      return ApiSuccess(url);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<void>> disconnectChannel(String userId, String platform) async {
    try {
      await _dioClient.delete(ApiEndpoints.disconnectChannel(userId, platform));
      return const ApiSuccess<void>(null);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<String>> getCalendarAuthUrl(String userId) async {
    try {
      final data = await _dioClient.get(ApiEndpoints.calendarAuthUrl(userId));
      final url = JsonParsers.safeString(data['authUrl']);
      if (url.isEmpty) {
        return const ApiFailure(ServerException(message: 'Calendar OAuth URL unavailable.'));
      }
      return ApiSuccess(url);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<String>> syncGoogleCalendar(String userId) async {
    try {
      final data = await _dioClient.post(ApiEndpoints.calendarSync(userId));
      final sync = JsonParsers.safeMap(data['sync']);
      final pushed = JsonParsers.safeInt(sync['pushed']);
      final pulled = JsonParsers.safeInt(sync['pulled']);
      final updated = JsonParsers.safeInt(sync['updated']);
      return ApiSuccess('Synced: $pushed pushed, $pulled pulled, $updated updated');
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<void>> disconnectGoogleCalendar(String userId) async {
    try {
      await _dioClient.delete(ApiEndpoints.calendarDisconnect(userId));
      return const ApiSuccess<void>(null);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<VaultFileModel>> uploadVaultFile({
    required String userId,
    required String filename,
    required String mimeType,
    required String dataBase64,
  }) async {
    try {
      final data = await _dioClient.post(
        ApiEndpoints.files(userId),
        data: {
          'filename': filename,
          'mimeType': mimeType,
          'dataBase64': dataBase64,
          'analyzeWithAI': true,
          'saveAsMemory': true,
        },
      );
      return ApiSuccess(
        VaultFileModel.fromJson(JsonParsers.safeMap(data['file'])),
      );
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<void>> deleteVaultFile(String userId, String fileId) async {
    try {
      await _dioClient.delete(ApiEndpoints.fileById(userId, fileId));
      return const ApiSuccess<void>(null);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<FinanceTransactionModel>> createTransaction({
    required String userId,
    required String type,
    required double amount,
    required String currency,
    required String category,
    String note = '',
  }) async {
    try {
      final data = await _dioClient.post(
        ApiEndpoints.finance(userId),
        data: {
          'type': type,
          'amount': amount,
          'currency': currency,
          'category': category,
          'note': note,
        },
      );
      return ApiSuccess(
        FinanceTransactionModel.fromJson(JsonParsers.safeMap(data['transaction'])),
      );
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<void>> deleteTransaction(String userId, String txId) async {
    try {
      await _dioClient.delete(ApiEndpoints.transactionById(userId, txId));
      return const ApiSuccess<void>(null);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }
}
