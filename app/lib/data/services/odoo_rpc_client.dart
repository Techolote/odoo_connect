import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../models/odoo_channel.dart';
import '../models/odoo_message.dart';
import '../models/server_profile.dart';

/// Immutable result returned upon successful Odoo 18 authentication.
@immutable
class OdooAuthSession {
  const OdooAuthSession({
    required this.uid,
    required this.partnerId,
    required this.sessionId,
    required this.username,
    required this.database,
    required this.serverUrl,
  });

  final int uid;
  final int? partnerId;
  final String sessionId;
  final String username;
  final String database;
  final String serverUrl;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OdooAuthSession &&
        other.uid == uid &&
        other.partnerId == partnerId &&
        other.sessionId == sessionId &&
        other.username == username &&
        other.database == database &&
        other.serverUrl == serverUrl;
  }

  @override
  int get hashCode => Object.hash(
        uid,
        partnerId,
        sessionId,
        username,
        database,
        serverUrl,
      );
}

/// Dio-based JSON-RPC client for Odoo 18 Discuss and the `odoo_connect` addon.
class OdooRpcClient {
  OdooRpcClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20),
                headers: const <String, String>{
                  'Content-Type': 'application/json',
                  'Accept': 'application/json',
                },
              ),
            );

  final Dio _dio;
  String _baseUrl = '';
  String _sessionId = '';
  int _rpcId = 0;

  String get baseUrl => _baseUrl;
  String get sessionId => _sessionId;
  bool get isConfigured => _baseUrl.isNotEmpty && _sessionId.isNotEmpty;

  Map<String, String> get authHeaders {
    if (_sessionId.isEmpty) {
      return const <String, String>{};
    }
    return <String, String>{'Cookie': 'session_id=$_sessionId'};
  }

  String attachmentContentUrl(int attachmentId) {
    return '$_baseUrl/web/content/$attachmentId';
  }

  void configure({required String baseUrl, required String sessionId}) {
    _baseUrl = ServerProfile.normalizeUrl(baseUrl);
    _sessionId = sessionId;
  }

  void clearSession() {
    _sessionId = '';
  }

  Future<Result<OdooAuthSession>> authenticate({
    required String serverUrl,
    required String db,
    required String username,
    required String secret,
  }) async {
    final normalizedUrl = ServerProfile.normalizeUrl(serverUrl);
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$normalizedUrl/web/session/authenticate',
        data: _jsonRpcBody(<String, dynamic>{
          'db': db.trim(),
          'login': username.trim(),
          'password': secret,
        }),
      );

      final data = response.data;
      if (data == null) {
        return const Failure<OdooAuthSession>(
          'Empty response from Odoo server.',
        );
      }

      final rpcError = _extractRpcError(data);
      if (rpcError != null) {
        return Failure<OdooAuthSession>(rpcError, code: 'rpc_error');
      }

      final result = data['result'];
      if (result is! Map<String, dynamic>) {
        return const Failure<OdooAuthSession>(
          'Invalid credentials or database name.',
          code: 'invalid_credentials',
        );
      }

      final uid = (result['uid'] as num?)?.toInt();
      if (uid == null || uid <= 0) {
        return const Failure<OdooAuthSession>(
          'Invalid credentials or database name.',
          code: 'invalid_credentials',
        );
      }

      final sessionId = _extractSessionId(response.headers, result);
      if (sessionId.isEmpty) {
        return const Failure<OdooAuthSession>(
          'Authentication succeeded but no session cookie was returned.',
          code: 'missing_session',
        );
      }

      final partnerId = (result['partner_id'] as num?)?.toInt();
      configure(baseUrl: normalizedUrl, sessionId: sessionId);

      return Success<OdooAuthSession>(
        OdooAuthSession(
          uid: uid,
          partnerId: partnerId,
          sessionId: sessionId,
          username: username.trim(),
          database: db.trim(),
          serverUrl: normalizedUrl,
        ),
      );
    } on DioException catch (e) {
      return Failure<OdooAuthSession>(_mapDioError(e), error: e);
    } catch (e) {
      return Failure<OdooAuthSession>(
        'Unexpected error while authenticating.',
        error: e,
      );
    }
  }

  Future<Result<bool>> checkAddonHealth() async {
    if (_baseUrl.isEmpty) {
      return const Failure<bool>('Odoo server URL is not configured.');
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$_baseUrl/odoo_connect/health',
        data: _jsonRpcBody(const <String, dynamic>{}),
        options: Options(headers: authHeaders),
      );
      final data = response.data;
      if (data == null) {
        return const Success<bool>(false);
      }
      final rpcError = _extractRpcError(data);
      if (rpcError != null) {
        return Failure<bool>(rpcError, code: 'addon_error');
      }
      final result = data['result'];
      if (result is Map<String, dynamic>) {
        final status = result['status'];
        return Success<bool>(status == 'ok' || result['ok'] == true);
      }
      return Success<bool>(result == true);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return const Failure<bool>(
          'The odoo_connect addon is not installed on this Odoo server.',
          code: 'addon_missing',
        );
      }
      return Failure<bool>(_mapDioError(e), error: e);
    } catch (e) {
      return Failure<bool>('Unable to verify addon health.', error: e);
    }
  }

  Future<Result<void>> registerDevice({
    required String fcmToken,
    required String platform,
    required String deviceName,
  }) async {
    if (!isConfigured) {
      return const Failure<void>('Not authenticated.');
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$_baseUrl/odoo_connect/device/register',
        data: _jsonRpcBody(<String, dynamic>{
          'fcm_token': fcmToken,
          'platform': platform,
          'device_name': deviceName,
        }),
        options: Options(headers: authHeaders),
      );
      final rpcError = _extractRpcError(response.data);
      if (rpcError != null) {
        return Failure<void>(rpcError, code: 'rpc_error');
      }
      return const Success<void>(null);
    } on DioException catch (e) {
      return Failure<void>(_mapDioError(e), error: e);
    } catch (e) {
      return Failure<void>('Failed to register device for push.', error: e);
    }
  }

  Future<Result<void>> unregisterDevice({required String fcmToken}) async {
    if (!isConfigured) {
      return const Failure<void>('Not authenticated.');
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$_baseUrl/odoo_connect/device/unregister',
        data: _jsonRpcBody(<String, dynamic>{'fcm_token': fcmToken}),
        options: Options(headers: authHeaders),
      );
      final rpcError = _extractRpcError(response.data);
      if (rpcError != null) {
        return Failure<void>(rpcError, code: 'rpc_error');
      }
      return const Success<void>(null);
    } on DioException catch (e) {
      return Failure<void>(_mapDioError(e), error: e);
    } catch (e) {
      return Failure<void>('Failed to unregister device.', error: e);
    }
  }

  Future<Result<List<OdooChannel>>> fetchChannels() async {
    final result = await _callKw(
      model: 'discuss.channel',
      method: 'search_read',
      args: const <dynamic>[<dynamic>[]],
      kwargs: const <String, dynamic>{
        'fields': <String>[
          'id',
          'name',
          'channel_type',
          'description',
          'last_interest_dt',
          'write_date',
        ],
        'order': 'last_interest_dt desc, write_date desc',
        'limit': 100,
      },
    );

    return result.when(
      success: (dynamic data) {
        if (data is! List<dynamic>) {
          return const Success<List<OdooChannel>>(<OdooChannel>[]);
        }
        final channels = data
            .whereType<Map<String, dynamic>>()
            .map(OdooChannel.fromJson)
            .toList(growable: false);
        return Success<List<OdooChannel>>(channels);
      },
      failure: (message, error) => Failure<List<OdooChannel>>(
        message,
        error: error,
      ),
    );
  }

  Future<Result<List<OdooMessage>>> fetchMessages(
    int channelId, {
    int limit = 30,
    int? beforeId,
  }) async {
    final domain = <dynamic>[
      const <dynamic>['model', '=', 'discuss.channel'],
      <dynamic>['res_id', '=', channelId],
      const <dynamic>['message_type', 'in', <String>['comment', 'notification']],
    ];
    if (beforeId != null) {
      domain.add(<dynamic>['id', '<', beforeId]);
    }

    final result = await _callKw(
      model: 'mail.message',
      method: 'search_read',
      args: <dynamic>[domain],
      kwargs: <String, dynamic>{
        'fields': const <String>[
          'id',
          'res_id',
          'author_id',
          'email_from',
          'body',
          'date',
          'attachment_ids',
        ],
        'order': 'id desc',
        'limit': limit,
      },
    );

    return result.when(
      success: (dynamic data) {
        if (data is! List<dynamic>) {
          return const Success<List<OdooMessage>>(<OdooMessage>[]);
        }
        final messages = data
            .whereType<Map<String, dynamic>>()
            .map(
              (json) => OdooMessage.fromJson(json, fallbackChannelId: channelId),
            )
            .toList(growable: false)
            .reversed
            .toList(growable: false);
        return Success<List<OdooMessage>>(messages);
      },
      failure: (message, error) => Failure<List<OdooMessage>>(
        message,
        error: error,
      ),
    );
  }

  Future<Result<int>> postMessage(
    int channelId,
    String body, {
    List<int> attachmentIds = const <int>[],
  }) async {
    final kwargs = <String, dynamic>{
      'body': body,
      'message_type': 'comment',
      'subtype_xmlid': 'mail.mt_comment',
    };
    if (attachmentIds.isNotEmpty) {
      kwargs['attachment_ids'] = attachmentIds;
    }

    final result = await _callKw(
      model: 'discuss.channel',
      method: 'message_post',
      args: <dynamic>[
        <int>[channelId],
      ],
      kwargs: kwargs,
    );

    return result.when(
      success: (dynamic data) {
        if (data is num) {
          return Success<int>(data.toInt());
        }
        if (data is Map<String, dynamic> && data['id'] is num) {
          return Success<int>((data['id'] as num).toInt());
        }
        return const Success<int>(0);
      },
      failure: (message, error) => Failure<int>(message, error: error),
    );
  }

  Future<Result<int>> uploadAttachment({
    required int channelId,
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final result = await _callKw(
      model: 'ir.attachment',
      method: 'create',
      args: <dynamic>[
        <String, dynamic>{
          'name': filename,
          'datas': base64Encode(bytes),
          'mimetype': mimeType,
          'res_model': 'discuss.channel',
          'res_id': channelId,
        },
      ],
      kwargs: const <String, dynamic>{},
    );

    return result.when(
      success: (dynamic data) {
        if (data is num) {
          return Success<int>(data.toInt());
        }
        if (data is List<dynamic> && data.isNotEmpty && data.first is num) {
          return Success<int>((data.first as num).toInt());
        }
        return const Failure<int>('Attachment upload returned an invalid ID.');
      },
      failure: (message, error) => Failure<int>(message, error: error),
    );
  }

  Future<Result<dynamic>> _callKw({
    required String model,
    required String method,
    required List<dynamic> args,
    required Map<String, dynamic> kwargs,
  }) async {
    if (!isConfigured) {
      return const Failure<dynamic>('Not authenticated.', code: 'unauthenticated');
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$_baseUrl/web/dataset/call_kw/$model/$method',
        data: _jsonRpcBody(<String, dynamic>{
          'model': model,
          'method': method,
          'args': args,
          'kwargs': kwargs,
        }),
        options: Options(headers: authHeaders),
      );

      final data = response.data;
      if (data == null) {
        return const Failure<dynamic>('Empty response from Odoo.');
      }

      final rpcError = _extractRpcError(data);
      if (rpcError != null) {
        return Failure<dynamic>(rpcError, code: 'rpc_error');
      }

      return Success<dynamic>(data['result']);
    } on DioException catch (e) {
      return Failure<dynamic>(_mapDioError(e), error: e);
    } catch (e) {
      return Failure<dynamic>('Unexpected network error.', error: e);
    }
  }

  Map<String, dynamic> _jsonRpcBody(Map<String, dynamic> params) {
    _rpcId += 1;
    return <String, dynamic>{
      'jsonrpc': '2.0',
      'method': 'call',
      'params': params,
      'id': _rpcId,
    };
  }

  String _extractSessionId(Headers headers, Map<String, dynamic> result) {
    final cookies = headers['set-cookie'] ?? const <String>[];
    for (final cookie in cookies) {
      final match = RegExp(r'session_id=([^;]+)').firstMatch(cookie);
      if (match != null && match.group(1) != null) {
        return match.group(1)!;
      }
    }
    final bodySessionId = result['session_id'];
    if (bodySessionId is String && bodySessionId.isNotEmpty) {
      return bodySessionId;
    }
    return '';
  }

  String? _extractRpcError(Map<String, dynamic>? data) {
    if (data == null) return null;
    final error = data['error'];
    if (error is! Map<String, dynamic>) return null;
    final errorData = error['data'];
    if (errorData is Map<String, dynamic>) {
      final message = errorData['message'];
      if (message is String && message.isNotEmpty) {
        return message;
      }
    }
    final message = error['message'];
    if (message is String && message.isNotEmpty) {
      return message;
    }
    return 'Odoo RPC error.';
  }

  String _mapDioError(DioException error) {
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout =>
        'Connection timed out. Please verify the Odoo server URL.',
      DioExceptionType.connectionError =>
        'Unable to reach the Odoo server. Check your network connection.',
      DioExceptionType.badResponse => switch (error.response?.statusCode) {
          401 || 403 => 'Session expired or access denied.',
          404 => 'Requested Odoo endpoint was not found.',
          final int code when code >= 500 => 'Odoo server error ($code).',
          final int? code => 'Server responded with status ${code ?? 'error'}.',
        },
      _ => 'Network request failed.',
    };
  }
}

final dioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: const <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
    ),
  );
});

final odooRpcClientProvider = Provider<OdooRpcClient>((ref) {
  return OdooRpcClient(dio: ref.watch(dioProvider));
});
