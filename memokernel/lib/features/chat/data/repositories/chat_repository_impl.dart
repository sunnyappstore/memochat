import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/api_exceptions.dart';
import '../../../../core/network/api_result.dart';
import '../../../../core/network/dio_client.dart';
import '../../../../core/utils/json_parsers.dart';
import '../../domain/repositories/chat_repository.dart';
import '../models/chat_models.dart';

class ChatRepositoryImpl implements ChatRepository {
  final DioClient _dioClient;

  ChatRepositoryImpl(this._dioClient);

  @override
  Future<ApiResult<List<ConversationModel>>> listConversations(String userId) async {
    try {
      final data = await _dioClient.get(ApiEndpoints.conversations(userId));
      final list = JsonParsers.safeList(data['conversations'], ConversationModel.fromJson);
      return ApiSuccess(list);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<ConversationModel>> createConversation(
    String userId, {
    String? title,
  }) async {
    try {
      final data = await _dioClient.post(
        ApiEndpoints.conversations(userId),
        data: {if (title != null && title.isNotEmpty) 'title': title},
      );
      return ApiSuccess(
        ConversationModel.fromJson(JsonParsers.safeMap(data['conversation'])),
      );
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<List<ChatMessageModel>>> getMessages(
    String userId,
    String conversationId,
  ) async {
    try {
      final data = await _dioClient.get(
        ApiEndpoints.conversationMessages(userId, conversationId),
      );
      final list = JsonParsers.safeList(data['messages'], ChatMessageModel.fromJson);
      return ApiSuccess(list);
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }

  @override
  Future<ApiResult<ChatTurnModel>> sendMessage({
    required String message,
    String? conversationId,
    String provider = 'gemini',
    List<ChatAttachmentPayload> attachments = const [],
  }) async {
    try {
      final data = await _dioClient.post(
        ApiEndpoints.chat,
        data: {
          if (conversationId != null && conversationId.isNotEmpty)
            'conversationId': conversationId,
          'message': message,
          if (attachments.isNotEmpty)
            'attachments': attachments.map((a) => a.toJson()).toList(),
          'provider': provider,
          'stream': false,
        },
      );
      return ApiSuccess(ChatTurnModel.fromJson(data));
    } on ApiException catch (e) {
      return ApiFailure(e);
    } catch (e) {
      return ApiFailure(UnknownNetworkException(message: e.toString()));
    }
  }
}
