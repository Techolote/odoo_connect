import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/server_profile.dart';

/// Connects to Odoo 18's `/websocket` endpoint with the authenticated
/// `session_id` cookie, subscribes to bus notifications, and exposes a
/// broadcast stream of decoded bus payloads with exponential reconnect backoff.
class OdooWebSocketService {
  OdooWebSocketService();

  final StreamController<Map<String, dynamic>> _eventsController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;

  String _baseUrl = '';
  String _sessionId = '';
  List<String> _channels = const <String>[];
  int _lastNotificationId = 0;
  int _reconnectAttempt = 0;
  bool _shouldReconnect = false;
  bool _isConnected = false;
  bool _isDisposed = false;

  Stream<Map<String, dynamic>> get events => _eventsController.stream;
  Stream<bool> get connectionStatus => _connectionController.stream;
  bool get isConnected => _isConnected;

  Future<void> connect({
    required String baseUrl,
    required String sessionId,
    List<String> channels = const <String>[],
  }) async {
    if (_isDisposed) return;
    _baseUrl = ServerProfile.normalizeUrl(baseUrl);
    _sessionId = sessionId;
    _channels = List<String>.unmodifiable(channels);
    _shouldReconnect = true;
    _reconnectAttempt = 0;
    await _openConnection();
  }

  void updateSubscribedChannels(List<String> channels) {
    _channels = List<String>.unmodifiable(channels);
    if (_isConnected) {
      _sendSubscribe();
    }
  }

  Future<void> disconnect() async {
    _shouldReconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeChannel();
    _setConnected(false);
  }

  Future<void> _openConnection() async {
    await _closeChannel();
    if (_isDisposed || !_shouldReconnect || _baseUrl.isEmpty || _sessionId.isEmpty) {
      return;
    }

    final wsUri = _buildWebSocketUri(_baseUrl);
    if (wsUri == null) {
      return;
    }

    try {
      final channel = IOWebSocketChannel.connect(
        wsUri,
        headers: <String, dynamic>{
          'Cookie': 'session_id=$_sessionId',
        },
        pingInterval: const Duration(seconds: 25),
      );
      await channel.ready;
      if (_isDisposed || !_shouldReconnect) {
        await channel.sink.close();
        return;
      }
      _channel = channel;
      _reconnectAttempt = 0;
      _setConnected(true);
      _sendSubscribe();

      _subscription = channel.stream.listen(
        _handleMessage,
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
        cancelOnError: true,
      );
    } catch (_) {
      _handleDisconnect();
    }
  }

  void _sendSubscribe() {
    final channel = _channel;
    if (channel == null || _isDisposed) return;
    final payload = <String, dynamic>{
      'event_name': 'subscribe',
      'data': <String, dynamic>{
        'channels': _channels,
        'last': _lastNotificationId,
      },
    };
    try {
      channel.sink.add(jsonEncode(payload));
    } catch (_) {
      _handleDisconnect();
    }
  }

  void _handleMessage(dynamic raw) {
    if (_isDisposed || raw is! String || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List<dynamic>) {
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            _emitNotification(item);
          }
        }
      } else if (decoded is Map<String, dynamic>) {
        _emitNotification(decoded);
      }
    } catch (_) {
      // Ignore malformed frames from reverse proxies.
    }
  }

  void _emitNotification(Map<String, dynamic> notification) {
    final id = (notification['id'] as num?)?.toInt();
    if (id != null && id > _lastNotificationId) {
      _lastNotificationId = id;
    }
    if (!_eventsController.isClosed) {
      _eventsController.add(notification);
    }
  }

  void _handleDisconnect() {
    _setConnected(false);
    if (_isDisposed || !_shouldReconnect) return;

    _reconnectTimer?.cancel();
    final delaySeconds = math.min(30, math.pow(2, _reconnectAttempt).toInt());
    _reconnectAttempt += 1;
    _reconnectTimer = Timer(
      Duration(seconds: delaySeconds),
      _openConnection,
    );
  }

  void _setConnected(bool value) {
    if (_isConnected == value) return;
    _isConnected = value;
    if (!_connectionController.isClosed) {
      _connectionController.add(value);
    }
  }

  Future<void> _closeChannel() async {
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _channel?.sink.close();
    } catch (_) {
      // Ignore sink close errors during reconnect.
    }
    _channel = null;
  }

  Uri? _buildWebSocketUri(String httpUrl) {
    final uri = Uri.tryParse(httpUrl);
    if (uri == null || !uri.hasAuthority) return null;
    final wsScheme = uri.scheme == 'https' ? 'wss' : 'ws';
    return uri.replace(scheme: wsScheme, path: '/websocket');
  }

  Future<void> dispose() async {
    _isDisposed = true;
    await disconnect();
    await _eventsController.close();
    await _connectionController.close();
  }
}

final odooWebSocketServiceProvider = Provider<OdooWebSocketService>((ref) {
  final service = OdooWebSocketService();
  ref.onDispose(service.dispose);
  return service;
});
