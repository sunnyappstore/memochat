import '../../../../core/network/api_result.dart';
import '../../data/models/chat_models.dart';

abstract interface class ChatRepository {
  Future<ApiResult<List<ConversationModel>>> listConversations(String userId);
  Future<ApiResult<ConversationModel>> createConversation(String userId, {String? title});
  Future<ApiResult<List<ChatMessageModel>>> getMessages(String userId, String conversationId);
  Future<ApiResult<ChatTurnModel>> sendMessage({
    required String message,
    String? conversationId,
    String provider = 'gemini',
    List<ChatAttachmentPayload> attachments = const [],
  });
}
