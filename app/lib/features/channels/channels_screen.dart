import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/utils/date_labels.dart';
import '../../data/models/odoo_channel.dart';
import '../../data/repositories/chat_repository.dart';
import '../../shared/widgets/avatar_circle.dart';
import '../../shared/widgets/conversation_avatar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/offline_banner.dart';
import '../auth/auth_controller.dart';
import 'channels_controller.dart';

class ChannelsScreen extends ConsumerStatefulWidget {
  const ChannelsScreen({super.key});

  @override
  ConsumerState<ChannelsScreen> createState() => _ChannelsScreenState();
}

class _ChannelsScreenState extends ConsumerState<ChannelsScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final state = ref.watch(channelsControllerProvider);
    final controller = ref.read(channelsControllerProvider.notifier);
    final repository = ref.watch(chatRepositoryProvider);
    final profile = ref.watch(authControllerProvider.select((s) => s.activeProfile));
    final scheme = Theme.of(context).colorScheme;
    final items = state.filteredChannels;

    void openChannel(OdooChannel channel) {
      controller.markChannelRead(channel.id);
      context.push('/channels/${channel.id}', extra: channel.name);
    }

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: controller.refresh,
        edgeOffset: 120,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverAppBar(
              pinned: true,
              expandedHeight: 112,
              toolbarHeight: 64,
              titleSpacing: 20,
              flexibleSpace: FlexibleSpaceBar(
                titlePadding: const EdgeInsetsDirectional.only(start: 20, bottom: 14),
                expandedTitleScale: 1.35,
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        config.appName,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _LiveStatusDot(isConnected: state.isWebSocketConnected),
                  ],
                ),
              ),
              actions: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: InkResponse(
                    radius: 24,
                    onTap: () => context.push('/settings'),
                    child: Tooltip(
                      message: 'Ajustes',
                      child: AvatarCircle(
                        label: profile?.displayLabel ?? config.appName,
                        radius: 18,
                        imageUrl: profile?.partnerId != null
                            ? repository.partnerAvatarUrl(profile!.partnerId!)
                            : null,
                        headers: repository.authHeaders,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: SearchBar(
                  controller: _searchController,
                  hintText: 'Buscar conversaciones',
                  elevation: const WidgetStatePropertyAll<double>(0),
                  backgroundColor: WidgetStatePropertyAll<Color>(scheme.surfaceContainerHigh),
                  padding: const WidgetStatePropertyAll<EdgeInsets>(
                    EdgeInsets.symmetric(horizontal: 16),
                  ),
                  leading: Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
                  trailing: <Widget>[
                    if (state.query.isNotEmpty)
                      IconButton(
                        tooltip: 'Borrar búsqueda',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _searchController.clear();
                          controller.setQuery('');
                        },
                      ),
                  ],
                  onChanged: controller.setQuery,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _FilterChips(state: state, onSelected: controller.setFilter),
            ),
            if (state.status is ChannelsOffline)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: OfflineBanner(
                      message: (state.status as ChannelsOffline).message,
                      onRetry: controller.refresh,
                    ),
                  ),
                ),
              ),
            ..._buildBody(context, state, items, controller, repository, profile?.partnerId, openChannel),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBody(
    BuildContext context,
    ChannelsState state,
    List<OdooChannel> items,
    ChannelsController controller,
    ChatRepository repository,
    int? myPartnerId,
    ValueChanged<OdooChannel> onOpen,
  ) {
    final status = state.status;
    if (status is ChannelsLoading && state.channels.isEmpty) {
      return const <Widget>[SliverToBoxAdapter(child: ConversationSkeleton())];
    }
    if (status is ChannelsError && state.channels.isEmpty) {
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'No se pudieron cargar las conversaciones',
            message: status.message,
            actionLabel: 'Reintentar',
            onAction: controller.refresh,
            isError: true,
          ),
        ),
      ];
    }
    if (items.isEmpty) {
      final searching = state.query.trim().isNotEmpty;
      return <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: EmptyState(
            icon: searching
                ? Icons.search_off_rounded
                : state.filter == ChannelFilter.unread
                    ? Icons.mark_chat_read_rounded
                    : Icons.forum_outlined,
            title: searching
                ? 'Sin resultados para "${state.query.trim()}"'
                : state.filter == ChannelFilter.unread
                    ? 'Estás al día'
                    : 'Aún no hay conversaciones',
            message: searching
                ? 'Prueba con otro nombre o borra la búsqueda.'
                : state.filter == ChannelFilter.unread
                    ? 'Los mensajes nuevos aparecerán aquí.'
                    : 'Aquí aparecerán tus chats y canales de Odoo Discuss.',
          ),
        ),
      ];
    }
    return <Widget>[
      SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, index) {
          final channel = items[index];
          return _ConversationTile(
            key: ValueKey<int>(channel.id),
            channel: channel,
            myPartnerId: myPartnerId,
            partnerAvatarUrl: repository.partnerAvatarUrl,
            headers: repository.authHeaders,
            onTap: () => onOpen(channel),
          );
        },
      ),
    ];
  }
}

class _LiveStatusDot extends StatelessWidget {
  const _LiveStatusDot({required this.isConnected});

  final bool isConnected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: isConnected ? 'En vivo — conectado' : 'Reconectando…',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isConnected ? const Color(0xFF2EB67D) : scheme.outline,
          boxShadow: isConnected
              ? <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFF2EB67D).withValues(alpha: 0.5),
                    blurRadius: 6,
                  ),
                ]
              : null,
        ),
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.state, required this.onSelected});

  final ChannelsState state;
  final ValueChanged<ChannelFilter> onSelected;

  static const Map<ChannelFilter, (String, IconData)> _labels =
      <ChannelFilter, (String, IconData)>{
    ChannelFilter.all: ('Todos', Icons.all_inbox_rounded),
    ChannelFilter.unread: ('No leídos', Icons.mark_chat_unread_rounded),
    ChannelFilter.direct: ('Personas', Icons.person_rounded),
    ChannelFilter.channels: ('Canales', Icons.tag_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        children: <Widget>[
          for (final filter in ChannelFilter.values) ...<Widget>[
            Builder(builder: (context) {
              final (label, icon) = _labels[filter]!;
              final selected = state.filter == filter;
              final count = filter == ChannelFilter.all ? 0 : state.countFor(filter);
              return FilterChip(
                selected: selected,
                onSelected: (_) => onSelected(filter),
                avatar: Icon(
                  icon,
                  size: 18,
                  color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                ),
                label: Text(
                  filter == ChannelFilter.unread && count > 0 ? '$label · $count' : label,
                ),
              );
            }),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    super.key,
    required this.channel,
    required this.myPartnerId,
    required this.partnerAvatarUrl,
    required this.headers,
    required this.onTap,
  });

  final OdooChannel channel;
  final int? myPartnerId;
  final String Function(int partnerId) partnerAvatarUrl;
  final Map<String, String> headers;
  final VoidCallback onTap;

  String _previewPrefix() {
    if (channel.lastMessageAuthorId == null) return '';
    if (myPartnerId != null && channel.lastMessageAuthorId == myPartnerId) {
      return 'Tú: ';
    }
    if (channel.isChat || channel.lastMessageAuthorName.isEmpty) return '';
    return '${channel.lastMessageAuthorName.split(' ').first}: ';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final hasUnread = channel.unreadCount > 0;
    final emphasize = hasUnread && !channel.isMuted;

    final preview = channel.lastMessagePreview.isNotEmpty
        ? channel.lastMessagePreview
        : channel.lastMessageHasAttachment
            ? 'Archivo adjunto'
            : channel.isChat
                ? 'Saluda 👋'
                : channel.isGroup
                    ? '${channel.memberCount} miembros'
                    : (channel.description.isNotEmpty ? channel.description : 'Canal');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: <Widget>[
            ConversationAvatar(
              channel: channel,
              partnerAvatarUrl: partnerAvatarUrl,
              headers: headers,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          channel.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium?.copyWith(
                            fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                      ),
                      if (channel.lastMessageDate != null) ...<Widget>[
                        const SizedBox(width: 8),
                        Text(
                          DateLabels.conversationTimestamp(channel.lastMessageDate!),
                          style: text.labelSmall?.copyWith(
                            color: emphasize ? scheme.primary : scheme.onSurfaceVariant,
                            fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: <Widget>[
                      if (channel.lastMessageHasAttachment) ...<Widget>[
                        Icon(Icons.attach_file_rounded, size: 15, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 2),
                      ],
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: <InlineSpan>[
                              TextSpan(
                                text: _previewPrefix(),
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface.withValues(alpha: 0.8),
                                ),
                              ),
                              TextSpan(text: preview),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
                            color: emphasize ? scheme.onSurface : scheme.onSurfaceVariant,
                            fontWeight: emphasize ? FontWeight.w500 : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (channel.isMuted) ...<Widget>[
                        const SizedBox(width: 6),
                        Icon(Icons.notifications_off_rounded, size: 16, color: scheme.outline),
                      ],
                      if (hasUnread) ...<Widget>[
                        const SizedBox(width: 8),
                        _UnreadPill(count: channel.unreadCount, muted: channel.isMuted),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnreadPill extends StatelessWidget {
  const _UnreadPill({required this.count, required this.muted});

  final int count;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: muted ? scheme.outlineVariant : scheme.primary,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: TextStyle(
          color: muted ? scheme.onSurfaceVariant : scheme.onPrimary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
