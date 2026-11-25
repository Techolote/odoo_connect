import 'package:flutter/foundation.dart';

import '../../core/utils/html_sanitizer.dart';

/// Immutable representation of an Odoo 18 `discuss.channel`.
@immutable
class OdooChannel {
  const OdooChannel({
    required this.id,
    required this.name,
    required this.channelType,
    this.unreadCount = 0,
    this.lastMessagePreview = '',
    this.lastMessageDate,
    this.isMuted = false,
  });

  factory OdooChannel.fromJson(Map<String, dynamic> json) {
    final rawPreview = (json['last_message_preview'] as String?) ??
        (json['description'] is String ? json['description'] as String : '');
    final rawDate = (json['last_message_date'] as String?) ??
        (json['last_interest_dt'] is String
            ? json['last_interest_dt'] as String
            : null) ??
        (json['write_date'] is String ? json['write_date'] as String : null);

    return OdooChannel(
      id: (json['id'] as num).toInt(),
      name: (json['name'] is String && (json['name'] as String).isNotEmpty)
          ? json['name'] as String
          : 'Channel #${json['id']}',
      channelType: (json['channel_type'] as String?) ?? 'channel',
      unreadCount: (json['unread_count'] as num?)?.toInt() ??
          (json['message_unread_counter'] as num?)?.toInt() ??
          0,
      lastMessagePreview: HtmlSanitizer.toPlainText(rawPreview, maxLength: 120),
      lastMessageDate: _parseOdooDate(rawDate),
      isMuted: (json['is_muted'] as bool?) ?? false,
    );
  }

  final int id;
  final String name;
  final String channelType;
  final int unreadCount;
  final String lastMessagePreview;
  final DateTime? lastMessageDate;
  final bool isMuted;

  bool get isDirectMessage => channelType == 'chat' || channelType == 'group';

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'channel_type': channelType,
      'unread_count': unreadCount,
      'last_message_preview': lastMessagePreview,
      'last_message_date': lastMessageDate?.toUtc().toIso8601String(),
      'is_muted': isMuted,
    };
  }

  OdooChannel copyWith({
    int? id,
    String? name,
    String? channelType,
    int? unreadCount,
    String? lastMessagePreview,
    DateTime? lastMessageDate,
    bool? isMuted,
  }) {
    return OdooChannel(
      id: id ?? this.id,
      name: name ?? this.name,
      channelType: channelType ?? this.channelType,
      unreadCount: unreadCount ?? this.unreadCount,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageDate: lastMessageDate ?? this.lastMessageDate,
      isMuted: isMuted ?? this.isMuted,
    );
  }

  static DateTime? _parseOdooDate(String? value) {
    if (value == null || value.isEmpty) return null;
    final normalized = value.contains('T') ? value : '${value.replaceFirst(' ', 'T')}Z';
    return DateTime.tryParse(normalized)?.toLocal();
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is OdooChannel &&
        other.id == id &&
        other.name == name &&
        other.channelType == channelType &&
        other.unreadCount == unreadCount &&
        other.lastMessagePreview == lastMessagePreview &&
        other.lastMessageDate == lastMessageDate &&
        other.isMuted == isMuted;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        channelType,
        unreadCount,
        lastMessagePreview,
        lastMessageDate,
        isMuted,
      );
}
