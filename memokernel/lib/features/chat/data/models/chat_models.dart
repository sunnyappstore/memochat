import 'package:equatable/equatable.dart';
import '../../../../core/utils/json_parsers.dart';

class ConversationModel extends Equatable {
  final String id;
  final String userId;
  final String title;
  final String rollingSummary;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ConversationModel({
    required this.id,
    required this.userId,
    required this.title,
    required this.rollingSummary,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ConversationModel.fromJson(Map<String, dynamic> json) {
    return ConversationModel(
      id: JsonParsers.safeString(json['id']),
      userId: JsonParsers.safeString(json['userId']),
      title: JsonParsers.safeString(json['title'], fallback: 'New Conversation'),
      rollingSummary: JsonParsers.safeString(json['rollingSummary']),
      createdAt: JsonParsers.safeDateTime(json['createdAt']),
      updatedAt: JsonParsers.safeDateTime(json['updatedAt']),
    );
  }

  @override
  List<Object?> get props => [id, userId, title, rollingSummary, createdAt, updatedAt];
}

class ChatMessageModel extends Equatable {
  final String id;
  final String conversationId;
  final String role; // 'user' | 'assistant' | 'system'
  final String content;
  final String? provider;
  final int? latencyMs;
  final List<String> retrievedMemoryIds;
  final DateTime createdAt;

  const ChatMessageModel({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    this.provider,
    this.latencyMs,
    this.retrievedMemoryIds = const [],
    required this.createdAt,
  });

  factory ChatMessageModel.fromJson(Map<String, dynamic> json) {
    return ChatMessageModel(
      id: JsonParsers.safeString(json['id']),
      conversationId: JsonParsers.safeString(json['conversationId']),
      role: JsonParsers.safeString(json['role'], fallback: 'assistant'),
      content: JsonParsers.safeString(json['content']),
      provider: JsonParsers.safeNullableString(json['provider']),
      latencyMs: json['latencyMs'] == null ? null : JsonParsers.safeInt(json['latencyMs']),
      retrievedMemoryIds: JsonParsers.safeStringList(json['retrievedMemoryIds']),
      createdAt: JsonParsers.safeDateTime(json['createdAt']),
    );
  }

  @override
  List<Object?> get props => [
        id,
        conversationId,
        role,
        content,
        provider,
        latencyMs,
        retrievedMemoryIds,
        createdAt,
      ];
}

class ChatAttachmentPayload extends Equatable {
  final String kind; // 'image' | 'pdf' | 'audio'
  final String mimeType;
  final String dataBase64;
  final String filename;

  const ChatAttachmentPayload({
    required this.kind,
    required this.mimeType,
    required this.dataBase64,
    required this.filename,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'mimeType': mimeType,
        'dataBase64': dataBase64,
        'filename': filename,
      };

  @override
  List<Object?> get props => [kind, mimeType, filename, dataBase64.length];
}

class ChatTurnModel extends Equatable {
  final String conversationId;
  final ChatMessageModel userMessage;
  final ChatMessageModel assistantMessage;
  final String providerUsed;
  final int latencyMs;

  const ChatTurnModel({
    required this.conversationId,
    required this.userMessage,
    required this.assistantMessage,
    required this.providerUsed,
    required this.latencyMs,
  });

  factory ChatTurnModel.fromJson(Map<String, dynamic> json) {
    return ChatTurnModel(
      conversationId: JsonParsers.safeString(json['conversationId']),
      userMessage: ChatMessageModel.fromJson(JsonParsers.safeMap(json['userMessage'])),
      assistantMessage: ChatMessageModel.fromJson(JsonParsers.safeMap(json['assistantMessage'])),
      providerUsed: JsonParsers.safeString(json['providerUsed'], fallback: 'gemini'),
      latencyMs: JsonParsers.safeInt(json['latencyMs']),
    );
  }

  @override
  List<Object?> get props => [
        conversationId,
        userMessage,
        assistantMessage,
        providerUsed,
        latencyMs,
      ];
}
