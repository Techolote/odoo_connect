import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../../data/models/odoo_attachment.dart';
import '../../data/models/odoo_message.dart';
import '../../data/models/server_profile.dart';
import '../../data/repositories/chat_repository.dart';
import '../../data/services/push_notification_service.dart';
import '../auth/auth_controller.dart';

sealed class ChatStatus {
  const ChatStatus();
}

final class ChatLoading extends ChatStatus {
  const ChatLoading();
}

final class ChatLoaded extends ChatStatus {
  const ChatLoaded();
}

final class ChatOffline extends ChatStatus {
  const ChatOffline(this.message);

  final String message;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatOffline && other.message == message;
  }

  @override
  int get hashCode => message.hashCode;
}

final class ChatError extends ChatStatus {
  const ChatError(this.message);

  final String message;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatError && other.message == message;
  }

  @override
  int get hashCode => message.hashCode;
}

@immutable
class ChatState {
  const ChatState({
    this.status = const ChatLoading(),
    this.messages = const <OdooMessage>[],
    this.isLoadingMore = false,
    this.hasMore = true,
    this.isSending = false,
  });

  final ChatStatus status;
  final List<OdooMessage> messages;
  final bool isLoadingMore;
  final bool hasMore;
  final bool isSending;

  ChatState copyWith({
    ChatStatus? status,
    List<OdooMessage>? messages,
    bool? isLoadingMore,
    bool? hasMore,
    bool? isSending,
  }) {
    return ChatState(
      status: status ?? this.status,
      messages: messages ?? this.messages,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      isSending: isSending ?? this.isSending,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChatState &&
        other.status == status &&
        listEquals(other.messages, messages) &&
        other.isLoadingMore == isLoadingMore &&
        other.hasMore == hasMore &&
        other.isSending == isSending;
  }

  @override
  int get hashCode => Object.hash(
        status,
        Object.hashAll(messages),
        isLoadingMore,
        hasMore,
        isSending,
      );
}

class ChatController extends StateNotifier<ChatState> {
  ChatController({
    required int channelId,
    required ChatRepository repository,
    required PushNotificationService pushService,
    required ServerProfile? activeProfile,
  })  : _channelId = channelId,
        _repository = repository,
        _pushService = pushService,
        _activeProfile = activeProfile,
        super(const ChatState()) {
    _pushService.setActiveChannelId(_channelId);
    _subscribeRealtime();
    loadInitial();
  }

  static const int _pageSize = 30;

  final int _channelId;
  final ChatRepository _repository;
  final PushNotificationService _pushService;
  final ServerProfile? _activeProfile;

  StreamSubscription<Map<String, dynamic>>? _eventsSub;

  String attachmentUrl(int attachmentId) =>
      _repository.attachmentUrl(attachmentId);
  Map<String, String> get authHeaders => _repository.authHeaders;

  void _subscribeRealtime() {
    _eventsSub = _repository.realtimeEvents.listen((event) {
      if (!mounted) return;
      final message = event['message'];
      if (message is! Map<String, dynamic>) return;
      if (message['type'] != 'discuss.channel/new_message') return;
      final payload = message['payload'];
      if (payload is! Map<String, dynamic>) return;
      // Odoo 18 sends {"id": channel_id, "data": <Store>}; rather than parsing
      // the Store format we fetch what is newer than our last message.
      final targetChannelId = (payload['id'] as num?)?.toInt();
      if (targetChannelId == _channelId) {
        _syncNewer();
      }
    });
  }

  bool _isSyncing = false;
  bool _syncAgain = false;

  Future<void> _syncNewer() async {
    final profile = _activeProfile;
    if (profile == null) return;
    if (_isSyncing) {
      _syncAgain = true;
      return;
    }
    _isSyncing = true;
    try {
      do {
        _syncAgain = false;
        final known = state.messages.where((m) => m.id > 0);
        if (known.isEmpty) {
          await refresh();
          continue;
        }
        final lastId = known.map((m) => m.id).reduce((a, b) => a > b ? a : b);
        final result = await _repository.fetchMessages(
          profile.id,
          _channelId,
          limit: 100,
          afterId: lastId,
        );
        if (!mounted) return;
        if (result case Success<List<OdooMessage>>(:final data)) {
          for (final incoming in data) {
            _appendUniqueMessage(incoming);
          }
        }
      } while (_syncAgain && mounted);
    } finally {
      _isSyncing = false;
    }
  }

  int _lastMarkedReadId = 0;

  /// Tell Odoo we've seen everything up to the newest server message.
  void _markReadIfNeeded() {
    var newest = 0;
    for (final m in state.messages) {
      if (m.id > newest && !m.isPendingOffline) newest = m.id;
    }
    if (newest <= _lastMarkedReadId) return;
    _lastMarkedReadId = newest;
    _repository.markChannelAsRead(_channelId, newest).then((result) {
      // Retry on the next update if we were offline.
      if (result.isFailure && _lastMarkedReadId == newest) _lastMarkedReadId = 0;
    });
  }

  @override
  set state(ChatState value) {
    super.state = value;
    _markReadIfNeeded();
  }

  void _appendUniqueMessage(OdooMessage incoming) {
    final index = state.messages.indexWhere((m) => m.id == incoming.id);
    if (index != -1) {
      // Replace the optimistic copy with the server version (real attachment
      // metadata, sanitized body).
      if (state.messages[index] == incoming) return;
      final updated = <OdooMessage>[...state.messages]..[index] = incoming;
      state = state.copyWith(messages: updated);
      return;
    }
    state = state.copyWith(
      messages: <OdooMessage>[...state.messages, incoming],
    );
  }

  Future<void> loadInitial() async {
    final profile = _activeProfile;
    if (profile == null) {
      state = state.copyWith(status: const ChatError('No hay una sesión activa.'));
      return;
    }

    final cached = _repository.getCachedMessages(profile.id, _channelId);
    if (cached.isNotEmpty) {
      state = state.copyWith(
        status: const ChatLoaded(),
        messages: cached,
      );
    } else {
      state = state.copyWith(status: const ChatLoading());
    }

    await refresh();
  }

  Future<void> refresh() async {
    final profile = _activeProfile;
    if (profile == null) return;

    final result = await _repository.fetchMessages(
      profile.id,
      _channelId,
      limit: _pageSize,
    );
    if (!mounted) return;

    result.when(
      success: (messages) {
        state = state.copyWith(
          status: const ChatLoaded(),
          messages: messages,
          hasMore: messages.length >= _pageSize,
        );
      },
      failure: (message, _) {
        if (state.messages.isNotEmpty) {
          state = state.copyWith(
            status: const ChatOffline(
              'Sin conexión — tus mensajes se enviarán al reconectar.',
            ),
          );
        } else {
          state = state.copyWith(status: ChatError(message));
        }
      },
    );
  }

  Future<void> loadOlder() async {
    final profile = _activeProfile;
    if (profile == null || state.isLoadingMore || !state.hasMore) return;

    final positiveMessages = state.messages.where((m) => m.id > 0);
    if (positiveMessages.isEmpty) return;

    final oldestId = positiveMessages.first.id;
    state = state.copyWith(isLoadingMore: true);

    final result = await _repository.fetchMessages(
      profile.id,
      _channelId,
      limit: _pageSize,
      beforeId: oldestId,
    );
    if (!mounted) return;

    result.when(
      success: (older) {
        final existingIds = state.messages.map((m) => m.id).toSet();
        final uniqueOlder =
            older.where((m) => !existingIds.contains(m.id)).toList();
        state = state.copyWith(
          messages: <OdooMessage>[...uniqueOlder, ...state.messages],
          isLoadingMore: false,
          hasMore: older.length >= _pageSize,
        );
      },
      failure: (_, __) {
        state = state.copyWith(isLoadingMore: false);
      },
    );
  }

  Future<void> sendText(String text) async {
    final trimmed = text.trim();
    final profile = _activeProfile;
    if (trimmed.isEmpty || profile == null || state.isSending) return;

    state = state.copyWith(isSending: true);
    final result = await _repository.sendMessage(
      profileId: profile.id,
      channelId: _channelId,
      body: trimmed,
      authorName: profile.username,
      authorId: profile.partnerId,
    );
    if (!mounted) return;

    result.when(
      success: (sentMessage) {
        _appendUniqueMessage(sentMessage);
        state = state.copyWith(isSending: false);
      },
      failure: (_, __) {
        state = state.copyWith(isSending: false);
      },
    );
  }

  Future<String?> sendAttachment({
    required String filename,
    required Uint8List bytes,
    String? mimeType,
    String caption = '',
  }) async {
    final resolvedMimeType = mimeType ?? OdooAttachment.guessMimetype(filename);
    final profile = _activeProfile;
    if (profile == null || state.isSending) return 'No has iniciado sesión.';

    state = state.copyWith(isSending: true);
    final uploadResult = await _repository.uploadAttachment(
      channelId: _channelId,
      filename: filename,
      bytes: bytes,
      mimeType: resolvedMimeType,
    );

    if (!mounted) return null;

    return uploadResult.when(
      success: (attachmentId) async {
        final sendResult = await _repository.sendMessage(
          profileId: profile.id,
          channelId: _channelId,
          body: caption.trim(),
          authorName: profile.username,
          authorId: profile.partnerId,
          attachments: <OdooAttachment>[
            OdooAttachment(
              id: attachmentId,
              name: filename,
              mimetype: resolvedMimeType,
              fileSize: bytes.length,
            ),
          ],
        );
        if (!mounted) return null;
        sendResult.when(
          success: (sentMessage) {
            _appendUniqueMessage(sentMessage);
            state = state.copyWith(isSending: false);
          },
          failure: (_, __) {
            state = state.copyWith(isSending: false);
          },
        );
        return null;
      },
      failure: (message, _) {
        state = state.copyWith(isSending: false);
        return message;
      },
    );
  }

  Future<void> retryPending() async {
    final profile = _activeProfile;
    if (profile == null) return;
    final flushed = await _repository.flushPendingMessages(profile.id);
    if (flushed > 0) {
      await refresh();
    }
  }

  @override
  void dispose() {
    _pushService.setActiveChannelId(null);
    _eventsSub?.cancel();
    super.dispose();
  }
}

final chatControllerProvider = StateNotifierProvider.autoDispose
    .family<ChatController, ChatState, int>((ref, channelId) {
  final activeProfile = ref.watch(
    authControllerProvider.select((state) => state.activeProfile),
  );
  return ChatController(
    channelId: channelId,
    repository: ref.watch(chatRepositoryProvider),
    pushService: ref.watch(pushNotificationServiceProvider),
    activeProfile: activeProfile,
  );
});
