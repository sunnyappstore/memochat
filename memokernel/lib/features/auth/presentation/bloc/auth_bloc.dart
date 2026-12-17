import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../data/models/user_model.dart';
import '../../domain/repositories/auth_repository.dart';

// Events
sealed class AuthEvent extends Equatable {
  const AuthEvent();
  @override
  List<Object?> get props => [];
}

final class AuthCheckRequested extends AuthEvent {
  const AuthCheckRequested();
}

final class AuthLoginRequested extends AuthEvent {
  final String email;
  final String password;
  final String? timezone;

  const AuthLoginRequested({
    required this.email,
    required this.password,
    this.timezone,
  });

  @override
  List<Object?> get props => [email, password, timezone];
}

final class AuthRegisterRequested extends AuthEvent {
  final String? name;
  final String email;
  final String password;
  final String? timezone;

  const AuthRegisterRequested({
    this.name,
    required this.email,
    required this.password,
    this.timezone,
  });

  @override
  List<Object?> get props => [name, email, password, timezone];
}

final class AuthGoogleLoginRequested extends AuthEvent {
  final String? timezone;

  const AuthGoogleLoginRequested({this.timezone});

  @override
  List<Object?> get props => [timezone];
}

final class AuthProfileUpdateRequested extends AuthEvent {
  final String name;
  final String? bio;

  const AuthProfileUpdateRequested({
    required this.name,
    this.bio,
  });

  @override
  List<Object?> get props => [name, bio];
}

final class AuthTimezoneUpdateRequested extends AuthEvent {
  final String timezone;

  const AuthTimezoneUpdateRequested(this.timezone);

  @override
  List<Object?> get props => [timezone];
}

final class AuthLogoutRequested extends AuthEvent {
  const AuthLogoutRequested();
}

final class AuthPurgeAccountRequested extends AuthEvent {
  const AuthPurgeAccountRequested();
}

// States
sealed class AuthState extends Equatable {
  const AuthState();
  @override
  List<Object?> get props => [];
}

final class AuthInitial extends AuthState {
  const AuthInitial();
}

final class AuthLoading extends AuthState {
  const AuthLoading();
}

final class AuthAuthenticated extends AuthState {
  final UserModel user;
  final bool isUpdatingProfile;
  final String? profileFeedback;
  final String? profileError;

  const AuthAuthenticated(
    this.user, {
    this.isUpdatingProfile = false,
    this.profileFeedback,
    this.profileError,
  });

  @override
  List<Object?> get props => [user, isUpdatingProfile, profileFeedback, profileError];
}

final class AuthUnauthenticated extends AuthState {
  final String? errorMessage;
  const AuthUnauthenticated({this.errorMessage});

  @override
  List<Object?> get props => [errorMessage];
}

// BLoC
class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthRepository _authRepository;

  AuthBloc(this._authRepository) : super(const AuthInitial()) {
    on<AuthCheckRequested>(_onCheck);
    on<AuthLoginRequested>(_onLogin);
    on<AuthRegisterRequested>(_onRegister);
    on<AuthGoogleLoginRequested>(_onGoogleLogin);
    on<AuthProfileUpdateRequested>(_onUpdateProfile);
    on<AuthTimezoneUpdateRequested>(_onUpdateTimezone);
    on<AuthLogoutRequested>(_onLogout);
    on<AuthPurgeAccountRequested>(_onPurge);
  }

  Future<void> _onCheck(AuthCheckRequested event, Emitter<AuthState> emit) async {
    emit(const AuthLoading());
    final result = await _authRepository.checkSession();
    result.when(
      success: (user) {
        if (user != null) {
          emit(AuthAuthenticated(user));
        } else {
          emit(const AuthUnauthenticated());
        }
      },
      failure: (err) => emit(AuthUnauthenticated(errorMessage: err.message)),
    );
  }

  Future<void> _onLogin(AuthLoginRequested event, Emitter<AuthState> emit) async {
    emit(const AuthLoading());
    final result = await _authRepository.login(
      email: event.email,
      password: event.password,
      timezone: event.timezone,
    );
    result.when(
      success: (session) => emit(AuthAuthenticated(session.user)),
      failure: (err) => emit(AuthUnauthenticated(errorMessage: err.message)),
    );
  }

  Future<void> _onRegister(AuthRegisterRequested event, Emitter<AuthState> emit) async {
    emit(const AuthLoading());
    final result = await _authRepository.register(
      name: event.name,
      email: event.email,
      password: event.password,
      timezone: event.timezone,
    );
    result.when(
      success: (session) => emit(AuthAuthenticated(session.user)),
      failure: (err) => emit(AuthUnauthenticated(errorMessage: err.message)),
    );
  }

  Future<void> _onGoogleLogin(
    AuthGoogleLoginRequested event,
    Emitter<AuthState> emit,
  ) async {
    emit(const AuthLoading());
    final result = await _authRepository.loginWithGoogle(timezone: event.timezone);
    result.when(
      success: (session) => emit(AuthAuthenticated(session.user)),
      failure: (err) {
        final cancelled = err.message.toLowerCase().contains('cancelled');
        emit(AuthUnauthenticated(errorMessage: cancelled ? null : err.message));
      },
    );
  }

  Future<void> _onUpdateProfile(
    AuthProfileUpdateRequested event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;
    emit(AuthAuthenticated(current.user, isUpdatingProfile: true));
    final result = await _authRepository.updateProfile(
      name: event.name,
      bio: event.bio,
    );
    result.when(
      success: (updatedUser) => emit(
        AuthAuthenticated(
          updatedUser,
          profileFeedback: 'Profile updated successfully.',
        ),
      ),
      failure: (err) => emit(
        AuthAuthenticated(
          current.user,
          profileError: err.message,
        ),
      ),
    );
  }

  Future<void> _onUpdateTimezone(
    AuthTimezoneUpdateRequested event,
    Emitter<AuthState> emit,
  ) async {
    final current = state;
    if (current is! AuthAuthenticated) return;
    emit(AuthAuthenticated(current.user, isUpdatingProfile: true));
    final result = await _authRepository.updateTimezone(event.timezone);
    result.when(
      success: (tz) => emit(
        AuthAuthenticated(
          UserModel(
            id: current.user.id,
            email: current.user.email,
            name: current.user.name,
            role: current.user.role,
            avatarColor: current.user.avatarColor,
            bio: current.user.bio,
            timezone: tz,
            createdAt: current.user.createdAt,
          ),
          profileFeedback: 'Timezone updated to $tz',
        ),
      ),
      failure: (err) => emit(
        AuthAuthenticated(
          current.user,
          profileError: err.message,
        ),
      ),
    );
  }

  Future<void> _onLogout(AuthLogoutRequested event, Emitter<AuthState> emit) async {
    await _authRepository.logout();
    emit(const AuthUnauthenticated());
  }

  Future<void> _onPurge(AuthPurgeAccountRequested event, Emitter<AuthState> emit) async {
    emit(const AuthLoading());
    final result = await _authRepository.purgeAccount();
    result.when(
      success: (_) => emit(const AuthUnauthenticated()),
      failure: (err) => emit(AuthUnauthenticated(errorMessage: err.message)),
    );
  }
}
