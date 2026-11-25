import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/html_sanitizer.dart';
import '../../data/models/odoo_channel.dart';
import '../../data/repositories/chat_repository.dart';
import '../auth/auth_controller.dart';

enum ChannelFilter { all, channels, direct }

sealed class ChannelsStatus {
  const ChannelsStatus();
}

final class ChannelsLoading extends ChannelsStatus {
  const ChannelsLoading();
}

final class ChannelsLoaded extends ChannelsStatus {
  const ChannelsLoaded();
}

final class ChannelsOffline extends ChannelsStatus {
  const ChannelsOffline(this.message);

  final String message;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChannelsOffline && other.message == message;
  }

  @override
  int get hashCode => message.hashCode;
}

final class ChannelsError extends ChannelsStatus {
  const ChannelsError(this.message);

  final String message;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChannelsError && other.message == message;
  }

  @override
  int get hashCode => message.hashCode;
}

@immutable
class ChannelsState {
  const ChannelsState({
    this.status = const ChannelsLoading(),
    this.channels = const <OdooChannel>[],
    this.filter = ChannelFilter.all,
    this.isWebSocketConnected = false,
  });

  final ChannelsStatus status;
  final List<OdooChannel> channels;
  final ChannelFilter filter;
  final bool isWebSocketConnected;

  List<OdooChannel> get filteredChannels {
    return switch (filter) {
      ChannelFilter.all => channels,
      ChannelFilter.channels =>
        channels.where((c) => !c.isDirectMessage).toList(growable: false),
      ChannelFilter.direct =>
        channels.where((c) => c.isDirectMessage).toList(growable: false),
    };
  }

  ChannelsState copyWith({
    ChannelsStatus? status,
    List<OdooChannel>? channels,
    ChannelFilter? filter,
    bool? isWebSocketConnected,
  }) {
    return ChannelsState(
      status: status ?? this.status,
      channels: channels ?? this.channels,
      filter: filter ?? this.filter,
      isWebSocketConnected: isWebSocketConnected ?? this.isWebSocketConnected,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChannelsState &&
        other.status == status &&
        listEquals(other.channels, channels) &&
        other.filter == filter &&
        other.isWebSocketConnected == isWebSocketConnected;
  }

  @override
  int get hashCode => Object.hash(
        status,
        Object.hashAll(channels),
        filter,
        isWebSocketConnected,
      );
}

class ChannelsController extends StateNotifier<ChannelsState> {
  ChannelsController({
    required ChatRepository repository,
    required String? profileId,
  })  : _repository = repository,
        _profileId = profileId,
        super(
          ChannelsState(
            isWebSocketConnected: repository.isWebSocketConnected,
          ),
        ) {
    _subscribeRealtime();
    loadChannels();
  }

  final ChatRepository _repository;
  final String? _profileId;

  StreamSubscription<Map<String, dynamic>>? _eventsSub;
  StreamSubscription<bool>? _wsStatusSub;

  void _subscribeRealtime() {
    _wsStatusSub = _repository.websocketConnected.listen((connected) {
      if (!mounted) return;
      state = state.copyWith(isWebSocketConnected: connected);
      if (connected && _profileId != null) {
        _repository.flushPendingMessages(_profileId);
      }
    });

    _eventsSub = _repository.realtimeEvents.listen(_handleBusEvent);
  }

  void _handleBusEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final message = event['message'];
    if (message is! Map<String, dynamic>) return;

    final type = message['type'] as String?;
    final payload = message['payload'];
    if (type == 'discuss.channel/new_message' &&
        payload is Map<String, dynamic>) {
      final channelId = (payload['id'] as num?)?.toInt();
      final msgData = payload['message'];
      if (channelId != null && msgData is Map<String, dynamic>) {
        final preview = HtmlSanitizer.toPlainText(
          (msgData['body'] as String?) ?? '',
          maxLength: 120,
        );
        _bumpChannel(channelId, preview: preview);
        return;
      }
    }

    // Fallback refresh for other channel updates.
    if (type != null && type.contains('channel')) {
      refresh();
    }
  }

  void _bumpChannel(int channelId, {required String preview}) {
    final index = state.channels.indexWhere((c) => c.id == channelId);
    if (index == -1) {
      refresh();
      return;
    }
    final target = state.channels[index].copyWith(
      lastMessagePreview: preview,
      lastMessageDate: DateTime.now(),
      unreadCount: state.channels[index].unreadCount + 1,
    );
    final updated = <OdooChannel>[
      target,
      for (var i = 0; i < state.channels.length; i++)
        if (i != index) state.channels[i],
    ];
    state = state.copyWith(channels: updated);
  }

  Future<void> loadChannels() async {
    final profileId = _profileId;
    if (profileId == null || profileId.isEmpty) {
      state = state.copyWith(
        status: const ChannelsLoaded(),
        channels: const <OdooChannel>[],
      );
      return;
    }

    final cached = _repository.getCachedChannels(profileId);
    if (cached.isNotEmpty) {
      state = state.copyWith(
        status: const ChannelsLoaded(),
        channels: cached,
      );
    } else {
      state = state.copyWith(status: const ChannelsLoading());
    }

    await refresh();
  }

  Future<void> refresh() async {
    final profileId = _profileId;
    if (profileId == null || profileId.isEmpty) return;

    final result = await _repository.fetchChannels(profileId);
    if (!mounted) return;

    result.when(
      success: (channels) {
        state = state.copyWith(
          status: const ChannelsLoaded(),
          channels: channels,
        );
        _repository.flushPendingMessages(profileId);
      },
      failure: (message, _) {
        if (state.channels.isNotEmpty) {
          state = state.copyWith(
            status: const ChannelsOffline(
              'Offline mode — showing cached channels.',
            ),
          );
        } else {
          state = state.copyWith(status: ChannelsError(message));
        }
      },
    );
  }

  void setFilter(ChannelFilter filter) {
    state = state.copyWith(filter: filter);
  }

  void markChannelRead(int channelId) {
    final updated = state.channels
        .map(
          (c) => c.id == channelId ? c.copyWith(unreadCount: 0) : c,
        )
        .toList(growable: false);
    state = state.copyWith(channels: updated);
  }

  @override
  void dispose() {
    _eventsSub?.cancel();
    _wsStatusSub?.cancel();
    super.dispose();
  }
}

final channelsControllerProvider =
    StateNotifierProvider<ChannelsController, ChannelsState>((ref) {
  final profileId = ref.watch(
    authControllerProvider.select((state) => state.activeProfile?.id),
  );
  return ChannelsController(
    repository: ref.watch(chatRepositoryProvider),
    profileId: profileId,
  );
});
