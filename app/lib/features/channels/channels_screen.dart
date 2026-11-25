import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/config/app_config.dart';
import '../../data/models/odoo_channel.dart';
import '../../shared/widgets/avatar_circle.dart';
import '../../shared/widgets/offline_banner.dart';
import 'channels_controller.dart';

class ChannelsScreen extends ConsumerWidget {
  const ChannelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final state = ref.watch(channelsControllerProvider);
    final controller = ref.read(channelsControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: <Widget>[
            Flexible(
              child: Text(
                config.appName,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            _LiveStatusIndicator(isConnected: state.isWebSocketConnected),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (state.status is ChannelsOffline)
            OfflineBanner(
              message: (state.status as ChannelsOffline).message,
              onRetry: controller.refresh,
            ),
          _ChannelFilterBar(
            selected: state.filter,
            onSelected: controller.setFilter,
          ),
          Expanded(
            child: _ChannelsBody(
              state: state,
              onRefresh: controller.refresh,
              onTapChannel: (channel) {
                controller.markChannelRead(channel.id);
                context.push('/channels/${channel.id}', extra: channel.name);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveStatusIndicator extends StatelessWidget {
  const _LiveStatusIndicator({required this.isConnected});

  final bool isConnected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: isConnected ? 'Live WebSocket connected' : 'Reconnecting…',
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isConnected ? colorScheme.primary : colorScheme.outline,
        ),
      ),
    );
  }
}

class _ChannelFilterBar extends StatelessWidget {
  const _ChannelFilterBar({
    required this.selected,
    required this.onSelected,
  });

  final ChannelFilter selected;
  final ValueChanged<ChannelFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: <Widget>[
          FilterChip(
            label: const Text('All'),
            selected: selected == ChannelFilter.all,
            onSelected: (_) => onSelected(ChannelFilter.all),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Channels'),
            selected: selected == ChannelFilter.channels,
            onSelected: (_) => onSelected(ChannelFilter.channels),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Direct'),
            selected: selected == ChannelFilter.direct,
            onSelected: (_) => onSelected(ChannelFilter.direct),
          ),
        ],
      ),
    );
  }
}

class _ChannelsBody extends StatelessWidget {
  const _ChannelsBody({
    required this.state,
    required this.onRefresh,
    required this.onTapChannel,
  });

  final ChannelsState state;
  final Future<void> Function() onRefresh;
  final ValueChanged<OdooChannel> onTapChannel;

  @override
  Widget build(BuildContext context) {
    final status = state.status;
    if (status is ChannelsLoading && state.channels.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (status is ChannelsError && state.channels.isEmpty) {
      return _ChannelsErrorView(
        message: status.message,
        onRetry: onRefresh,
      );
    }

    final items = state.filteredChannels;
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const <Widget>[
            SizedBox(height: 120),
            Center(
              child: Text('No conversations found.'),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: items.length,
        separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
        itemBuilder: (context, index) {
          final channel = items[index];
          return _ChannelListTile(
            key: ValueKey<int>(channel.id),
            channel: channel,
            onTap: () => onTapChannel(channel),
          );
        },
      ),
    );
  }
}

class _ChannelListTile extends StatelessWidget {
  const _ChannelListTile({
    super.key,
    required this.channel,
    required this.onTap,
  });

  final OdooChannel channel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListTile(
      onTap: onTap,
      leading: AvatarCircle(
        label: channel.name,
        icon: channel.isDirectMessage ? null : Icons.tag_rounded,
      ),
      title: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              channel.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium?.copyWith(
                fontWeight:
                    channel.unreadCount > 0 ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (channel.isMuted)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(
                Icons.notifications_off_outlined,
                size: 16,
                color: colorScheme.outline,
              ),
            ),
        ],
      ),
      subtitle: Text(
        channel.lastMessagePreview.isNotEmpty
            ? channel.lastMessagePreview
            : (channel.isDirectMessage ? 'Direct message' : 'Channel'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          if (channel.lastMessageDate != null)
            Text(
              _formatTimestamp(channel.lastMessageDate!),
              style: textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          if (channel.unreadCount > 0) ...<Widget>[
            const SizedBox(height: 4),
            Badge(
              label: Text(
                channel.unreadCount > 99 ? '99+' : '${channel.unreadCount}',
              ),
              backgroundColor: colorScheme.primary,
              textColor: colorScheme.onPrimary,
            ),
          ],
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime date) {
    final now = DateTime.now();
    final isToday =
        date.year == now.year && date.month == now.month && date.day == now.day;
    if (isToday) {
      return DateFormat.Hm().format(date);
    }
    return DateFormat.MMMd().format(date);
  }
}

class _ChannelsErrorView extends StatelessWidget {
  const _ChannelsErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.wifi_off_rounded,
              size: 48,
              color: colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
