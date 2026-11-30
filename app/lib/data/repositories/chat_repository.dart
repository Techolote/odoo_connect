import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/result.dart';
import '../models/odoo_attachment.dart';
import '../models/odoo_channel.dart';
import '../models/odoo_message.dart';
import '../services/odoo_rpc_client.dart';
import '../services/odoo_websocket_service.dart';
import '../services/offline_cache_service.dart';

class ChatRepository {
  ChatRepository({
    required OdooRpcClient rpcClient,
    required OdooWebSocketService webSocketService,
    required OfflineCacheService cacheService,
  })  : _rpcClient = rpcClient,
        _webSocketService = webSocketService,
        _cacheService = cacheService;

  final OdooRpcClient _rpcClient;
  final OdooWebSocketService _webSocketService;
  final OfflineCacheService _cacheService;

  Stream<Map<String, dynamic>> get realtimeEvents => _webSocketService.events;
  Stream<bool> get websocketConnected => _webSocketService.connectionStatus;
  bool get isWebSocketConnected => _webSocketService.isConnected;

  String attachmentUrl(int attachmentId) =>
      _rpcClient.attachmentContentUrl(attachmentId);
  Map<String, String> get authHeaders => _rpcClient.authHeaders;
  String partnerAvatarUrl(int partnerId) =>
      _rpcClient.partnerAvatarUrl(partnerId);
  String attachmentImageUrl(int attachmentId, {int width = 720}) =>
      _rpcClient.attachmentImageUrl(attachmentId, width: width);

  List<OdooChannel> getCachedChannels(String profileId) {
    return _cacheService.getCachedChannels(profileId);
  }

  Future<Result<List<OdooChannel>>> fetchChannels(String profileId) async {
    final result = await _rpcClient.fetchChannels();
    return result.when(
      success: (channels) async {
        await _cacheService.cacheChannels(profileId, channels);
        final busChannels = channels
            .map((c) => 'discuss.channel_${c.id}')
            .toList(growable: false);
        _webSocketService.updateSubscribedChannels(busChannels);
        return Success<List<OdooChannel>>(channels);
      },
      failure: (message, error) => Failure<List<OdooChannel>>(
        message,
        error: error,
      ),
    );
  }

  Future<Result<void>> markChannelAsRead(int channelId, int lastMessageId) =>
      _rpcClient.markChannelAsRead(channelId, lastMessageId);

  List<OdooMessage> getCachedMessages(String profileId, int channelId) {
    final cached = _cacheService.getCachedMessages(profileId, channelId);
    final pending = _cacheService.getPendingMessages(
      profileId,
      channelId: channelId,
    );
    return <OdooMessage>[...cached, ...pending];
  }

  Future<Result<List<OdooMessage>>> fetchMessages(
    String profileId,
    int channelId, {
    int limit = 30,
    int? beforeId,
    int? afterId,
  }) async {
    final result = await _rpcClient.fetchMessages(
      channelId,
      limit: limit,
      beforeId: beforeId,
      afterId: afterId,
    );

    return result.when(
      success: (messages) async {
        if (beforeId == null && afterId == null) {
          await _cacheService.cacheMessages(profileId, channelId, messages);
          final pending = _cacheService.getPendingMessages(
            profileId,
            channelId: channelId,
          );
          return Success<List<OdooMessage>>(<OdooMessage>[
            ...messages,
            ...pending,
          ]);
        }
        return Success<List<OdooMessage>>(messages);
      },
      failure: (message, error) => Failure<List<OdooMessage>>(
        message,
        error: error,
      ),
    );
  }

  Future<Result<OdooMessage>> sendMessage({
    required String profileId,
    required int channelId,
    required String body,
    required String authorName,
    int? authorId,
    List<OdooAttachment> attachments = const <OdooAttachment>[],
  }) async {
    final attachmentIds =
        attachments.map((a) => a.id).toList(growable: false);
    // Odoo escapes plain-text bodies; mirror that for the optimistic copy.
    final bodyHtml = body.isEmpty
        ? ''
        : '<p>${const HtmlEscape(HtmlEscapeMode.element).convert(body).replaceAll('\n', '<br>')}</p>';
    final postResult = await _rpcClient.postMessage(
      channelId,
      body,
      attachmentIds: attachmentIds,
    );

    return postResult.when(
      success: (messageId) async {
        final message = OdooMessage(
          id: messageId > 0 ? messageId : DateTime.now().millisecondsSinceEpoch,
          channelId: channelId,
          authorName: authorName,
          authorId: authorId,
          bodyHtml: bodyHtml,
          date: DateTime.now(),
          attachments: attachments,
          isPendingOffline: false,
        );
        return Success<OdooMessage>(message);
      },
      failure: (errorMessage, error) async {
        final pendingMessage = OdooMessage(
          id: -DateTime.now().millisecondsSinceEpoch,
          channelId: channelId,
          authorName: authorName,
          authorId: authorId,
          bodyHtml: bodyHtml,
          date: DateTime.now(),
          attachments: attachments,
          isPendingOffline: true,
        );
        await _cacheService.enqueuePendingMessage(profileId, pendingMessage);
        return Success<OdooMessage>(pendingMessage);
      },
    );
  }

  Future<Result<int>> uploadAttachment({
    required int channelId,
    required String filename,
    required Uint8List bytes,
    required String mimeType,
  }) {
    return _rpcClient.uploadAttachment(
      channelId: channelId,
      filename: filename,
      bytes: bytes,
      mimeType: mimeType,
    );
  }

  Future<int> flushPendingMessages(String profileId) async {
    final pending = _cacheService.getPendingMessages(profileId);
    var flushedCount = 0;
    for (final msg in pending) {
      final plainBody = msg.bodyHtml
          .replaceAll(RegExp(r'^<p>|</p>$'), '')
          .replaceAll('<br>', '\n')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&')
          .trim();
      final result = await _rpcClient.postMessage(
        msg.channelId,
        plainBody,
        attachmentIds: msg.attachmentIds,
      );
      if (result.isSuccess) {
        await _cacheService.removePendingMessage(profileId, msg.id);
        flushedCount += 1;
      }
    }
    return flushedCount;
  }
}

final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  return ChatRepository(
    rpcClient: ref.watch(odooRpcClientProvider),
    webSocketService: ref.watch(odooWebSocketServiceProvider),
    cacheService: ref.watch(offlineCacheServiceProvider),
  );
});

final webSocketConnectedProvider = StreamProvider<bool>((ref) async* {
  final repository = ref.watch(chatRepositoryProvider);
  yield repository.isWebSocketConnected;
  yield* repository.websocketConnected;
});
