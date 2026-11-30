import 'package:flutter/foundation.dart';

import 'odoo_attachment.dart';

/// Immutable representation of an Odoo 18 `mail.message`.
@immutable
class OdooMessage {
  const OdooMessage({
    required this.id,
    required this.channelId,
    required this.authorName,
    required this.authorId,
    required this.bodyHtml,
    required this.date,
    this.attachments = const <OdooAttachment>[],
    this.messageType = 'comment',
    this.isPendingOffline = false,
  });

  factory OdooMessage.fromJson(
    Map<String, dynamic> json, {
    int? fallbackChannelId,
  }) {
    int? parsedAuthorId;
    var parsedAuthorName = 'Odoo';

    final rawAuthor = json['author_id'];
    if (rawAuthor is List<dynamic> && rawAuthor.length >= 2) {
      parsedAuthorId = (rawAuthor[0] as num?)?.toInt();
      parsedAuthorName = (rawAuthor[1] as String?) ?? 'Odoo';
    } else if (rawAuthor is num) {
      parsedAuthorId = rawAuthor.toInt();
      parsedAuthorName = (json['author_name'] as String?) ?? 'Odoo';
    } else if (json['author_name'] is String) {
      parsedAuthorName = json['author_name'] as String;
    } else if (json['email_from'] is String &&
        (json['email_from'] as String).isNotEmpty) {
      parsedAuthorName = json['email_from'] as String;
    }

    final attachments = <OdooAttachment>[];
    final rawAttachments = json['attachments'] ?? json['attachment_ids'];
    if (rawAttachments is List<dynamic>) {
      for (final item in rawAttachments) {
        if (item is num) {
          attachments.add(OdooAttachment(id: item.toInt()));
        } else if (item is Map<String, dynamic> && item['id'] is num) {
          attachments.add(OdooAttachment.fromJson(item));
        }
      }
    }

    final channelId = (json['channel_id'] as num?)?.toInt() ??
        (json['res_id'] as num?)?.toInt() ??
        fallbackChannelId ??
        0;

    final rawDate = (json['date'] is String ? json['date'] as String : null) ??
        DateTime.now().toUtc().toIso8601String();

    return OdooMessage(
      id: (json['id'] as num?)?.toInt() ?? 0,
      channelId: channelId,
      authorName: parsedAuthorName,
      authorId: parsedAuthorId,
      bodyHtml: (json['body'] is String ? json['body'] as String : null) ??
          (json['body_html'] as String?) ??
          '',
      date: _parseOdooDate(rawDate),
      attachments: List<OdooAttachment>.unmodifiable(attachments),
      messageType: (json['message_type'] as String?) ?? 'comment',
      isPendingOffline: (json['is_pending_offline'] as bool?) ?? false,
    );
  }

  final int id;
  final int channelId;
  final String authorName;
  final int? authorId;
  final String bodyHtml;
  final DateTime date;
  final List<OdooAttachment> attachments;
  final String messageType;
  final bool isPendingOffline;

  List<int> get attachmentIds =>
      attachments.map((a) => a.id).toList(growable: false);

  /// System events such as "joined the channel" or "pinned a message".
  bool get isSystemNotification => messageType == 'notification';

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'channel_id': channelId,
      'author_name': authorName,
      'author_id': authorId,
      'body_html': bodyHtml,
      'date': date.toUtc().toIso8601String(),
      'attachments': attachments.map((a) => a.toJson()).toList(growable: false),
      'message_type': messageType,
      'is_pending_offline': isPendingOffline,
    };
  }

  OdooMessage copyWith({
    int? id,
    int? channelId,
    String? authorName,
    int? authorId,
    String? bodyHtml,
    DateTime? date,
    List<OdooAttachment>? attachments,
    String? messageType,
    bool? isPendingOffline,
  }) {
    return OdooMessage(
      id: id ?? this.id,
      channelId: channelId ?? this.channelId,
      authorName: authorName ?? this.authorName,
      authorId: authorId ?? this.authorId,
      bodyHtml: bodyHtml ?? this.bodyHtml,
      date: date ?? this.date,
      attachments: attachments ?? this.attachments,
      messageType: messageType ?? this.messageType,
      isPendingOffline: isPendingOffline ?? this.isPendingOffline,
    );
  }

  static DateTime _parseOdooDate(String value) {
    final normalized =
        value.contains('T') ? value : '${value.replaceFirst(' ', 'T')}Z';
    return DateTime.tryParse(normalized)?.toLocal() ?? DateTime.now();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OdooMessage &&
        other.id == id &&
        other.channelId == channelId &&
        other.authorName == authorName &&
        other.authorId == authorId &&
        other.bodyHtml == bodyHtml &&
        other.date == date &&
        listEquals(other.attachments, attachments) &&
        other.messageType == messageType &&
        other.isPendingOffline == isPendingOffline;
  }

  @override
  int get hashCode => Object.hash(
        id,
        channelId,
        authorName,
        authorId,
        bodyHtml,
        date,
        Object.hashAll(attachments),
        messageType,
        isPendingOffline,
      );
}
