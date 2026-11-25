import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/odoo_channel.dart';
import '../models/odoo_message.dart';

/// Encrypted Hive-backed local cache for channels, messages, and pending
/// offline outgoing messages so the app remains responsive without connectivity.
class OfflineCacheService {
  OfflineCacheService({FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const String _channelsBoxName = 'odoo_connect_channels_v1';
  static const String _messagesBoxName = 'odoo_connect_messages_v1';
  static const String _pendingBoxName = 'odoo_connect_pending_v1';
  static const String _hiveKeyStorageName = 'odoo_connect_hive_aes_key_v1';

  final FlutterSecureStorage _secureStorage;

  Box<String>? _channelsBox;
  Box<String>? _messagesBox;
  Box<String>? _pendingBox;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    try {
      await Hive.initFlutter();
      final encryptionKey = await _loadOrCreateEncryptionKey();
      final cipher = HiveAesCipher(encryptionKey);
      _channelsBox = await Hive.openBox<String>(
        _channelsBoxName,
        encryptionCipher: cipher,
      );
      _messagesBox = await Hive.openBox<String>(
        _messagesBoxName,
        encryptionCipher: cipher,
      );
      _pendingBox = await Hive.openBox<String>(
        _pendingBoxName,
        encryptionCipher: cipher,
      );
      _initialized = true;
    } catch (_) {
      // Allow graceful degradation in environments without local storage.
    }
  }

  Future<List<int>> _loadOrCreateEncryptionKey() async {
    final stored = await _secureStorage.read(key: _hiveKeyStorageName);
    if (stored != null && stored.isNotEmpty) {
      final decoded = base64Url.decode(stored);
      if (decoded.length == 32) {
        return decoded;
      }
    }
    final generated = Hive.generateSecureKey();
    await _secureStorage.write(
      key: _hiveKeyStorageName,
      value: base64UrlEncode(generated),
    );
    return generated;
  }

  Future<void> clearProfileData(String profileId) async {
    if (profileId.isEmpty) return;
    await _channelsBox?.delete(profileId);
    await _pendingBox?.delete(profileId);

    final messagesBox = _messagesBox;
    if (messagesBox != null) {
      final prefix = '${profileId}_';
      final keysToDelete = messagesBox.keys
          .where((dynamic key) => key is String && key.startsWith(prefix))
          .toList(growable: false);
      if (keysToDelete.isNotEmpty) {
        await messagesBox.deleteAll(keysToDelete);
      }
    }
  }

  Future<void> cacheChannels(
    String profileId,
    List<OdooChannel> channels,
  ) async {
    final box = _channelsBox;
    if (box == null) return;
    final payload = jsonEncode(
      channels.map((c) => c.toJson()).toList(growable: false),
    );
    await box.put(profileId, payload);
  }

  List<OdooChannel> getCachedChannels(String profileId) {
    final box = _channelsBox;
    if (box == null) return const <OdooChannel>[];
    final raw = box.get(profileId);
    if (raw == null || raw.isEmpty) return const <OdooChannel>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const <OdooChannel>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(OdooChannel.fromJson)
          .toList(growable: false);
    } catch (_) {
      return const <OdooChannel>[];
    }
  }

  Future<void> cacheMessages(
    String profileId,
    int channelId,
    List<OdooMessage> messages,
  ) async {
    final box = _messagesBox;
    if (box == null) return;
    final key = '${profileId}_$channelId';
    final payload = jsonEncode(
      messages.map((m) => m.toJson()).toList(growable: false),
    );
    await box.put(key, payload);
  }

  List<OdooMessage> getCachedMessages(String profileId, int channelId) {
    final box = _messagesBox;
    if (box == null) return const <OdooMessage>[];
    final key = '${profileId}_$channelId';
    final raw = box.get(key);
    if (raw == null || raw.isEmpty) return const <OdooMessage>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const <OdooMessage>[];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(
            (json) => OdooMessage.fromJson(json, fallbackChannelId: channelId),
          )
          .toList(growable: false);
    } catch (_) {
      return const <OdooMessage>[];
    }
  }

  Future<void> enqueuePendingMessage(
    String profileId,
    OdooMessage message,
  ) async {
    final box = _pendingBox;
    if (box == null) return;
    final current = getPendingMessages(profileId);
    final updated = <OdooMessage>[
      ...current,
      message.copyWith(isPendingOffline: true),
    ];
    await box.put(
      profileId,
      jsonEncode(updated.map((m) => m.toJson()).toList(growable: false)),
    );
  }

  List<OdooMessage> getPendingMessages(String profileId, {int? channelId}) {
    final box = _pendingBox;
    if (box == null) return const <OdooMessage>[];
    final raw = box.get(profileId);
    if (raw == null || raw.isEmpty) return const <OdooMessage>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const <OdooMessage>[];
      final all = decoded
          .whereType<Map<String, dynamic>>()
          .map(OdooMessage.fromJson)
          .toList(growable: false);
      if (channelId == null) return all;
      return all.where((m) => m.channelId == channelId).toList(growable: false);
    } catch (_) {
      return const <OdooMessage>[];
    }
  }

  Future<void> removePendingMessage(
    String profileId,
    int localMessageId,
  ) async {
    final box = _pendingBox;
    if (box == null) return;
    final current = getPendingMessages(profileId);
    final updated = current
        .where((m) => m.id != localMessageId)
        .toList(growable: false);
    await box.put(
      profileId,
      jsonEncode(updated.map((m) => m.toJson()).toList(growable: false)),
    );
  }
}

final offlineCacheServiceProvider = Provider<OfflineCacheService>((ref) {
  return OfflineCacheService();
});
