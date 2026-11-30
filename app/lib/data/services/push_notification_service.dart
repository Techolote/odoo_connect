import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Top-level background FCM handler required by `firebase_messaging`.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {
    // Firebase may not be configured in local development builds.
  }
}

/// Manages Firebase Cloud Messaging and local foreground notifications.
/// Guards initialization safely when Firebase config files are absent.
class PushNotificationService {
  PushNotificationService({
    FlutterLocalNotificationsPlugin? localNotifications,
  }) : _localNotifications =
            localNotifications ?? FlutterLocalNotificationsPlugin();

  static const String _androidChannelId = 'odoo_connect_messages';
  static const String _androidChannelName = 'Mensajes de Odoo Connect';

  final FlutterLocalNotificationsPlugin _localNotifications;

  bool _isFirebaseAvailable = false;
  bool _isInitialized = false;
  bool _soundEnabled = true;
  int? _activeChannelId;
  int? _pendingChannelId;
  String? _currentToken;

  void Function(int channelId)? _onNavigateToChannel;
  Future<void> Function(String token)? _onTokenRefreshCallback;

  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onMessageOpenedSub;
  StreamSubscription<String>? _onTokenRefreshSub;

  bool get isFirebaseAvailable => _isFirebaseAvailable;
  String? get currentToken => _currentToken;

  String get platformName {
    if (kIsWeb) return 'web';
    if (Platform.isIOS) return 'ios';
    return 'android';
  }

  String get defaultDeviceName {
    if (kIsWeb) return 'Navegador web';
    return '${Platform.operatingSystem} (${Platform.localHostname})';
  }

  void setActiveChannelId(int? channelId) {
    _activeChannelId = channelId;
  }

  void setSoundEnabled(bool enabled) {
    _soundEnabled = enabled;
  }

  void setNavigationCallback(void Function(int channelId)? callback) {
    _onNavigateToChannel = callback;
    final pending = _pendingChannelId;
    if (callback != null && pending != null) {
      _pendingChannelId = null;
      callback(pending);
    }
  }

  void _dispatchNavigation(int channelId) {
    final callback = _onNavigateToChannel;
    if (callback != null) {
      callback(channelId);
    } else {
      _pendingChannelId = channelId;
    }
  }

  void setTokenRefreshCallback(Future<void> Function(String token)? callback) {
    _onTokenRefreshCallback = callback;
  }

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    await _initializeLocalNotifications();

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _isFirebaseAvailable = true;
    } catch (_) {
      // Allow local development and widget tests to run without Firebase files.
      _isFirebaseAvailable = false;
      return;
    }

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    final messaging = FirebaseMessaging.instance;
    try {
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      _currentToken = await messaging.getToken();
    } catch (_) {
      // Permission or token fetch may fail on emulators without Play Services.
    }

    _onMessageSub = FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
    _onMessageOpenedSub =
        FirebaseMessaging.onMessageOpenedApp.listen(_handleNotificationTap);
    _onTokenRefreshSub = messaging.onTokenRefresh.listen((newToken) async {
      _currentToken = newToken;
      final callback = _onTokenRefreshCallback;
      if (callback != null) {
        await callback(newToken);
      }
    });

    try {
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _handleNotificationTap(initialMessage);
      }
    } catch (_) {
      // Ignore if initial message lookup fails.
    }
  }

  Future<String?> fetchToken() async {
    if (!_isFirebaseAvailable) return null;
    try {
      _currentToken = await FirebaseMessaging.instance.getToken();
      return _currentToken;
    } catch (_) {
      return null;
    }
  }

  Future<void> _initializeLocalNotifications() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );

    try {
      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final channelId = int.tryParse(response.payload ?? '');
          if (channelId != null && channelId > 0) {
            _dispatchNavigation(channelId);
          }
        },
      );

      const channel = AndroidNotificationChannel(
        _androidChannelId,
        _androidChannelName,
        description: 'Notificaciones del chat de la empresa (Odoo Discuss).',
        importance: Importance.high,
      );
      await _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);
    } catch (_) {
      // Local notifications plugin may not be available in unit tests.
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final channelId = _parseChannelId(message.data);
    if (channelId != null && channelId == _activeChannelId) {
      // Suppress notification when the user is already viewing this channel.
      return;
    }

    final title = message.notification?.title ??
        (message.data['author_name'] as String?) ??
        'Nuevo mensaje';
    final body = message.notification?.body ??
        (message.data['preview'] as String?) ??
        '';

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _androidChannelId,
        _androidChannelName,
        importance: Importance.high,
        priority: Priority.high,
        playSound: _soundEnabled,
        enableVibration: _soundEnabled,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: _soundEnabled,
      ),
    );

    try {
      await _localNotifications.show(
        message.hashCode,
        title,
        body,
        details,
        payload: channelId?.toString(),
      );
    } catch (_) {
      // Ignore display errors on unsupported platforms.
    }
  }

  void _handleNotificationTap(RemoteMessage message) {
    final channelId = _parseChannelId(message.data);
    if (channelId != null && channelId > 0) {
      _dispatchNavigation(channelId);
    }
  }

  int? _parseChannelId(Map<String, dynamic> data) {
    final raw = data['channel_id'];
    if (raw is int) return raw;
    if (raw is String) return int.tryParse(raw);
    return null;
  }

  Future<void> dispose() async {
    await _onMessageSub?.cancel();
    await _onMessageOpenedSub?.cancel();
    await _onTokenRefreshSub?.cancel();
  }
}

final pushNotificationServiceProvider =
    Provider<PushNotificationService>((ref) {
  final service = PushNotificationService();
  ref.onDispose(service.dispose);
  return service;
});
