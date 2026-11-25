import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/server_profile.dart';

/// Persists non-sensitive profile metadata in [SharedPreferences] and secrets
/// (`secret` password/API key and `session_id`) in [FlutterSecureStorage].
class SecureProfileStorage {
  SecureProfileStorage({
    FlutterSecureStorage? secureStorage,
    Future<SharedPreferences> Function()? prefsFactory,
  })  : _secureStorage = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            ),
        _prefsFactory = prefsFactory ?? SharedPreferences.getInstance;

  static const String _profilesKey = 'odoo_connect_profiles_v1';
  static const String _activeProfileIdKey = 'odoo_connect_active_profile_v1';
  static const String _soundEnabledKey = 'odoo_connect_sound_enabled_v1';

  final FlutterSecureStorage _secureStorage;
  final Future<SharedPreferences> Function() _prefsFactory;

  String _secretKey(String profileId) => 'odoo_connect_secret_$profileId';
  String _sessionKey(String profileId) => 'odoo_connect_session_$profileId';

  Future<List<ServerProfile>> loadProfiles() async {
    final prefs = await _prefsFactory();
    final raw = prefs.getString(_profilesKey);
    if (raw == null || raw.isEmpty) {
      return const <ServerProfile>[];
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) {
        return const <ServerProfile>[];
      }
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(ServerProfile.fromJson)
          .toList(growable: false);
    } catch (_) {
      return const <ServerProfile>[];
    }
  }

  Future<void> saveProfile(
    ServerProfile profile, {
    String? secret,
    String? sessionId,
  }) async {
    final existing = await loadProfiles();
    final updated = <ServerProfile>[
      for (final item in existing)
        if (item.id != profile.id) item,
      profile,
    ];
    final prefs = await _prefsFactory();
    await prefs.setString(
      _profilesKey,
      jsonEncode(updated.map((p) => p.toJson()).toList(growable: false)),
    );

    if (secret != null && secret.isNotEmpty) {
      await _secureStorage.write(key: _secretKey(profile.id), value: secret);
    }
    if (sessionId != null && sessionId.isNotEmpty) {
      await _secureStorage.write(
        key: _sessionKey(profile.id),
        value: sessionId,
      );
    }
  }

  Future<void> deleteProfile(String profileId) async {
    final existing = await loadProfiles();
    final updated = existing
        .where((p) => p.id != profileId)
        .toList(growable: false);

    final prefs = await _prefsFactory();
    await prefs.setString(
      _profilesKey,
      jsonEncode(updated.map((p) => p.toJson()).toList(growable: false)),
    );

    final activeId = prefs.getString(_activeProfileIdKey);
    if (activeId == profileId) {
      await prefs.remove(_activeProfileIdKey);
    }

    await _secureStorage.delete(key: _secretKey(profileId));
    await _secureStorage.delete(key: _sessionKey(profileId));
  }

  Future<String?> getActiveProfileId() async {
    final prefs = await _prefsFactory();
    return prefs.getString(_activeProfileIdKey);
  }

  Future<void> setActiveProfileId(String? profileId) async {
    final prefs = await _prefsFactory();
    if (profileId == null || profileId.isEmpty) {
      await prefs.remove(_activeProfileIdKey);
    } else {
      await prefs.setString(_activeProfileIdKey, profileId);
    }
  }

  Future<String?> readSecret(String profileId) {
    return _secureStorage.read(key: _secretKey(profileId));
  }

  Future<String?> readSessionId(String profileId) {
    return _secureStorage.read(key: _sessionKey(profileId));
  }

  Future<void> saveSessionId(String profileId, String sessionId) {
    return _secureStorage.write(
      key: _sessionKey(profileId),
      value: sessionId,
    );
  }

  Future<void> clearSecret(String profileId) {
    return _secureStorage.delete(key: _secretKey(profileId));
  }

  Future<void> clearSessionId(String profileId) {
    return _secureStorage.delete(key: _sessionKey(profileId));
  }

  Future<bool> isNotificationSoundEnabled() async {
    final prefs = await _prefsFactory();
    return prefs.getBool(_soundEnabledKey) ?? true;
  }

  Future<void> setNotificationSoundEnabled(bool enabled) async {
    final prefs = await _prefsFactory();
    await prefs.setBool(_soundEnabledKey, enabled);
  }
}

final secureProfileStorageProvider = Provider<SecureProfileStorage>((ref) {
  return SecureProfileStorage();
});
