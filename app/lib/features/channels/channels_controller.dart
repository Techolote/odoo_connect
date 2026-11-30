import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/odoo_channel.dart';
import '../../data/repositories/chat_repository.dart';
import '../auth/auth_controller.dart';

enum ChannelFilter { all, unread, direct, channels }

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
    this.query = '',
    this.isWebSocketConnected = false,
  });

  final ChannelsStatus status;
  final List<OdooChannel> channels;
  final ChannelFilter filter;
  final String query;
  final bool isWebSocketConnected;

  bool _matchesFilter(OdooChannel c, ChannelFilter f) => switch (f) {
        ChannelFilter.all => true,
        ChannelFilter.unread => c.unreadCount > 0,
        ChannelFilter.channels => !c.isDirectMessage,
        ChannelFilter.direct => c.isDirectMessage,
      };

  int countFor(ChannelFilter f) => switch (f) {
        ChannelFilter.unread =>
          channels.where((c) => c.unreadCount > 0).length,
        _ => channels.where((c) => _matchesFilter(c, f)).length,
      };

  int get totalUnread =>
      channels.fold(0, (sum, c) => sum + (c.isMuted ? 0 : c.unreadCount));

  List<OdooChannel> get filteredChannels {
    final needle = query.trim().toLowerCase();
    return channels
        .where((c) => _matchesFilter(c, filter))
        .where(
          (c) =>
              needle.isEmpty ||
              c.name.toLowerCase().contains(needle) ||
              c.memberNames.any((n) => n.toLowerCase().contains(needle)),
        )
        .toList(growable: false);
  }

  ChannelsState copyWith({
    ChannelsStatus? status,
    List<OdooChannel>? channels,
    ChannelFilter? filter,
    String? query,
    bool? isWebSocketConnected,
  }) {
    return ChannelsState(
      status: status ?? this.status,
      channels: channels ?? this.channels,
      filter: filter ?? this.filter,
      query: query ?? this.query,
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
        other.query == query &&
        other.isWebSocketConnected == isWebSocketConnected;
  }

  @override
  int get hashCode => Object.hash(
        status,
        Object.hashAll(channels),
        filter,
        query,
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

  Timer? _refreshDebounce;

  void _handleBusEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final message = event['message'];
    if (message is! Map<String, dynamic>) return;

    final type = message['type'] as String?;
    if (type == null) return;
    final payload = message['payload'];
    if (type == 'discuss.channel/new_message' &&
        payload is Map<String, dynamic>) {
      // Move the conversation to the top right away; the debounced refresh
      // brings the accurate preview and unread counter.
      final channelId = (payload['id'] as num?)?.toInt();
      if (channelId != null) _moveToTop(channelId);
    }
    if (type.contains('channel')) {
      _scheduleRefresh();
    }
  }

  void _scheduleRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 700), refresh);
  }

  void _moveToTop(int channelId) {
    final index = state.channels.indexWhere((c) => c.id == channelId);
    if (index <= 0) return;
    final target = state.channels[index].copyWith(lastMessageDate: DateTime.now());
    state = state.copyWith(
      channels: <OdooChannel>[
        target,
        for (var i = 0; i < state.channels.length; i++)
          if (i != index) state.channels[i],
      ],
    );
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
              'Sin conexión — mostrando conversaciones guardadas.',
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

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  OdooChannel? channelById(int id) {
    for (final channel in state.channels) {
      if (channel.id == id) return channel;
    }
    return null;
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
    _refreshDebounce?.cancel();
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
