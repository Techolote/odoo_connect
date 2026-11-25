import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Immutable white-label configuration loaded from `--dart-define` with
/// optional fallback to `flutter_dotenv`.
@immutable
class AppConfig {
  const AppConfig({
    required this.appName,
    required this.defaultOdooUrl,
    required this.defaultOdooDb,
    required this.enableVoip,
    required this.primaryColorHex,
    required this.webrtcSignalingUrl,
  });

  factory AppConfig.fromEnvironment() {
    const defineAppName = String.fromEnvironment('APP_NAME');
    const defineOdooUrl = String.fromEnvironment('DEFAULT_ODOO_URL');
    const defineOdooDb = String.fromEnvironment('DEFAULT_ODOO_DB');
    const defineEnableVoip = String.fromEnvironment('ENABLE_VOIP');
    const definePrimaryColor = String.fromEnvironment('PRIMARY_COLOR_HEX');
    const defineSignalingUrl = String.fromEnvironment('WEBRTC_SIGNALING_URL');

    final appName = _resolveString(
      defineAppName,
      'APP_NAME',
      fallback: 'Odoo Connect',
    );
    final defaultOdooUrl = _resolveString(
      defineOdooUrl,
      'DEFAULT_ODOO_URL',
      fallback: '',
    );
    final defaultOdooDb = _resolveString(
      defineOdooDb,
      'DEFAULT_ODOO_DB',
      fallback: '',
    );
    final enableVoipRaw = _resolveString(
      defineEnableVoip,
      'ENABLE_VOIP',
      fallback: 'false',
    );
    final primaryColorHex = _resolveString(
      definePrimaryColor,
      'PRIMARY_COLOR_HEX',
      fallback: '#714B67',
    );
    final webrtcSignalingUrl = _resolveString(
      defineSignalingUrl,
      'WEBRTC_SIGNALING_URL',
      fallback: '',
    );

    return AppConfig(
      appName: appName,
      defaultOdooUrl: defaultOdooUrl,
      defaultOdooDb: defaultOdooDb,
      enableVoip: enableVoipRaw.toLowerCase() == 'true',
      primaryColorHex: primaryColorHex,
      webrtcSignalingUrl: webrtcSignalingUrl,
    );
  }

  final String appName;
  final String defaultOdooUrl;
  final String defaultOdooDb;
  final bool enableVoip;
  final String primaryColorHex;
  final String webrtcSignalingUrl;

  bool get hasDefaultServer =>
      defaultOdooUrl.trim().isNotEmpty && defaultOdooDb.trim().isNotEmpty;

  Color get primarySeedColor => _parseHexColor(primaryColorHex);

  static String _resolveString(
    String dartDefineValue,
    String envKey, {
    required String fallback,
  }) {
    if (dartDefineValue.isNotEmpty) {
      return dartDefineValue;
    }
    try {
      final envValue = dotenv.maybeGet(envKey);
      if (envValue != null && envValue.trim().isNotEmpty) {
        return envValue.trim();
      }
    } catch (_) {
      // dotenv may not be loaded in tests or when no .env asset is bundled.
    }
    return fallback;
  }

  static Color _parseHexColor(String hex) {
    final cleaned = hex.replaceAll('#', '').trim();
    final buffer = StringBuffer();
    if (cleaned.length == 6) {
      buffer.write('FF');
    }
    buffer.write(cleaned);
    final parsed = int.tryParse(buffer.toString(), radix: 16);
    if (parsed == null) {
      return const Color(0xFF714B67);
    }
    return Color(parsed);
  }

  AppConfig copyWith({
    String? appName,
    String? defaultOdooUrl,
    String? defaultOdooDb,
    bool? enableVoip,
    String? primaryColorHex,
    String? webrtcSignalingUrl,
  }) {
    return AppConfig(
      appName: appName ?? this.appName,
      defaultOdooUrl: defaultOdooUrl ?? this.defaultOdooUrl,
      defaultOdooDb: defaultOdooDb ?? this.defaultOdooDb,
      enableVoip: enableVoip ?? this.enableVoip,
      primaryColorHex: primaryColorHex ?? this.primaryColorHex,
      webrtcSignalingUrl: webrtcSignalingUrl ?? this.webrtcSignalingUrl,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppConfig &&
        other.appName == appName &&
        other.defaultOdooUrl == defaultOdooUrl &&
        other.defaultOdooDb == defaultOdooDb &&
        other.enableVoip == enableVoip &&
        other.primaryColorHex == primaryColorHex &&
        other.webrtcSignalingUrl == webrtcSignalingUrl;
  }

  @override
  int get hashCode => Object.hash(
        appName,
        defaultOdooUrl,
        defaultOdooDb,
        enableVoip,
        primaryColorHex,
        webrtcSignalingUrl,
      );
}

final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});
