import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart'
    show HtmlWidget;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../../core/config/app_config.dart';
import '../../data/models/odoo_message.dart';
import '../../shared/widgets/offline_banner.dart';
import '../auth/auth_controller.dart';
import 'chat_controller.dart';
import 'widgets/voice_note_player.dart';
import 'widgets/voice_note_recorder.dart';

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

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.pixels <= 80) {
      ref.read(chatControllerProvider(widget.channelId).notifier).loadOlder();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _composerController.dispose();
    super.dispose();
  }

  Future<void> _sendText() async {
    final text = _composerController.text.trim();
    if (text.isEmpty) return;
    _composerController.clear();
    await ref
        .read(chatControllerProvider(widget.channelId).notifier)
        .sendText(text);
    _scrollToBottom();
  }

  Future<void> _pickImage() async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 75,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      final error = await ref
          .read(chatControllerProvider(widget.channelId).notifier)
          .sendAttachment(
            filename: picked.name,
            bytes: bytes,
            mimeType: 'image/jpeg',
          );
      if (error != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error)),
        );
      } else {
        _scrollToBottom();
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to pick image.')),
      );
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

      final error = await ref
          .read(chatControllerProvider(widget.channelId).notifier)
          .sendAttachment(
            filename: file.name,
            bytes: bytes,
            mimeType: 'application/octet-stream',
          );
      if (error != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error)),
        );
      } else {
        _scrollToBottom();
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to pick file.')),
      );
    }
  }

  Future<void> _sendVoiceNote(String filePath) async {
    try {
      final file = File(filePath);
      final bytes = await file.readAsBytes();
      final filename = filePath.split('/').last;
      final error = await ref
          .read(chatControllerProvider(widget.channelId).notifier)
          .sendAttachment(
            filename: filename,
            bytes: bytes,
            mimeType: 'audio/mp4',
            caption: 'Voice note',
          );
      if (error != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error)),
        );
      } else {
        _scrollToBottom();
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to send voice note.')),
      );
    }
  }

  void _showAttachmentPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => _AttachmentPickerSheet(
        onPickImage: () {
          Navigator.of(sheetContext).pop();
          _pickImage();
        },
        onPickFile: () {
          Navigator.of(sheetContext).pop();
          _pickFile();
        },
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final state = ref.watch(chatControllerProvider(widget.channelId));
    final controller =
        ref.read(chatControllerProvider(widget.channelId).notifier);
    final currentPartnerId = ref.watch(
      authControllerProvider.select((s) => s.activeProfile?.partnerId),
    );
    final title = widget.channelName?.isNotEmpty == true
        ? widget.channelName!
        : 'Channel #${widget.channelId}';

    return Scaffold(
      appBar: AppBar(
        title: Text(title, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          if (config.enableVoip)
            IconButton(
              tooltip: 'Start VoIP call',
              icon: const Icon(Icons.call_outlined),
              onPressed: () =>
                  context.push('/call/${widget.channelId}', extra: title),
            ),
          IconButton(
            tooltip: 'Refresh messages',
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
            child: _MessagesListView(
              state: state,
              scrollController: _scrollController,
              currentPartnerId: currentPartnerId,
              attachmentUrlBuilder: controller.attachmentUrl,
              authHeaders: controller.authHeaders,
              onLoadOlder: controller.loadOlder,
              onRetry: controller.refresh,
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

class _MessagesListView extends StatelessWidget {
  const _MessagesListView({
    required this.state,
    required this.scrollController,
    required this.currentPartnerId,
    required this.attachmentUrlBuilder,
    required this.authHeaders,
    required this.onLoadOlder,
    required this.onRetry,
  });

  final ChatState state;
  final ScrollController scrollController;
  final int? currentPartnerId;
  final String Function(int attachmentId) attachmentUrlBuilder;
  final Map<String, String> authHeaders;
  final Future<void> Function() onLoadOlder;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final status = state.status;
    if (status is ChatLoading && state.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (status is ChatError && state.messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(status.message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.messages.isEmpty) {
      return const Center(
        child: Text('No messages yet. Start the conversation!'),
      );
    }

    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      itemCount: state.messages.length + (state.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (state.hasMore && index == 0) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: state.isLoadingMore
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : TextButton(
                      onPressed: onLoadOlder,
                      child: const Text('Load earlier messages'),
                    ),
            ),
          );
        }
        final msgIndex = state.hasMore ? index - 1 : index;
        final message = state.messages[msgIndex];
        final isMine =
            currentPartnerId != null && message.authorId == currentPartnerId;
        return _MessageBubble(
          key: ValueKey<int>(message.id),
          message: message,
          isMine: isMine,
          attachmentUrlBuilder: attachmentUrlBuilder,
          authHeaders: authHeaders,
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    super.key,
    required this.message,
    required this.isMine,
    required this.attachmentUrlBuilder,
    required this.authHeaders,
  });

  final OdooMessage message;
  final bool isMine;
  final String Function(int attachmentId) attachmentUrlBuilder;
  final Map<String, String> authHeaders;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final bubbleColor = isMine
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHigh;
    final textColor =
        isMine ? colorScheme.onPrimaryContainer : colorScheme.onSurface;

    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Card(
          color: bubbleColor,
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (!isMine)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      message.authorName,
                      style: textTheme.labelMedium?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (message.bodyHtml.isNotEmpty)
                  HtmlWidget(
                    message.bodyHtml,
                    textStyle: textTheme.bodyMedium?.copyWith(color: textColor),
                  ),
                if (message.attachmentIds.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  ...message.attachmentIds.map(
                    (attachmentId) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: VoiceNotePlayer(
                        key: ValueKey<int>(attachmentId),
                        audioUrl: attachmentUrlBuilder(attachmentId),
                        headers: authHeaders,
                        label: 'Attachment #$attachmentId',
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      DateFormat.Hm().format(message.date),
                      style: textTheme.labelSmall?.copyWith(
                        color: textColor.withValues(alpha: 0.75),
                      ),
                    ),
                    if (message.isPendingOffline) ...<Widget>[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.schedule_rounded,
                        size: 14,
                        color: colorScheme.tertiary,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        'Pending offline',
                        style: textTheme.labelSmall?.copyWith(
                          color: colorScheme.tertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageComposerBar extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: 'Attach file or photo',
              onPressed: isSending ? null : onAttach,
              icon: const Icon(Icons.attach_file_rounded),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: const InputDecoration(
                  hintText: 'Write a message…',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            VoiceNoteRecorder(
              enabled: !isSending,
              onVoiceNoteRecorded: onVoiceNoteRecorded,
            ),
            IconButton.filled(
              tooltip: 'Send message',
              onPressed: isSending ? null : onSend,
              icon: isSending
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onPrimary,
                      ),
                    )
                  : const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentPickerSheet extends StatelessWidget {
  const _AttachmentPickerSheet({
    required this.onPickImage,
    required this.onPickFile,
  });

  final VoidCallback onPickImage;
  final VoidCallback onPickFile;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Photo from gallery'),
            onTap: onPickImage,
          ),
          ListTile(
            leading: const Icon(Icons.insert_drive_file_outlined),
            title: const Text('Document / file'),
            onTap: onPickFile,
          ),
        ],
      ),
    );
  }
}
