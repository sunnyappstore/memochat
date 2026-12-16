import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/reminder_model.dart';
import '../../domain/repositories/reminder_repository.dart';

sealed class ReminderEvent extends Equatable {
  const ReminderEvent();
  @override
  List<Object?> get props => [];
}

final class ReminderLoadRequested extends ReminderEvent {
  final String userId;
  const ReminderLoadRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class ReminderCreateRequested extends ReminderEvent {
  final String userId;
  final String title;
  final DateTime dueAt;
  final String recurrence;
  const ReminderCreateRequested({
    required this.userId,
    required this.title,
    required this.dueAt,
    this.recurrence = 'none',
  });
  @override
  List<Object?> get props => [userId, title, dueAt, recurrence];
}

final class ReminderSnoozeRequested extends ReminderEvent {
  final String userId;
  final String reminderId;
  final int minutes;
  const ReminderSnoozeRequested({
    required this.userId,
    required this.reminderId,
    this.minutes = 60,
  });
  @override
  List<Object?> get props => [userId, reminderId, minutes];
}

final class ReminderCompleteRequested extends ReminderEvent {
  final String userId;
  final String reminderId;
  const ReminderCompleteRequested({required this.userId, required this.reminderId});
  @override
  List<Object?> get props => [userId, reminderId];
}

final class ReminderCancelRequested extends ReminderEvent {
  final String userId;
  final String reminderId;
  const ReminderCancelRequested({required this.userId, required this.reminderId});
  @override
  List<Object?> get props => [userId, reminderId];
}

class ReminderState extends Equatable {
  final List<ReminderModel> reminders;
  final bool isLoading;
  final String? errorMessage;

  const ReminderState({
    this.reminders = const [],
    this.isLoading = false,
    this.errorMessage,
  });

  ReminderState copyWith({
    List<ReminderModel>? reminders,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ReminderState(
      reminders: reminders ?? this.reminders,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [reminders, isLoading, errorMessage];
}

class ReminderBloc extends Bloc<ReminderEvent, ReminderState> {
  final ReminderRepository _repository;

  ReminderBloc(this._repository) : super(const ReminderState()) {
    on<ReminderLoadRequested>(_onLoad);
    on<ReminderCreateRequested>(_onCreate);
    on<ReminderSnoozeRequested>(_onSnooze);
    on<ReminderCompleteRequested>(_onComplete);
    on<ReminderCancelRequested>(_onCancel);
  }

  Future<void> _onLoad(ReminderLoadRequested event, Emitter<ReminderState> emit) async {
    emit(state.copyWith(isLoading: true, clearError: true));
    final res = await _repository.listReminders(event.userId);
    res.when(
      success: (list) => emit(state.copyWith(reminders: list, isLoading: false)),
      failure: (err) => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
    );
  }

  Future<void> _onCreate(ReminderCreateRequested event, Emitter<ReminderState> emit) async {
    final res = await _repository.createReminder(
      userId: event.userId,
      title: event.title,
      dueAt: event.dueAt,
      recurrence: event.recurrence,
    );
    res.when(
      success: (rem) => emit(state.copyWith(
        reminders: [rem, ...state.reminders],
        clearError: true,
      )),
      failure: (err) => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onSnooze(ReminderSnoozeRequested event, Emitter<ReminderState> emit) async {
    final res = await _repository.snoozeReminder(event.userId, event.reminderId, event.minutes);
    res.when(
      success: (updated) {
        final next = state.reminders.map((r) => r.id == updated.id ? updated : r).toList();
        emit(state.copyWith(reminders: next, clearError: true));
      },
      failure: (err) => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onComplete(ReminderCompleteRequested event, Emitter<ReminderState> emit) async {
    final res = await _repository.completeReminder(event.userId, event.reminderId);
    res.when(
      success: (_) {
        final next = state.reminders.where((r) => r.id != event.reminderId).toList();
        emit(state.copyWith(reminders: next, clearError: true));
      },
      failure: (err) => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onCancel(ReminderCancelRequested event, Emitter<ReminderState> emit) async {
    final res = await _repository.cancelReminder(event.userId, event.reminderId);
    res.when(
      success: (_) {
        final next = state.reminders.where((r) => r.id != event.reminderId).toList();
        emit(state.copyWith(reminders: next, clearError: true));
      },
      failure: (err) => emit(state.copyWith(errorMessage: err.message)),
    );
  }
}
