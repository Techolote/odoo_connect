import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../data/models/server_profile.dart';
import '../../data/repositories/auth_repository.dart';

sealed class AuthStatus {
  const AuthStatus();
}

final class AuthInitializing extends AuthStatus {
  const AuthInitializing();
}

final class AuthUnauthenticated extends AuthStatus {
  const AuthUnauthenticated();
}

final class AuthLoading extends AuthStatus {
  const AuthLoading();
}

final class AuthAuthenticated extends AuthStatus {
  const AuthAuthenticated();
}

final class AuthError extends AuthStatus {
  const AuthError(this.message);

  final String message;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuthError && other.message == message;
  }

  @override
  int get hashCode => message.hashCode;
}

@immutable
class AuthState {
  const AuthState({
    this.status = const AuthInitializing(),
    this.activeProfile,
    this.savedProfiles = const <ServerProfile>[],
    this.addonHealthy,
    this.addonWarning,
    this.notificationSoundEnabled = true,
  });

  final AuthStatus status;
  final ServerProfile? activeProfile;
  final List<ServerProfile> savedProfiles;
  final bool? addonHealthy;
  final String? addonWarning;
  final bool notificationSoundEnabled;

  bool get isAuthenticated =>
      status is AuthAuthenticated && activeProfile != null;
  bool get isLoading => status is AuthLoading;

  AuthState copyWith({
    AuthStatus? status,
    ServerProfile? activeProfile,
    bool clearActiveProfile = false,
    List<ServerProfile>? savedProfiles,
    bool? addonHealthy,
    String? addonWarning,
    bool clearAddonWarning = false,
    bool? notificationSoundEnabled,
  }) {
    return AuthState(
      status: status ?? this.status,
      activeProfile:
          clearActiveProfile ? null : (activeProfile ?? this.activeProfile),
      savedProfiles: savedProfiles ?? this.savedProfiles,
      addonHealthy: addonHealthy ?? this.addonHealthy,
      addonWarning:
          clearAddonWarning ? null : (addonWarning ?? this.addonWarning),
      notificationSoundEnabled:
          notificationSoundEnabled ?? this.notificationSoundEnabled,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AuthState &&
        other.status == status &&
        other.activeProfile == activeProfile &&
        listEquals(other.savedProfiles, savedProfiles) &&
        other.addonHealthy == addonHealthy &&
        other.addonWarning == addonWarning &&
        other.notificationSoundEnabled == notificationSoundEnabled;
  }

  @override
  int get hashCode => Object.hash(
        status,
        activeProfile,
        Object.hashAll(savedProfiles),
        addonHealthy,
        addonWarning,
        notificationSoundEnabled,
      );
}

class AuthController extends StateNotifier<AuthState> {
  AuthController(this._repository) : super(const AuthState());

  final AuthRepository _repository;

  Future<void> initialize() async {
    final profiles = await _repository.loadSavedProfiles();
    final soundEnabled = await _repository.isNotificationSoundEnabled();
    final restored = await _repository.restoreSession();

    restored.when(
      success: (profile) async {
        if (profile != null) {
          state = state.copyWith(
            status: const AuthAuthenticated(),
            activeProfile: profile,
            savedProfiles: profiles,
            notificationSoundEnabled: soundEnabled,
          );
          await refreshAddonHealth();
        } else {
          state = state.copyWith(
            status: const AuthUnauthenticated(),
            clearActiveProfile: true,
            savedProfiles: profiles,
            notificationSoundEnabled: soundEnabled,
          );
        }
      },
      failure: (message, _) {
        state = state.copyWith(
          status: const AuthUnauthenticated(),
          clearActiveProfile: true,
          savedProfiles: profiles,
          notificationSoundEnabled: soundEnabled,
        );
      },
    );
  }

  Future<Result<LoginOutcome>> login({
    required String serverUrl,
    required String database,
    required String username,
    required String secret,
    required AuthMode authMode,
  }) async {
    state = state.copyWith(status: const AuthLoading());

    final result = await _repository.login(
      serverUrl: serverUrl,
      database: database,
      username: username,
      secret: secret,
      authMode: authMode,
    );

    final profiles = await _repository.loadSavedProfiles();

    result.when(
      success: (outcome) {
        state = state.copyWith(
          status: const AuthAuthenticated(),
          activeProfile: outcome.profile,
          savedProfiles: profiles,
          addonHealthy: outcome.addonHealthy,
          addonWarning: outcome.addonWarning,
          clearAddonWarning: outcome.addonWarning == null,
        );
      },
      failure: (message, _) {
        state = state.copyWith(
          status: AuthError(message),
          savedProfiles: profiles,
        );
      },
    );
    return result;
  }

  Future<Result<LoginOutcome>> switchProfile(ServerProfile profile) async {
    state = state.copyWith(status: const AuthLoading());
    final result = await _repository.switchProfile(profile);
    final profiles = await _repository.loadSavedProfiles();

    result.when(
      success: (outcome) {
        state = state.copyWith(
          status: const AuthAuthenticated(),
          activeProfile: outcome.profile,
          savedProfiles: profiles,
          addonHealthy: outcome.addonHealthy,
          addonWarning: outcome.addonWarning,
          clearAddonWarning: outcome.addonWarning == null,
        );
      },
      failure: (message, _) {
        state = state.copyWith(
          status: AuthError(message),
          savedProfiles: profiles,
        );
      },
    );
    return result;
  }

  Future<void> deleteProfile(String profileId) async {
    await _repository.deleteProfile(profileId);
    final profiles = await _repository.loadSavedProfiles();
    final deletingActive = state.activeProfile?.id == profileId;
    if (deletingActive) {
      await _repository.logout(profileId);
      state = state.copyWith(
        status: const AuthUnauthenticated(),
        clearActiveProfile: true,
        savedProfiles: profiles,
      );
    } else {
      state = state.copyWith(savedProfiles: profiles);
    }
  }

  Future<void> logout() async {
    final activeId = state.activeProfile?.id;
    await _repository.logout(activeId);
    final profiles = await _repository.loadSavedProfiles();
    state = state.copyWith(
      status: const AuthUnauthenticated(),
      clearActiveProfile: true,
      savedProfiles: profiles,
      clearAddonWarning: true,
    );
  }

  Future<void> refreshAddonHealth() async {
    final result = await _repository.checkAddonHealth();
    result.when(
      success: (healthy) {
        state = state.copyWith(
          addonHealthy: healthy,
          addonWarning: healthy
              ? null
              : 'The odoo_connect addon did not report healthy status.',
          clearAddonWarning: healthy,
        );
      },
      failure: (message, _) {
        state = state.copyWith(
          addonHealthy: false,
          addonWarning: message,
        );
      },
    );
  }

  Future<Result<void>> syncPushToken() {
    return _repository.syncPushToken();
  }

  Future<void> setNotificationSoundEnabled(bool enabled) async {
    await _repository.setNotificationSoundEnabled(enabled);
    state = state.copyWith(notificationSoundEnabled: enabled);
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  return AuthController(ref.watch(authRepositoryProvider));
});
