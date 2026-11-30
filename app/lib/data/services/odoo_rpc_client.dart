import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../models/odoo_attachment.dart';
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
          'El servidor de Odoo respondió vacío.',
        );
      }

      final rpcError = _extractRpcError(data);
      if (rpcError != null) {
        return Failure<OdooAuthSession>(rpcError, code: 'rpc_error');
      }

      final result = data['result'];
      if (result is! Map<String, dynamic>) {
        return const Failure<OdooAuthSession>(
          'Usuario, contraseña o base de datos incorrectos.',
          code: 'invalid_credentials',
        );
      }

      final uid = (result['uid'] as num?)?.toInt();
      if (uid == null || uid <= 0) {
        return const Failure<OdooAuthSession>(
          'Usuario, contraseña o base de datos incorrectos.',
          code: 'invalid_credentials',
        );
      }

      final sessionId = _extractSessionId(response.headers, result);
      if (sessionId.isEmpty) {
        return const Failure<OdooAuthSession>(
          'Se inició sesión, pero el servidor no devolvió la cookie de sesión.',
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
        'Error inesperado al iniciar sesión.',
        error: e,
      );
    }
  }

  Future<Result<bool>> checkAddonHealth() async {
    if (_baseUrl.isEmpty) {
      return const Failure<bool>('No se ha configurado la URL del servidor de Odoo.');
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
          'El módulo odoo_connect no está instalado en este servidor de Odoo.',
          code: 'addon_missing',
        );
      }
      return Failure<bool>(_mapDioError(e), error: e);
    } catch (e) {
      return Failure<bool>('No se pudo verificar el estado del módulo.', error: e);
    }
  }

  Future<Result<void>> registerDevice({
    required String fcmToken,
    required String platform,
    required String deviceName,
  }) async {
    if (!isConfigured) {
      return const Failure<void>('No has iniciado sesión.');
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
      return Failure<void>('No se pudo registrar el dispositivo para notificaciones.', error: e);
    }
  }

  Future<Result<void>> unregisterDevice({required String fcmToken}) async {
    if (!isConfigured) {
      return const Failure<void>('No has iniciado sesión.');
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
      return Failure<void>('No se pudo dar de baja el dispositivo.', error: e);
    }
  }

  /// Loads the conversations the current user is a member of, with what the
  /// list screen needs: display names, unread counters, mute state and the
  /// last message. Five small RPCs instead of one per channel.
  Future<Result<List<OdooChannel>>> fetchChannels() async {
    // 1. My memberships (pinned conversations only, like Odoo Discuss).
    final membershipsResult = await _callKw(
      model: 'discuss.channel.member',
      method: 'search_read',
      args: const <dynamic>[
        <dynamic>[
          <dynamic>['is_self', '=', true],
          <dynamic>['is_pinned', '=', true],
        ],
      ],
      kwargs: const <String, dynamic>{
        'fields': <String>[
          'channel_id',
          'message_unread_counter',
          'custom_channel_name',
          'custom_notifications',
          'mute_until_dt',
          'last_interest_dt',
        ],
        'limit': 300,
      },
    );
    if (membershipsResult case Failure<dynamic>(:final message, :final error)) {
      return Failure<List<OdooChannel>>(message, error: error);
    }
    final memberships = _records(membershipsResult.dataOrNull);
    final membershipByChannel = <int, Map<String, dynamic>>{
      for (final m in memberships)
        if (_many2oneId(m['channel_id']) case final int id) id: m,
    };
    if (membershipByChannel.isEmpty) {
      return const Success<List<OdooChannel>>(<OdooChannel>[]);
    }
    final channelIds = membershipByChannel.keys.toList(growable: false);

    // 2-4. Channel data, other members, and last message id per channel.
    final responses = await Future.wait(<Future<Result<dynamic>>>[
      _callKw(
        model: 'discuss.channel',
        method: 'read',
        args: <dynamic>[channelIds],
        kwargs: const <String, dynamic>{
          'fields': <String>[
            'name',
            'channel_type',
            'description',
            'last_interest_dt',
            'member_count',
          ],
        },
      ),
      _callKw(
        model: 'discuss.channel.member',
        method: 'search_read',
        args: <dynamic>[
          <dynamic>[
            <dynamic>['channel_id', 'in', channelIds],
            <dynamic>['channel_id.channel_type', 'in', <String>['chat', 'group']],
            <dynamic>['is_self', '=', false],
          ],
        ],
        kwargs: const <String, dynamic>{
          'fields': <String>['channel_id', 'partner_id'],
        },
      ),
      _callKw(
        model: 'mail.message',
        method: 'read_group',
        args: <dynamic>[
          <dynamic>[
            const <dynamic>['model', '=', 'discuss.channel'],
            <dynamic>['res_id', 'in', channelIds],
            const <dynamic>['message_type', 'in', <String>['comment', 'notification']],
          ],
          const <String>['id:max'],
          const <String>['res_id'],
        ],
        kwargs: const <String, dynamic>{'lazy': false},
      ),
    ]);
    if (responses.first case Failure<dynamic>(:final message, :final error)) {
      return Failure<List<OdooChannel>>(message, error: error);
    }
    final channelRecords = _records(responses[0].dataOrNull);
    // Optional enrichments: a failure only degrades names / previews.
    final otherMembers = _records(responses[1].dataOrNull);
    final lastMessageIds = <int>[
      for (final group in _records(responses[2].dataOrNull))
        if (group['id'] is num) (group['id'] as num).toInt(),
    ];

    // 5. The last messages themselves.
    final lastMessageByChannel = <int, Map<String, dynamic>>{};
    if (lastMessageIds.isNotEmpty) {
      final lastResult = await _callKw(
        model: 'mail.message',
        method: 'read',
        args: <dynamic>[lastMessageIds],
        kwargs: const <String, dynamic>{
          'fields': <String>['res_id', 'body', 'author_id', 'attachment_ids', 'date'],
        },
      );
      for (final msg in _records(lastResult.dataOrNull)) {
        if (msg['res_id'] is num) {
          lastMessageByChannel[(msg['res_id'] as num).toInt()] = msg;
        }
      }
    }

    final namesByChannel = <int, List<String>>{};
    final partnersByChannel = <int, List<int>>{};
    for (final member in otherMembers) {
      final channelId = _many2oneId(member['channel_id']);
      final partner = member['partner_id'];
      if (channelId == null || partner is! List<dynamic> || partner.length < 2) {
        continue;
      }
      namesByChannel.putIfAbsent(channelId, () => <String>[]).add('${partner[1]}');
      partnersByChannel
          .putIfAbsent(channelId, () => <int>[])
          .add((partner[0] as num).toInt());
    }

    final now = DateTime.now().toUtc();
    final channels = <OdooChannel>[];
    for (final record in channelRecords) {
      final id = (record['id'] as num).toInt();
      final membership = membershipByChannel[id] ?? const <String, dynamic>{};
      final lastMessage = lastMessageByChannel[id];

      final muteUntil = _parseUtc(membership['mute_until_dt']);
      final isMuted = membership['custom_notifications'] == 'no_notif' ||
          (muteUntil != null && muteUntil.isAfter(now));

      final lastAuthor = lastMessage?['author_id'];
      final lastAttachments = lastMessage?['attachment_ids'];
      final lastDate = (lastMessage?['date'] as String?) ??
          _stringOrNull(membership['last_interest_dt']) ??
          _stringOrNull(record['last_interest_dt']);

      channels.add(
        OdooChannel.fromJson(<String, dynamic>{
          ...record,
          'description': _stringOrNull(record['description']) ?? '',
          'custom_channel_name': membership['custom_channel_name'],
          'message_unread_counter': membership['message_unread_counter'],
          'is_muted': isMuted,
          'member_names': namesByChannel[id] ?? const <String>[],
          'member_partner_ids': partnersByChannel[id] ?? const <int>[],
          'last_message_preview': lastMessage != null
              ? (_stringOrNull(lastMessage['body']) ?? '')
              : '',
          'last_message_date': lastDate,
          'last_message_author_id':
              lastAuthor is List<dynamic> && lastAuthor.isNotEmpty ? lastAuthor[0] : null,
          'last_message_author_name':
              lastAuthor is List<dynamic> && lastAuthor.length > 1 ? '${lastAuthor[1]}' : '',
          'last_message_has_attachment':
              lastAttachments is List<dynamic> && lastAttachments.isNotEmpty,
        }),
      );
    }

    channels.sort((a, b) {
      final aDate = a.lastMessageDate;
      final bDate = b.lastMessageDate;
      if (aDate == null && bDate == null) return a.name.compareTo(b.name);
      if (aDate == null) return 1;
      if (bDate == null) return -1;
      return bDate.compareTo(aDate);
    });
    return Success<List<OdooChannel>>(List<OdooChannel>.unmodifiable(channels));
  }

  Future<Result<List<OdooMessage>>> fetchMessages(
    int channelId, {
    int limit = 30,
    int? beforeId,
    int? afterId,
  }) async {
    final domain = <dynamic>[
      const <dynamic>['model', '=', 'discuss.channel'],
      <dynamic>['res_id', '=', channelId],
      const <dynamic>['message_type', 'in', <String>['comment', 'notification']],
    ];
    if (beforeId != null) {
      domain.add(<dynamic>['id', '<', beforeId]);
    }
    if (afterId != null) {
      domain.add(<dynamic>['id', '>', afterId]);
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
          'message_type',
        ],
        'order': 'id desc',
        'limit': limit,
      },
    );
    if (result case Failure<dynamic>(:final message, :final error)) {
      return Failure<List<OdooMessage>>(message, error: error);
    }

    final records = _records(result.dataOrNull);
    final attachmentIds = <int>{
      for (final record in records)
        if (record['attachment_ids'] is List<dynamic>)
          ...(record['attachment_ids'] as List<dynamic>).whereType<num>().map((n) => n.toInt()),
    };
    final attachmentsById = await _fetchAttachments(attachmentIds.toList());

    final messages = records
        .map((json) {
          final ids = (json['attachment_ids'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<num>()
              .map((n) => n.toInt());
          return OdooMessage.fromJson(
            <String, dynamic>{
              ...json,
              'attachments': <Map<String, dynamic>>[
                for (final id in ids)
                  (attachmentsById[id] ?? OdooAttachment(id: id)).toJson(),
              ],
            },
            fallbackChannelId: channelId,
          );
        })
        .toList(growable: false)
        .reversed
        .toList(growable: false);
    return Success<List<OdooMessage>>(messages);
  }

  /// Marks a conversation as read up to [lastMessageId] (Odoo Discuss route),
  /// which resets the server-side unread counter for this user.
  Future<Result<void>> markChannelAsRead(int channelId, int lastMessageId) async {
    if (!isConfigured) {
      return const Failure<void>('No has iniciado sesión.', code: 'unauthenticated');
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '$_baseUrl/discuss/channel/mark_as_read',
        data: _jsonRpcBody(<String, dynamic>{
          'channel_id': channelId,
          'last_message_id': lastMessageId,
        }),
        options: Options(headers: authHeaders),
      );
      final rpcError = _extractRpcError(response.data);
      if (rpcError != null) return Failure<void>(rpcError, code: 'rpc_error');
      return const Success<void>(null);
    } on DioException catch (e) {
      return Failure<void>(_mapDioError(e), error: e);
    }
  }

  Future<Map<int, OdooAttachment>> _fetchAttachments(List<int> ids) async {
    if (ids.isEmpty) return const <int, OdooAttachment>{};
    final result = await _callKw(
      model: 'ir.attachment',
      method: 'read',
      args: <dynamic>[ids],
      kwargs: const <String, dynamic>{
        'fields': <String>['name', 'mimetype', 'file_size'],
      },
    );
    return <int, OdooAttachment>{
      for (final record in _records(result.dataOrNull))
        (record['id'] as num).toInt(): OdooAttachment.fromJson(record),
    };
  }

  /// Avatar of a partner (user photo). Odoo returns an SVG placeholder when
  /// there is no photo; callers should fall back to initials on decode errors.
  String partnerAvatarUrl(int partnerId) =>
      '$_baseUrl/web/image/res.partner/$partnerId/avatar_128';

  /// Resized image preview of an attachment.
  String attachmentImageUrl(int attachmentId, {int width = 720}) =>
      '$_baseUrl/web/image/$attachmentId?width=$width';

  static List<Map<String, dynamic>> _records(dynamic data) {
    if (data is! List<dynamic>) return const <Map<String, dynamic>>[];
    return data.whereType<Map<String, dynamic>>().toList(growable: false);
  }

  static int? _many2oneId(dynamic value) {
    if (value is List<dynamic> && value.isNotEmpty && value.first is num) {
      return (value.first as num).toInt();
    }
    if (value is num) return value.toInt();
    return null;
  }

  static String? _stringOrNull(dynamic value) =>
      value is String && value.isNotEmpty ? value : null;

  static DateTime? _parseUtc(dynamic value) {
    if (value is! String || value.isEmpty) return null;
    final normalized = value.contains('T') ? value : '${value.replaceFirst(' ', 'T')}Z';
    return DateTime.tryParse(normalized)?.toUtc();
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
        return const Failure<int>('La subida del archivo devolvió un ID inválido.');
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
      return const Failure<dynamic>('No has iniciado sesión.', code: 'unauthenticated');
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
        return const Failure<dynamic>('Odoo respondió vacío.');
      }

      final rpcError = _extractRpcError(data);
      if (rpcError != null) {
        return Failure<dynamic>(rpcError, code: 'rpc_error');
      }

      return Success<dynamic>(data['result']);
    } on DioException catch (e) {
      return Failure<dynamic>(_mapDioError(e), error: e);
    } catch (e) {
      return Failure<dynamic>('Error de red inesperado.', error: e);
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
    return 'Error de Odoo.';
  }

  String _mapDioError(DioException error) {
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout =>
        'Se agotó el tiempo de conexión. Revisa la URL del servidor de Odoo.',
      DioExceptionType.connectionError =>
        'No se pudo conectar con el servidor de Odoo. Revisa tu conexión a internet.',
      DioExceptionType.badResponse => switch (error.response?.statusCode) {
          401 || 403 => 'La sesión expiró o no tienes acceso.',
          404 => 'No se encontró la ruta solicitada en Odoo.',
          final int code when code >= 500 => 'Error del servidor de Odoo ($code).',
          final int? code => 'El servidor respondió con estado ${code ?? 'error'}.',
        },
      _ => 'Falló la conexión.',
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
