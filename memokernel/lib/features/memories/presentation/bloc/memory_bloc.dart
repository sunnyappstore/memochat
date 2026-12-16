import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/memory_models.dart';
import '../../domain/repositories/memory_repository.dart';

sealed class MemoryEvent extends Equatable {
  const MemoryEvent();
  @override
  List<Object?> get props => [];
}

final class MemoryLoadRequested extends MemoryEvent {
  final String userId;
  final bool includeInactive;
  const MemoryLoadRequested(this.userId, {this.includeInactive = false});
  @override
  List<Object?> get props => [userId, includeInactive];
}

final class MemoryCreateRequested extends MemoryEvent {
  final String userId;
  final String content;
  final String category;
  const MemoryCreateRequested({
    required this.userId,
    required this.content,
    this.category = 'fact',
  });
  @override
  List<Object?> get props => [userId, content, category];
}

final class MemoryDeleteRequested extends MemoryEvent {
  final String userId;
  final String memoryId;
  const MemoryDeleteRequested({required this.userId, required this.memoryId});
  @override
  List<Object?> get props => [userId, memoryId];
}

class MemoryState extends Equatable {
  final List<MemoryModel> memories;
  final List<MemoryEntityModel> entities;
  final bool isLoading;
  final String? errorMessage;

  const MemoryState({
    this.memories = const [],
    this.entities = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  MemoryState copyWith({
    List<MemoryModel>? memories,
    List<MemoryEntityModel>? entities,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return MemoryState(
      memories: memories ?? this.memories,
      entities: entities ?? this.entities,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [memories, entities, isLoading, errorMessage];
}

class MemoryBloc extends Bloc<MemoryEvent, MemoryState> {
  final MemoryRepository _repository;

  MemoryBloc(this._repository) : super(const MemoryState()) {
    on<MemoryLoadRequested>(_onLoad);
    on<MemoryCreateRequested>(_onCreate);
    on<MemoryDeleteRequested>(_onDelete);
  }

  Future<void> _onLoad(MemoryLoadRequested event, Emitter<MemoryState> emit) async {
    emit(state.copyWith(isLoading: true, clearError: true));
    final res = await _repository.loadMemories(
      event.userId,
      includeInactive: event.includeInactive,
    );
    res.when(
      success: (overview) => emit(state.copyWith(
        memories: overview.memories,
        entities: overview.entities,
        isLoading: false,
      )),
      failure: (err) => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
    );
  }

  Future<void> _onCreate(MemoryCreateRequested event, Emitter<MemoryState> emit) async {
    final res = await _repository.createMemory(
      userId: event.userId,
      content: event.content,
      category: event.category,
    );
    res.when(
      success: (created) => emit(state.copyWith(
        memories: [created, ...state.memories],
        clearError: true,
      )),
      failure: (err) => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onDelete(MemoryDeleteRequested event, Emitter<MemoryState> emit) async {
    final res = await _repository.deleteMemory(event.userId, event.memoryId);
    res.when(
      success: (_) => emit(state.copyWith(
        memories: state.memories.where((m) => m.id != event.memoryId).toList(),
        clearError: true,
      )),
      failure: (err) => emit(state.copyWith(errorMessage: err.message)),
    );
  }
}
