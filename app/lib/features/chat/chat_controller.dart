import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

      final type = message['type'] as String?;
      final payload = message['payload'];
      if (type == 'discuss.channel/new_message' &&
          payload is Map<String, dynamic>) {
        final targetChannelId = (payload['id'] as num?)?.toInt();
        final rawMsg = payload['message'];
        if (targetChannelId == _channelId && rawMsg is Map<String, dynamic>) {
          final incoming = OdooMessage.fromJson(
            rawMsg,
            fallbackChannelId: _channelId,
          );
          _appendUniqueMessage(incoming);
        }
      }
    });
  }

  void _appendUniqueMessage(OdooMessage incoming) {
    final exists = state.messages.any((m) => m.id == incoming.id);
    if (exists) return;
    state = state.copyWith(
      messages: <OdooMessage>[...state.messages, incoming],
    );
  }

  Future<void> loadInitial() async {
    final profile = _activeProfile;
    if (profile == null) {
      state = state.copyWith(status: const ChatError('No active session.'));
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
              'Offline — new messages will queue and send automatically.',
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
    required String mimeType,
    String caption = '',
  }) async {
    final profile = _activeProfile;
    if (profile == null || state.isSending) return 'Not signed in.';

    state = state.copyWith(isSending: true);
    final uploadResult = await _repository.uploadAttachment(
      channelId: _channelId,
      filename: filename,
      bytes: bytes,
      mimeType: mimeType,
    );

    if (!mounted) return null;

    return uploadResult.when(
      success: (attachmentId) async {
        final body = caption.trim().isNotEmpty ? caption.trim() : filename;
        final sendResult = await _repository.sendMessage(
          profileId: profile.id,
          channelId: _channelId,
          body: body,
          authorName: profile.username,
          authorId: profile.partnerId,
          attachmentIds: <int>[attachmentId],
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
