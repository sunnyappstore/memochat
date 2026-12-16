import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/services/revenuecat_service.dart';
import '../../data/models/hub_models.dart';
import '../../domain/repositories/hub_repository.dart';

sealed class HubEvent extends Equatable {
  const HubEvent();
  @override
  List<Object?> get props => [];
}

final class HubLoadRequested extends HubEvent {
  final String userId;
  const HubLoadRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class HubTelegramOneClickRequested extends HubEvent {
  final String userId;
  const HubTelegramOneClickRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class HubCalendarSyncRequested extends HubEvent {
  final String userId;
  const HubCalendarSyncRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class HubCalendarDisconnectRequested extends HubEvent {
  final String userId;
  const HubCalendarDisconnectRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class HubUpgradePaywallRequested extends HubEvent {
  final String userId;
  const HubUpgradePaywallRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class HubRestorePurchasesRequested extends HubEvent {
  final String userId;
  const HubRestorePurchasesRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

class HubState extends Equatable {
  final HubOverviewModel overview;
  final bool isLoading;
  final String? launchUrl;
  final String? infoMessage;
  final String? errorMessage;

  const HubState({
    this.overview = const HubOverviewModel(),
    this.isLoading = false,
    this.launchUrl,
    this.infoMessage,
    this.errorMessage,
  });

  HubState copyWith({
    HubOverviewModel? overview,
    bool? isLoading,
    String? launchUrl,
    bool clearLaunchUrl = false,
    String? infoMessage,
    bool clearInfo = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return HubState(
      overview: overview ?? this.overview,
      isLoading: isLoading ?? this.isLoading,
      launchUrl: clearLaunchUrl ? null : (launchUrl ?? this.launchUrl),
      infoMessage: clearInfo ? null : (infoMessage ?? this.infoMessage),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => [overview, isLoading, launchUrl, infoMessage, errorMessage];
}

class HubBloc extends Bloc<HubEvent, HubState> {
  final HubRepository _repository;
  final RevenueCatService _revenueCat;

  HubBloc(this._repository, this._revenueCat) : super(const HubState()) {
    on<HubLoadRequested>(_onLoad);
    on<HubTelegramOneClickRequested>(_onTelegramConnect);
    on<HubCalendarSyncRequested>(_onCalendarSync);
    on<HubCalendarDisconnectRequested>(_onCalendarDisconnect);
    on<HubUpgradePaywallRequested>(_onUpgradePaywall);
    on<HubRestorePurchasesRequested>(_onRestorePurchases);
  }

  Future<void> _onLoad(HubLoadRequested event, Emitter<HubState> emit) async {
    emit(state.copyWith(isLoading: true, clearError: true, clearInfo: true, clearLaunchUrl: true));
    final res = await _repository.loadHub(event.userId);
    res.when(
      success: (overview) => emit(state.copyWith(overview: overview, isLoading: false)),
      failure: (err) => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
    );
  }

  Future<void> _onTelegramConnect(
    HubTelegramOneClickRequested event,
    Emitter<HubState> emit,
  ) async {
    emit(state.copyWith(clearError: true, clearInfo: true, clearLaunchUrl: true));
    final res = await _repository.createTelegramConnectLink(event.userId);
    res.when(
      success: (deepLink) => emit(state.copyWith(
        launchUrl: deepLink,
        infoMessage: 'Opening Telegram — tap START to sync!',
      )),
      failure: (err) => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onCalendarSync(
    HubCalendarSyncRequested event,
    Emitter<HubState> emit,
  ) async {
    final res = await _repository.syncGoogleCalendar(event.userId);
    await res.when(
      success: (msg) async {
        emit(state.copyWith(infoMessage: msg, clearError: true));
        add(HubLoadRequested(event.userId));
      },
      failure: (err) async => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onCalendarDisconnect(
    HubCalendarDisconnectRequested event,
    Emitter<HubState> emit,
  ) async {
    final res = await _repository.disconnectGoogleCalendar(event.userId);
    await res.when(
      success: (_) async {
        emit(state.copyWith(infoMessage: 'Google Calendar disconnected', clearError: true));
        add(HubLoadRequested(event.userId));
      },
      failure: (err) async => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onUpgradePaywall(
    HubUpgradePaywallRequested event,
    Emitter<HubState> emit,
  ) async {
    if (!_revenueCat.isSupportedPlatform) {
      emit(state.copyWith(
        infoMessage: 'In-app subscriptions are available on Android & iOS builds.',
      ));
      return;
    }
    final unlocked = await _revenueCat.presentPaywall();
    if (unlocked) {
      emit(state.copyWith(infoMessage: 'Welcome to MemoKernel Pro!'));
      add(HubLoadRequested(event.userId));
    }
  }

  Future<void> _onRestorePurchases(
    HubRestorePurchasesRequested event,
    Emitter<HubState> emit,
  ) async {
    final restored = await _revenueCat.restorePurchases();
    emit(state.copyWith(
      infoMessage: restored ? 'Pro subscription restored!' : 'No active purchases found.',
    ));
    if (restored) {
      add(HubLoadRequested(event.userId));
    }
  }
}
