import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../models/server_profile.dart';
import '../services/odoo_rpc_client.dart';
import '../services/odoo_websocket_service.dart';
import '../services/offline_cache_service.dart';
import '../services/push_notification_service.dart';
import '../services/secure_profile_storage.dart';

@immutable
class LoginOutcome {
  const LoginOutcome({
    required this.profile,
    required this.addonHealthy,
    this.addonWarning,
  });

  final ServerProfile profile;
  final bool addonHealthy;
  final String? addonWarning;
}

class AuthRepository {
  AuthRepository({
    required OdooRpcClient rpcClient,
    required SecureProfileStorage storage,
    required OdooWebSocketService webSocketService,
    required PushNotificationService pushService,
    required OfflineCacheService cacheService,
  })  : _rpcClient = rpcClient,
        _storage = storage,
        _webSocketService = webSocketService,
        _pushService = pushService,
        _cacheService = cacheService;

  final OdooRpcClient _rpcClient;
  final SecureProfileStorage _storage;
  final OdooWebSocketService _webSocketService;
  final PushNotificationService _pushService;
  final OfflineCacheService _cacheService;

  Future<List<ServerProfile>> loadSavedProfiles() {
    return _storage.loadProfiles();
  }

  Future<Result<ServerProfile?>> restoreSession() async {
    final activeId = await _storage.getActiveProfileId();
    if (activeId == null || activeId.isEmpty) {
      return const Success<ServerProfile?>(null);
    }

    final profiles = await _storage.loadProfiles();
    ServerProfile? activeProfile;
    for (final profile in profiles) {
      if (profile.id == activeId) {
        activeProfile = profile;
        break;
      }
    }
    if (activeProfile == null) {
      return const Success<ServerProfile?>(null);
    }

    final savedSessionId = await _storage.readSessionId(activeProfile.id);
    if (savedSessionId != null && savedSessionId.isNotEmpty) {
      _rpcClient.configure(
        baseUrl: activeProfile.normalizedUrl,
        sessionId: savedSessionId,
      );
      await _startRealtimeAndPush(activeProfile, savedSessionId);
      return Success<ServerProfile?>(activeProfile);
    }

    final savedSecret = await _storage.readSecret(activeProfile.id);
    if (savedSecret == null || savedSecret.isEmpty) {
      return const Success<ServerProfile?>(null);
    }

    final loginResult = await login(
      serverUrl: activeProfile.serverUrl,
      database: activeProfile.database,
      username: activeProfile.username,
      secret: savedSecret,
      authMode: activeProfile.authMode,
    );
    return loginResult.when(
      success: (outcome) => Success<ServerProfile?>(outcome.profile),
      failure: (message, error) =>
          Failure<ServerProfile?>(message, error: error),
    );
  }

  Future<Result<LoginOutcome>> login({
    required String serverUrl,
    required String database,
    required String username,
    required String secret,
    required AuthMode authMode,
  }) async {
    final authResult = await _rpcClient.authenticate(
      serverUrl: serverUrl,
      db: database,
      username: username,
      secret: secret,
    );

    return authResult.when(
      success: (session) async {
        final profileId = _buildProfileId(
          session.serverUrl,
          session.database,
          session.username,
        );
        final profile = ServerProfile(
          id: profileId,
          serverUrl: session.serverUrl,
          database: session.database,
          username: session.username,
          authMode: authMode,
          uid: session.uid,
          partnerId: session.partnerId,
        );

        await _storage.saveProfile(
          profile,
          secret: secret,
          sessionId: session.sessionId,
        );
        await _storage.setActiveProfileId(profile.id);

        await _startRealtimeAndPush(profile, session.sessionId);

        final healthResult = await _rpcClient.checkAddonHealth();
        final addonHealthy = healthResult.dataOrNull ?? false;
        final addonWarning = switch (healthResult) {
          Failure<bool>(:final message) => message,
          Success<bool>(data: false) =>
            'El módulo odoo_connect no respondió correctamente.',
          Success<bool>(data: true) => null,
        };

        return Success<LoginOutcome>(
          LoginOutcome(
            profile: profile,
            addonHealthy: addonHealthy,
            addonWarning: addonWarning,
          ),
        );
      },
      failure: (message, error) => Failure<LoginOutcome>(message, error: error),
    );
  }

  Future<Result<LoginOutcome>> switchProfile(ServerProfile profile) async {
    final savedSecret = await _storage.readSecret(profile.id);
    if (savedSecret == null || savedSecret.isEmpty) {
      return const Failure<LoginOutcome>(
        'Ingresa tu contraseña o clave API para entrar con este perfil.',
        code: 'credentials_required',
      );
    }

    await _unregisterCurrentDevice();
    await _webSocketService.disconnect();

    return login(
      serverUrl: profile.serverUrl,
      database: profile.database,
      username: profile.username,
      secret: savedSecret,
      authMode: profile.authMode,
    );
  }

  Future<void> deleteProfile(String profileId) async {
    await _storage.deleteProfile(profileId);
    await _cacheService.clearProfileData(profileId);
  }

  Future<void> logout(String? activeProfileId) async {
    await _unregisterCurrentDevice();
    await _webSocketService.disconnect();
    _rpcClient.clearSession();
    await _storage.setActiveProfileId(null);
    if (activeProfileId != null && activeProfileId.isNotEmpty) {
      await _storage.clearSecret(activeProfileId);
      await _storage.clearSessionId(activeProfileId);
      await _cacheService.clearProfileData(activeProfileId);
    }
  }

  Future<Result<bool>> checkAddonHealth() {
    return _rpcClient.checkAddonHealth();
  }

  Future<Result<void>> syncPushToken() async {
    final token = await _pushService.fetchToken();
    if (token == null || token.isEmpty) {
      return const Failure<void>(
        'El token de notificaciones de Firebase no está disponible en este dispositivo.',
      );
    }
    return _rpcClient.registerDevice(
      fcmToken: token,
      platform: _pushService.platformName,
      deviceName: _pushService.defaultDeviceName,
    );
  }

  Future<bool> isNotificationSoundEnabled() async {
    final enabled = await _storage.isNotificationSoundEnabled();
    _pushService.setSoundEnabled(enabled);
    return enabled;
  }

  Future<void> setNotificationSoundEnabled(bool enabled) async {
    await _storage.setNotificationSoundEnabled(enabled);
    _pushService.setSoundEnabled(enabled);
  }

  Future<void> _startRealtimeAndPush(
    ServerProfile profile,
    String sessionId,
  ) async {
    final soundEnabled = await _storage.isNotificationSoundEnabled();
    _pushService.setSoundEnabled(soundEnabled);
    _pushService.setTokenRefreshCallback((newToken) async {
      if (_rpcClient.isConfigured) {
        await _rpcClient.registerDevice(
          fcmToken: newToken,
          platform: _pushService.platformName,
          deviceName: _pushService.defaultDeviceName,
        );
      }
    });

    await _webSocketService.connect(
      baseUrl: profile.normalizedUrl,
      sessionId: sessionId,
    );

    final token = _pushService.currentToken ?? await _pushService.fetchToken();
    if (token != null && token.isNotEmpty) {
      await _rpcClient.registerDevice(
        fcmToken: token,
        platform: _pushService.platformName,
        deviceName: _pushService.defaultDeviceName,
      );
    }
  }

  Future<void> _unregisterCurrentDevice() async {
    final token = _pushService.currentToken;
    if (token != null && token.isNotEmpty && _rpcClient.isConfigured) {
      await _rpcClient.unregisterDevice(fcmToken: token);
    }
  }

  String _buildProfileId(String serverUrl, String database, String username) {
    final raw = '${ServerProfile.normalizeUrl(serverUrl)}|$database|$username';
    return raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_|.-]'), '_');
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    rpcClient: ref.watch(odooRpcClientProvider),
    storage: ref.watch(secureProfileStorageProvider),
    webSocketService: ref.watch(odooWebSocketServiceProvider),
    pushService: ref.watch(pushNotificationServiceProvider),
    cacheService: ref.watch(offlineCacheServiceProvider),
  );
});
