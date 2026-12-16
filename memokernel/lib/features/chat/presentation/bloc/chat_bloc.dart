import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/chat_models.dart';
import '../../domain/repositories/chat_repository.dart';

// Events
sealed class ChatEvent extends Equatable {
  const ChatEvent();
  @override
  List<Object?> get props => [];
}

final class ChatLoadConversations extends ChatEvent {
  final String userId;
  const ChatLoadConversations(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class ChatSelectConversation extends ChatEvent {
  final String userId;
  final String conversationId;
  const ChatSelectConversation({required this.userId, required this.conversationId});
  @override
  List<Object?> get props => [userId, conversationId];
}

final class ChatNewConversationRequested extends ChatEvent {
  final String userId;
  const ChatNewConversationRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class ChatSendMessageRequested extends ChatEvent {
  final String userId;
  final String message;
  final List<ChatAttachmentPayload> attachments;
  const ChatSendMessageRequested({
    required this.userId,
    required this.message,
    this.attachments = const [],
  });
  @override
  List<Object?> get props => [userId, message, attachments];
}

// State
class ChatState extends Equatable {
  final List<ConversationModel> conversations;
  final String? activeConversationId;
  final List<ChatMessageModel> messages;
  final bool isLoading;
  final bool isSending;
  final String? errorMessage;

  const ChatState({
    this.conversations = const [],
    this.activeConversationId,
    this.messages = const [],
    this.isLoading = false,
    this.isSending = false,
    this.errorMessage,
  });

  ChatState copyWith({
    List<ConversationModel>? conversations,
    String? activeConversationId,
    bool clearActiveConversation = false,
    List<ChatMessageModel>? messages,
    bool? isLoading,
    bool? isSending,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ChatState(
      conversations: conversations ?? this.conversations,
      activeConversationId:
          clearActiveConversation ? null : (activeConversationId ?? this.activeConversationId),
      messages: messages ?? this.messages,
      isLoading: isLoading ?? this.isLoading,
      isSending: isSending ?? this.isSending,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [
        conversations,
        activeConversationId,
        messages,
        isLoading,
        isSending,
        errorMessage,
      ];
}

// BLoC
class ChatBloc extends Bloc<ChatEvent, ChatState> {
  final ChatRepository _repository;

  ChatBloc(this._repository) : super(const ChatState()) {
    on<ChatLoadConversations>(_onLoadConversations);
    on<ChatSelectConversation>(_onSelectConversation);
    on<ChatNewConversationRequested>(_onNewConversation);
    on<ChatSendMessageRequested>(_onSendMessage);
  }

  Future<void> _onLoadConversations(
    ChatLoadConversations event,
    Emitter<ChatState> emit,
  ) async {
    emit(state.copyWith(isLoading: true, clearError: true));
    final result = await _repository.listConversations(event.userId);
    await result.when(
      success: (convs) async {
        final targetId = state.activeConversationId ?? (convs.isNotEmpty ? convs.first.id : null);
        if (targetId != null) {
          emit(state.copyWith(
            conversations: convs,
            activeConversationId: targetId,
          ));
          final msgRes = await _repository.getMessages(event.userId, targetId);
          msgRes.when(
            success: (msgs) => emit(state.copyWith(messages: msgs, isLoading: false)),
            failure: (err) => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
          );
        } else {
          emit(state.copyWith(
            conversations: convs,
            activeConversationId: null,
            messages: const [],
            isLoading: false,
          ));
        }
      },
      failure: (err) async {
        emit(state.copyWith(isLoading: false, errorMessage: err.message));
      },
    );
  }

  Future<void> _onSelectConversation(
    ChatSelectConversation event,
    Emitter<ChatState> emit,
  ) async {
    emit(state.copyWith(
      activeConversationId: event.conversationId,
      isLoading: true,
      clearError: true,
    ));
    final result = await _repository.getMessages(event.userId, event.conversationId);
    result.when(
      success: (msgs) => emit(state.copyWith(messages: msgs, isLoading: false)),
      failure: (err) => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
    );
  }

  Future<void> _onNewConversation(
    ChatNewConversationRequested event,
    Emitter<ChatState> emit,
  ) async {
    emit(state.copyWith(isLoading: true, clearError: true));
    final result = await _repository.createConversation(event.userId);
    result.when(
      success: (conv) {
        final updated = [conv, ...state.conversations];
        emit(state.copyWith(
          conversations: updated,
          activeConversationId: conv.id,
          messages: const [],
          isLoading: false,
        ));
      },
      failure: (err) => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
    );
  }

  Future<void> _onSendMessage(
    ChatSendMessageRequested event,
    Emitter<ChatState> emit,
  ) async {
    final trimmed = event.message.trim();
    if ((trimmed.isEmpty && event.attachments.isEmpty) || state.isSending) return;

    final previewLabel = trimmed.isNotEmpty
        ? (event.attachments.isNotEmpty
            ? '$trimmed\n📎 ${event.attachments.map((a) => a.filename).join(', ')}'
            : trimmed)
        : '📎 ${event.attachments.map((a) => a.filename).join(', ')}';

    final optimisticUserMsg = ChatMessageModel(
      id: 'local_${DateTime.now().millisecondsSinceEpoch}',
      conversationId: state.activeConversationId ?? '',
      role: 'user',
      content: previewLabel,
      createdAt: DateTime.now().toUtc(),
    );

    emit(state.copyWith(
      messages: [...state.messages, optimisticUserMsg],
      isSending: true,
      clearError: true,
    ));

    final result = await _repository.sendMessage(
      message: trimmed,
      conversationId: state.activeConversationId,
      attachments: event.attachments,
    );

    await result.when(
      success: (turn) async {
        final withoutOptimistic = state.messages.where((m) => m.id != optimisticUserMsg.id).toList();
        emit(state.copyWith(
          activeConversationId: turn.conversationId,
          messages: [...withoutOptimistic, turn.userMessage, turn.assistantMessage],
          isSending: false,
        ));
        final convRes = await _repository.listConversations(event.userId);
        convRes.when(
          success: (convs) => emit(state.copyWith(conversations: convs)),
          failure: (_) {},
        );
      },
      failure: (err) async {
        final reverted = state.messages.where((m) => m.id != optimisticUserMsg.id).toList();
        emit(state.copyWith(
          messages: reverted,
          isSending: false,
          errorMessage: err.message,
        ));
      },
    );
  }
}
