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

final class HubTelegramDisconnectRequested extends HubEvent {
  final String userId;
  const HubTelegramDisconnectRequested(this.userId);
  @override
  List<Object?> get props => [userId];
}

final class HubCalendarConnectRequested extends HubEvent {
  final String userId;
  const HubCalendarConnectRequested(this.userId);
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

final class HubVaultUploadRequested extends HubEvent {
  final String userId;
  final String filename;
  final String mimeType;
  final String dataBase64;
  const HubVaultUploadRequested({
    required this.userId,
    required this.filename,
    required this.mimeType,
    required this.dataBase64,
  });
  @override
  List<Object?> get props => [userId, filename, mimeType, dataBase64.length];
}

final class HubVaultDeleteRequested extends HubEvent {
  final String userId;
  final String fileId;
  const HubVaultDeleteRequested({required this.userId, required this.fileId});
  @override
  List<Object?> get props => [userId, fileId];
}

final class HubTransactionCreateRequested extends HubEvent {
  final String userId;
  final String type;
  final double amount;
  final String currency;
  final String category;
  final String note;
  const HubTransactionCreateRequested({
    required this.userId,
    required this.type,
    required this.amount,
    required this.currency,
    required this.category,
    this.note = '',
  });
  @override
  List<Object?> get props => [userId, type, amount, currency, category, note];
}

final class HubTransactionDeleteRequested extends HubEvent {
  final String userId;
  final String txId;
  const HubTransactionDeleteRequested({required this.userId, required this.txId});
  @override
  List<Object?> get props => [userId, txId];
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
    on<HubTelegramDisconnectRequested>(_onTelegramDisconnect);
    on<HubCalendarConnectRequested>(_onCalendarConnect);
    on<HubCalendarSyncRequested>(_onCalendarSync);
    on<HubCalendarDisconnectRequested>(_onCalendarDisconnect);
    on<HubUpgradePaywallRequested>(_onUpgradePaywall);
    on<HubRestorePurchasesRequested>(_onRestorePurchases);
    on<HubVaultUploadRequested>(_onVaultUpload);
    on<HubVaultDeleteRequested>(_onVaultDelete);
    on<HubTransactionCreateRequested>(_onTransactionCreate);
    on<HubTransactionDeleteRequested>(_onTransactionDelete);
  }

  Future<void> _onLoad(HubLoadRequested event, Emitter<HubState> emit) async {
    emit(state.copyWith(isLoading: true, clearError: true, clearInfo: true, clearLaunchUrl: true));
    final res = await _repository.loadHub(event.userId);
    final rcPro = await _revenueCat.isProActive();
    res.when(
      success: (overview) {
        var resolved = overview;
        // If RevenueCat SDK confirms active Pro (e.g. webhook still in flight or test store),
        // reflect Pro immediately so Hub never flickers back to Free.
        if (!overview.subscription.isPro && rcPro) {
          resolved = overview.copyWith(
            subscription: const SubscriptionModel(
              plan: 'pro_monthly',
              status: 'active',
              provider: 'revenuecat',
            ),
          );
        }
        emit(state.copyWith(overview: resolved, isLoading: false));
      },
      failure: (err) {
        var fallbackOverview = state.overview;
        if (!fallbackOverview.subscription.isPro && rcPro) {
          fallbackOverview = fallbackOverview.copyWith(
            subscription: const SubscriptionModel(
              plan: 'pro_monthly',
              status: 'active',
              provider: 'revenuecat',
            ),
          );
        }
        emit(state.copyWith(
          overview: fallbackOverview,
          isLoading: false,
          errorMessage: err.message,
        ));
      },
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

  Future<void> _onTelegramDisconnect(
    HubTelegramDisconnectRequested event,
    Emitter<HubState> emit,
  ) async {
    emit(state.copyWith(clearError: true, clearInfo: true, clearLaunchUrl: true));
    final res = await _repository.disconnectChannel(event.userId, 'telegram');
    await res.when(
      success: (_) async {
        emit(state.copyWith(infoMessage: 'Telegram disconnected'));
        add(HubLoadRequested(event.userId));
      },
      failure: (err) async => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onCalendarConnect(
    HubCalendarConnectRequested event,
    Emitter<HubState> emit,
  ) async {
    emit(state.copyWith(clearError: true, clearInfo: true, clearLaunchUrl: true));
    final res = await _repository.getCalendarAuthUrl(event.userId);
    res.when(
      success: (authUrl) => emit(state.copyWith(
        launchUrl: authUrl,
        infoMessage: 'Opening Google Calendar authorization...',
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

  Future<void> _onVaultUpload(
    HubVaultUploadRequested event,
    Emitter<HubState> emit,
  ) async {
    emit(state.copyWith(isLoading: true, clearError: true, clearInfo: true, clearLaunchUrl: true));
    final res = await _repository.uploadVaultFile(
      userId: event.userId,
      filename: event.filename,
      mimeType: event.mimeType,
      dataBase64: event.dataBase64,
    );
    await res.when(
      success: (_) async {
        emit(state.copyWith(isLoading: false, infoMessage: 'File uploaded to Cloud Vault!'));
        add(HubLoadRequested(event.userId));
      },
      failure: (err) async => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
    );
  }

  Future<void> _onVaultDelete(
    HubVaultDeleteRequested event,
    Emitter<HubState> emit,
  ) async {
    final res = await _repository.deleteVaultFile(event.userId, event.fileId);
    await res.when(
      success: (_) async {
        emit(state.copyWith(infoMessage: 'File deleted from Cloud Vault', clearError: true));
        add(HubLoadRequested(event.userId));
      },
      failure: (err) async => emit(state.copyWith(errorMessage: err.message)),
    );
  }

  Future<void> _onTransactionCreate(
    HubTransactionCreateRequested event,
    Emitter<HubState> emit,
  ) async {
    emit(state.copyWith(isLoading: true, clearError: true, clearInfo: true, clearLaunchUrl: true));
    final res = await _repository.createTransaction(
      userId: event.userId,
      type: event.type,
      amount: event.amount,
      currency: event.currency,
      category: event.category,
      note: event.note,
    );
    await res.when(
      success: (_) async {
        emit(state.copyWith(isLoading: false, infoMessage: 'Transaction logged!'));
        add(HubLoadRequested(event.userId));
      },
      failure: (err) async => emit(state.copyWith(isLoading: false, errorMessage: err.message)),
    );
  }

  Future<void> _onTransactionDelete(
    HubTransactionDeleteRequested event,
    Emitter<HubState> emit,
  ) async {
    final res = await _repository.deleteTransaction(event.userId, event.txId);
    await res.when(
      success: (_) async {
        emit(state.copyWith(infoMessage: 'Transaction deleted', clearError: true));
        add(HubLoadRequested(event.userId));
      },
      failure: (err) async => emit(state.copyWith(errorMessage: err.message)),
    );
  }
}
