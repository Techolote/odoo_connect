import 'package:flutter/foundation.dart';

enum AuthMode {
  password,
  apiKey;

  static AuthMode fromName(String? value) {
    return switch (value) {
      'apiKey' => AuthMode.apiKey,
      _ => AuthMode.password,
    };
  }
}

/// Non-sensitive metadata for a saved Odoo 18 server profile.
/// Secrets (password / API key and session_id) are stored exclusively in
/// `FlutterSecureStorage`, never serialized into this JSON payload.
@immutable
class ServerProfile {
  const ServerProfile({
    required this.id,
    required this.serverUrl,
    required this.database,
    required this.username,
    required this.authMode,
    this.uid,
    this.partnerId,
  });

  factory ServerProfile.fromJson(Map<String, dynamic> json) {
    return ServerProfile(
      id: (json['id'] as String?) ?? '',
      serverUrl: (json['serverUrl'] as String?) ?? '',
      database: (json['database'] as String?) ?? '',
      username: (json['username'] as String?) ?? '',
      authMode: AuthMode.fromName(json['authMode'] as String?),
      uid: (json['uid'] as num?)?.toInt(),
      partnerId: (json['partnerId'] as num?)?.toInt(),
    );
  }

  final String id;
  final String serverUrl;
  final String database;
  final String username;
  final AuthMode authMode;
  final int? uid;
  final int? partnerId;

  String get normalizedUrl => normalizeUrl(serverUrl);

  bool get isInsecureConnection => isInsecureUrl(serverUrl);

  String get displayLabel => '$username@$database';

  static String normalizeUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static bool isInsecureUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    final isLocalHost = host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '10.0.2.2' ||
        host.startsWith('192.168.') ||
        host.startsWith('10.');
    return uri.scheme.toLowerCase() == 'http' || isLocalHost;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'serverUrl': normalizedUrl,
      'database': database,
      'username': username,
      'authMode': authMode.name,
      'uid': uid,
      'partnerId': partnerId,
    };
  }

  ServerProfile copyWith({
    String? id,
    String? serverUrl,
    String? database,
    String? username,
    AuthMode? authMode,
    int? uid,
    int? partnerId,
  }) {
    return ServerProfile(
      id: id ?? this.id,
      serverUrl: serverUrl ?? this.serverUrl,
      database: database ?? this.database,
      username: username ?? this.username,
      authMode: authMode ?? this.authMode,
      uid: uid ?? this.uid,
      partnerId: partnerId ?? this.partnerId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ServerProfile &&
        other.id == id &&
        other.serverUrl == serverUrl &&
        other.database == database &&
        other.username == username &&
        other.authMode == authMode &&
        other.uid == uid &&
        other.partnerId == partnerId;
  }

  @override
  int get hashCode => Object.hash(
        id,
        serverUrl,
        database,
        username,
        authMode,
        uid,
        partnerId,
      );
}
