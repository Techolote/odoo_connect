import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart'
    show HtmlWidget;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_labels.dart';
import '../../core/utils/html_sanitizer.dart';
import '../../data/models/odoo_attachment.dart';
import '../../data/models/odoo_channel.dart';
import '../../data/models/odoo_message.dart';
import '../../data/repositories/chat_repository.dart';
import '../../shared/widgets/avatar_circle.dart';
import '../../shared/widgets/conversation_avatar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/offline_banner.dart';
import '../auth/auth_controller.dart';
import '../channels/channels_controller.dart';
import 'chat_controller.dart';
import 'widgets/voice_note_player.dart';
import 'widgets/voice_note_recorder.dart';

/// Consecutive messages from the same author within this window are grouped.
const Duration _groupingWindow = Duration(minutes: 5);

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    super.key,
    required this.channelId,
    this.channelName,
  });

  final int channelId;
  final String? channelName;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _composerController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ImagePicker _imagePicker = ImagePicker();
  bool _showJumpToBottom = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  // The list is reversed: offset 0 is the newest message.
  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 240) {
      ref.read(chatControllerProvider(widget.channelId).notifier).loadOlder();
    }
    final shouldShow = position.pixels > 600;
    if (shouldShow != _showJumpToBottom) {
      setState(() => _showJumpToBottom = shouldShow);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _composerController.dispose();
    super.dispose();
  }

  ChatController get _controller =>
      ref.read(chatControllerProvider(widget.channelId).notifier);

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendText() async {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;
    _composerController.clear();
    await _controller.sendText(text);
    _scrollToBottom();
  }

  Future<void> _sendAttachment({
    required String filename,
    required List<int> bytes,
    String? mimeType,
    String caption = '',
  }) async {
    final error = await _controller.sendAttachment(
      filename: filename,
      bytes: bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
      mimeType: mimeType,
      caption: caption,
    );
    if (error != null) {
      _showError(error);
    } else {
      _scrollToBottom();
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(source: source, imageQuality: 80);
      if (picked == null) return;
      await _sendAttachment(
        filename: picked.name,
        bytes: await picked.readAsBytes(),
        mimeType: OdooAttachment.guessMimetype(picked.name, fallback: 'image/jpeg'),
      );
    } catch (_) {
      _showError('No se pudo seleccionar la imagen.');
    }
  }

  Future<void> _pickFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(withData: true);
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes ??
          (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (bytes == null) return;
      await _sendAttachment(filename: file.name, bytes: bytes);
    } catch (_) {
      _showError('No se pudo seleccionar el archivo.');
    }
  }

  Future<void> _sendVoiceNote(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      await _sendAttachment(
        filename: filePath.split('/').last,
        bytes: bytes,
        mimeType: 'audio/mp4',
      );
    } catch (_) {
      _showError('No se pudo enviar la nota de voz.');
    }
  }

  void _showAttachmentPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => _AttachmentPickerSheet(
        onSelected: (choice) {
          Navigator.of(sheetContext).pop();
          switch (choice) {
            case _AttachChoice.camera:
              _pickImage(ImageSource.camera);
            case _AttachChoice.gallery:
              _pickImage(ImageSource.gallery);
            case _AttachChoice.file:
              _pickFile();
          }
        },
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final state = ref.watch(chatControllerProvider(widget.channelId));
    final controller = _controller;
    final repository = ref.watch(chatRepositoryProvider);
    final channel = ref.watch(
      channelsControllerProvider.select((s) {
        for (final c in s.channels) {
          if (c.id == widget.channelId) return c;
        }
        return null;
      }),
    );
    final currentPartnerId = ref.watch(
      authControllerProvider.select((s) => s.activeProfile?.partnerId),
    );
    final title = channel?.name ??
        (widget.channelName?.isNotEmpty == true
            ? widget.channelName!
            : 'Canal #${widget.channelId}');

    // Keep the newest message in view when it arrives while we're at the bottom.
    ref.listen<ChatState>(chatControllerProvider(widget.channelId), (prev, next) {
      final grew = (prev?.messages.length ?? 0) < next.messages.length;
      final newestChanged = prev?.messages.isNotEmpty == true &&
          next.messages.isNotEmpty &&
          prev!.messages.last.id != next.messages.last.id;
      if (grew && newestChanged && !_showJumpToBottom) _scrollToBottom();
    });

    return Scaffold(
      backgroundColor: ChatPalette.of(context).chatBackground,
      appBar: AppBar(
        titleSpacing: 0,
        title: _ChatHeader(
          title: title,
          channel: channel,
          repository: repository,
        ),
        actions: <Widget>[
          if (config.enableVoip)
            IconButton(
              tooltip: 'Llamar',
              icon: const Icon(Icons.call_outlined),
              onPressed: () => context.push('/call/${widget.channelId}', extra: title),
            ),
          IconButton(
            tooltip: 'Actualizar mensajes',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: controller.refresh,
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (state.status is ChatOffline)
            OfflineBanner(
              message: (state.status as ChatOffline).message,
              onRetry: controller.retryPending,
            ),
          Expanded(
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: _MessagesListView(
                    state: state,
                    channel: channel,
                    scrollController: _scrollController,
                    currentPartnerId: currentPartnerId,
                    repository: repository,
                    onRetry: controller.refresh,
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 12,
                  child: AnimatedScale(
                    scale: _showJumpToBottom ? 1 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: FloatingActionButton.small(
                      heroTag: 'jump_to_bottom_${widget.channelId}',
                      tooltip: 'Ir al último mensaje',
                      onPressed: _scrollToBottom,
                      child: const Icon(Icons.keyboard_arrow_down_rounded),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _MessageComposerBar(
            controller: _composerController,
            isSending: state.isSending,
            onAttach: _showAttachmentPicker,
            onSend: _sendText,
            onVoiceNoteRecorded: _sendVoiceNote,
          ),
        ],
      ),
    );
  }
}

class _ChatHeader extends StatelessWidget {
  const _ChatHeader({
    required this.title,
    required this.channel,
    required this.repository,
  });

  final String title;
  final OdooChannel? channel;
  final ChatRepository repository;

  String? _subtitle() {
    final c = channel;
    if (c == null) return null;
    if (c.isChat) return 'Mensaje directo';
    if (c.isGroup) {
      return c.memberNames.isNotEmpty
          ? 'Tú, ${c.memberNames.join(', ')}'
          : '${c.memberCount} miembros';
    }
    final members = c.memberCount > 0 ? '${c.memberCount} miembros' : null;
    if (c.description.isNotEmpty && members != null) return '$members · ${c.description}';
    return members ?? (c.description.isNotEmpty ? c.description : null);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final subtitle = _subtitle();
    final avatar = channel != null
        ? ConversationAvatar(
            channel: channel!,
            radius: 20,
            partnerAvatarUrl: repository.partnerAvatarUrl,
            headers: repository.authHeaders,
          )
        : AvatarCircle(label: title, radius: 20);

    return Row(
      children: <Widget>[
        avatar,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (subtitle != null)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A row of the chat timeline: either a day separator or a message.
sealed class _TimelineEntry {
  const _TimelineEntry();
}

final class _DayEntry extends _TimelineEntry {
  const _DayEntry(this.date);
  final DateTime date;
}

final class _MessageEntry extends _TimelineEntry {
  const _MessageEntry(this.message, {required this.isFirstInGroup, required this.isLastInGroup});
  final OdooMessage message;
  final bool isFirstInGroup;
  final bool isLastInGroup;
}

List<_TimelineEntry> _buildTimeline(List<OdooMessage> messages) {
  bool sameGroup(OdooMessage a, OdooMessage b) =>
      !a.isSystemNotification &&
      !b.isSystemNotification &&
      a.authorId == b.authorId &&
      a.authorName == b.authorName &&
      DateLabels.isSameDay(a.date, b.date) &&
      b.date.difference(a.date).abs() <= _groupingWindow;

  final entries = <_TimelineEntry>[];
  for (var i = 0; i < messages.length; i++) {
    final message = messages[i];
    final prev = i > 0 ? messages[i - 1] : null;
    final next = i < messages.length - 1 ? messages[i + 1] : null;
    if (prev == null || !DateLabels.isSameDay(prev.date, message.date)) {
      entries.add(_DayEntry(message.date));
    }
    entries.add(
      _MessageEntry(
        message,
        isFirstInGroup: prev == null || !sameGroup(prev, message),
        isLastInGroup: next == null || !sameGroup(message, next),
      ),
    );
  }
  return entries;
}

class _MessagesListView extends StatelessWidget {
  const _MessagesListView({
    required this.state,
    required this.channel,
    required this.scrollController,
    required this.currentPartnerId,
    required this.repository,
    required this.onRetry,
  });

  final ChatState state;
  final OdooChannel? channel;
  final ScrollController scrollController;
  final int? currentPartnerId;
  final ChatRepository repository;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final status = state.status;
    if (status is ChatLoading && state.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (status is ChatError && state.messages.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'No se pudieron cargar los mensajes',
        message: status.message,
        actionLabel: 'Reintentar',
        onAction: onRetry,
        isError: true,
      );
    }
    if (state.messages.isEmpty) {
      return EmptyState(
        icon: Icons.waving_hand_rounded,
        title: 'Aún no hay mensajes',
        message: channel?.isChat == true
            ? '¡Saluda a ${channel!.name.split(' ').first}!'
            : 'Inicia la conversación.',
      );
    }

    final timeline = _buildTimeline(state.messages);
    final showAuthors = channel == null || !channel!.isChat;
    final extra = state.hasMore ? 1 : 0;

    return ListView.builder(
      controller: scrollController,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      itemCount: timeline.length + extra,
      itemBuilder: (context, index) {
        if (index == timeline.length) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: state.isLoadingMore
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const SizedBox(height: 22),
            ),
          );
        }
        final entry = timeline[timeline.length - 1 - index];
        return switch (entry) {
          _DayEntry(:final date) => _DaySeparator(date: date),
          _MessageEntry(:final message, :final isFirstInGroup, :final isLastInGroup) =>
            message.isSystemNotification
                ? _SystemMessage(message: message)
                : _MessageBubble(
                    key: ValueKey<int>(message.id),
                    message: message,
                    isMine: currentPartnerId != null && message.authorId == currentPartnerId,
                    showAuthor: showAuthors,
                    isFirstInGroup: isFirstInGroup,
                    isLastInGroup: isLastInGroup,
                    repository: repository,
                  ),
        };
      },
    );
  }
}

class _DaySeparator extends StatelessWidget {
  const _DaySeparator({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            DateLabels.daySeparator(date),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ),
    );
  }
}

class _SystemMessage extends StatelessWidget {
  const _SystemMessage({required this.message});

  final OdooMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = HtmlSanitizer.toPlainText(message.bodyHtml);
    final text = body.isEmpty ? message.authorName : '${message.authorName} $body';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 32),
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.showAuthor,
    required this.isFirstInGroup,
    required this.isLastInGroup,
    required this.repository,
  });

  final OdooMessage message;
  final bool isMine;
  final bool showAuthor;
  final bool isFirstInGroup;
  final bool isLastInGroup;
  final ChatRepository repository;

  static const double _avatarRadius = 16;

  BorderRadius _radius() {
    const big = Radius.circular(20);
    const small = Radius.circular(6);
    // Corners on the sender's side shrink between grouped messages.
    final top = isFirstInGroup ? big : small;
    final bottom = isLastInGroup ? big : small;
    return BorderRadius.only(
      topLeft: isMine ? big : top,
      bottomLeft: isMine ? big : bottom,
      topRight: isMine ? top : big,
      bottomRight: isMine ? bottom : big,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = ChatPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bubbleColor = isMine ? palette.outgoingBubble : palette.incomingBubble;
    final textColor = isMine ? palette.onOutgoingBubble : palette.onIncomingBubble;
    final maxWidth = MediaQuery.sizeOf(context).width * 0.78;
    final hasText = HtmlSanitizer.toPlainText(message.bodyHtml).isNotEmpty;
    final onlyImages = !hasText &&
        message.attachments.isNotEmpty &&
        message.attachments.every((a) => a.kind == AttachmentKind.image);
    final withAvatar = showAuthor && !isMine;

    final meta = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          DateFormat.Hm().format(message.date),
          style: text.labelSmall?.copyWith(
            color: onlyImages ? Colors.white : textColor.withValues(alpha: 0.7),
            fontSize: 11,
          ),
        ),
        if (isMine) ...<Widget>[
          const SizedBox(width: 3),
          Icon(
            message.isPendingOffline ? Icons.schedule_rounded : Icons.done_rounded,
            size: 14,
            color: onlyImages ? Colors.white : textColor.withValues(alpha: 0.7),
          ),
        ],
      ],
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (withAvatar && isFirstInGroup)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(
              message.authorName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelLarge?.copyWith(
                color: AvatarCircle.colorFor(message.authorName),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        for (final attachment in message.attachments)
          Padding(
            padding: onlyImages ? const EdgeInsets.all(3) : const EdgeInsets.fromLTRB(6, 6, 6, 0),
            child: _AttachmentView(
              attachment: attachment,
              repository: repository,
              foreground: textColor,
              isMine: isMine,
            ),
          ),
        if (hasText)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: HtmlWidget(
              message.bodyHtml,
              textStyle: text.bodyLarge?.copyWith(color: textColor, height: 1.3),
            ),
          ),
        if (!onlyImages)
          Align(
            alignment: Alignment.bottomRight,
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 10, 6),
              child: meta,
            ),
          ),
      ],
    );

    final bubble = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, minWidth: 72),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: _radius(),
          boxShadow: isMine
              ? null
              : <BoxShadow>[
                  BoxShadow(
                    color: scheme.shadow.withValues(alpha: 0.06),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: _radius(),
          child: onlyImages
              ? Stack(
                  children: <Widget>[
                    content,
                    Positioned(
                      right: 10,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: meta,
                      ),
                    ),
                  ],
                )
              : content,
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(
        top: isFirstInGroup ? 8 : 2,
        left: isMine ? 48 : 0,
        right: isMine ? 0 : 48,
      ),
      child: Row(
        mainAxisAlignment: isMine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          if (withAvatar) ...<Widget>[
            if (isLastInGroup)
              AvatarCircle(
                label: message.authorName,
                radius: _avatarRadius,
                imageUrl: message.authorId != null
                    ? repository.partnerAvatarUrl(message.authorId!)
                    : null,
                headers: repository.authHeaders,
              )
            else
              const SizedBox(width: _avatarRadius * 2),
            const SizedBox(width: 6),
          ],
          Flexible(child: bubble),
        ],
      ),
    );
  }
}

class _AttachmentView extends StatelessWidget {
  const _AttachmentView({
    required this.attachment,
    required this.repository,
    required this.foreground,
    required this.isMine,
  });

  final OdooAttachment attachment;
  final ChatRepository repository;
  final Color foreground;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    switch (attachment.kind) {
      case AttachmentKind.image:
        final url = repository.attachmentImageUrl(attachment.id);
        return GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) => _ImageViewer(
                url: repository.attachmentImageUrl(attachment.id, width: 2048),
                headers: repository.authHeaders,
                heroTag: 'attachment_${attachment.id}',
                title: attachment.name,
              ),
            ),
          ),
          child: Hero(
            tag: 'attachment_${attachment.id}',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320, minWidth: 180),
                child: Image.network(
                  url,
                  headers: repository.authHeaders,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, progress) => progress == null
                      ? child
                      : Container(
                          width: 220,
                          height: 180,
                          color: foreground.withValues(alpha: 0.08),
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(strokeWidth: 2),
                        ),
                  errorBuilder: (_, __, ___) => _FileTile(
                    attachment: attachment,
                    foreground: foreground,
                  ),
                ),
              ),
            ),
          ),
        );
      case AttachmentKind.audio:
        return Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
          child: VoiceNotePlayer(
            key: ValueKey<int>(attachment.id),
            audioUrl: repository.attachmentUrl(attachment.id),
            headers: repository.authHeaders,
            label: 'Nota de voz',
            foregroundColor: foreground,
          ),
        );
      case AttachmentKind.video:
      case AttachmentKind.pdf:
      case AttachmentKind.file:
        return _FileTile(attachment: attachment, foreground: foreground);
    }
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({required this.attachment, required this.foreground});

  final OdooAttachment attachment;
  final Color foreground;

  IconData get _icon => switch (attachment.kind) {
        AttachmentKind.pdf => Icons.picture_as_pdf_rounded,
        AttachmentKind.video => Icons.movie_rounded,
        AttachmentKind.image => Icons.image_rounded,
        AttachmentKind.audio => Icons.audiotrack_rounded,
        AttachmentKind.file => Icons.insert_drive_file_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final details = <String>[
      if (attachment.extension.isNotEmpty) attachment.extension,
      if (attachment.readableSize.isNotEmpty) attachment.readableSize,
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: foreground.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_icon, color: foreground),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  attachment.name.isNotEmpty ? attachment.name : 'Archivo adjunto',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (details.isNotEmpty)
                  Text(
                    details,
                    style: text.labelSmall?.copyWith(color: foreground.withValues(alpha: 0.7)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer({
    required this.url,
    required this.headers,
    required this.heroTag,
    required this.title,
  });

  final String url;
  final Map<String, String> headers;
  final String heroTag;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: Hero(
          tag: heroTag,
          child: InteractiveViewer(
            maxScale: 5,
            child: Image.network(url, headers: headers, fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}

class _MessageComposerBar extends StatefulWidget {
  const _MessageComposerBar({
    required this.controller,
    required this.isSending,
    required this.onAttach,
    required this.onSend,
    required this.onVoiceNoteRecorded,
  });

  final TextEditingController controller;
  final bool isSending;
  final VoidCallback onAttach;
  final VoidCallback onSend;
  final ValueChanged<String> onVoiceNoteRecorded;

  @override
  State<_MessageComposerBar> createState() => _MessageComposerBarState();
}

class _MessageComposerBarState extends State<_MessageComposerBar> {
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    final hasText = widget.controller.text.trim().isNotEmpty;
    if (hasText != _hasText) setState(() => _hasText = hasText);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    IconButton(
                      tooltip: 'Adjuntar archivo o foto',
                      onPressed: widget.isSending ? null : widget.onAttach,
                      icon: Icon(Icons.add_circle_outline_rounded, color: scheme.onSurfaceVariant),
                    ),
                    Expanded(
                      child: TextField(
                        controller: widget.controller,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        keyboardType: TextInputType.multiline,
                        decoration: const InputDecoration(
                          hintText: 'Mensaje',
                          filled: false,
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    if (!_hasText)
                      VoiceNoteRecorder(
                        enabled: !widget.isSending,
                        onVoiceNoteRecorded: widget.onVoiceNoteRecorded,
                      ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: _hasText || widget.isSending
                  ? SizedBox(
                      key: const ValueKey<String>('send'),
                      width: 50,
                      height: 50,
                      child: IconButton.filled(
                        tooltip: 'Enviar mensaje',
                        onPressed: widget.isSending ? null : widget.onSend,
                        icon: widget.isSending
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onPrimary,
                                ),
                              )
                            : const Icon(Icons.send_rounded),
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey<String>('idle')),
            ),
          ],
        ),
      ),
    );
  }
}

enum _AttachChoice { camera, gallery, file }

class _AttachmentPickerSheet extends StatelessWidget {
  const _AttachmentPickerSheet({required this.onSelected});

  final ValueChanged<_AttachChoice> onSelected;

  @override
  Widget build(BuildContext context) {
    Widget option(_AttachChoice choice, IconData icon, String label, Color color) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onSelected(choice),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: <Widget>[
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: color, size: 28),
                ),
                const SizedBox(height: 8),
                Text(label, style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
          ),
        ),
      );
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Row(
          children: <Widget>[
            option(_AttachChoice.camera, Icons.photo_camera_rounded, 'Cámara', const Color(0xFFE17055)),
            option(_AttachChoice.gallery, Icons.photo_library_rounded, 'Galería', const Color(0xFF6C5CE7)),
            option(_AttachChoice.file, Icons.insert_drive_file_rounded, 'Documento', const Color(0xFF0984E3)),
          ],
        ),
      ),
    );
  }
}
