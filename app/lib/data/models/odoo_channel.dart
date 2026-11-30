import 'package:flutter/foundation.dart';

import '../../core/utils/html_sanitizer.dart';

/// Immutable representation of an Odoo 18 `discuss.channel` as seen by the
/// current user (their membership, unread count, last message…).
@immutable
class OdooChannel {
  const OdooChannel({
    required this.id,
    required this.name,
    required this.channelType,
    this.unreadCount = 0,
    this.lastMessagePreview = '',
    this.lastMessageDate,
    this.lastMessageAuthorId,
    this.lastMessageAuthorName = '',
    this.lastMessageHasAttachment = false,
    this.isMuted = false,
    this.description = '',
    this.memberCount = 0,
    this.memberNames = const <String>[],
    this.memberPartnerIds = const <int>[],
  });

  factory OdooChannel.fromJson(Map<String, dynamic> json) {
    final rawPreview = (json['last_message_preview'] as String?) ??
        (json['description'] is String ? json['description'] as String : '');
    final rawDate = (json['last_message_date'] as String?) ??
        (json['last_interest_dt'] is String
            ? json['last_interest_dt'] as String
            : null) ??
        (json['write_date'] is String ? json['write_date'] as String : null);

    final memberNames = (json['member_names'] as List<dynamic>?)
            ?.whereType<String>()
            .toList(growable: false) ??
        const <String>[];
    final memberPartnerIds = (json['member_partner_ids'] as List<dynamic>?)
            ?.whereType<num>()
            .map((n) => n.toInt())
            .toList(growable: false) ??
        const <int>[];
    final channelType = (json['channel_type'] as String?) ?? 'channel';
    final rawName = json['name'] is String ? (json['name'] as String).trim() : '';

    return OdooChannel(
      id: (json['id'] as num).toInt(),
      name: resolveDisplayName(
        id: (json['id'] as num).toInt(),
        rawName: rawName,
        channelType: channelType,
        customName: json['custom_channel_name'] is String
            ? json['custom_channel_name'] as String
            : '',
        memberNames: memberNames,
      ),
      channelType: channelType,
      unreadCount: (json['unread_count'] as num?)?.toInt() ??
          (json['message_unread_counter'] as num?)?.toInt() ??
          0,
      lastMessagePreview: HtmlSanitizer.toPlainText(rawPreview, maxLength: 120),
      lastMessageDate: _parseOdooDate(rawDate),
      lastMessageAuthorId: (json['last_message_author_id'] as num?)?.toInt(),
      lastMessageAuthorName: (json['last_message_author_name'] as String?) ?? '',
      lastMessageHasAttachment:
          (json['last_message_has_attachment'] as bool?) ?? false,
      isMuted: (json['is_muted'] as bool?) ?? false,
      description: json['description'] is String
          ? HtmlSanitizer.toPlainText(json['description'] as String)
          : '',
      memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
      memberNames: memberNames,
      memberPartnerIds: memberPartnerIds,
    );
  }

  /// Human friendly channel name, mirroring Odoo Discuss:
  /// * a personal rename (`custom_channel_name`) always wins;
  /// * direct chats show the other person ("Alice"), not "Alice, Bob";
  /// * unnamed groups list their members ("Alice, Bob and 2 others").
  static String resolveDisplayName({
    required int id,
    required String rawName,
    required String channelType,
    String customName = '',
    List<String> memberNames = const <String>[],
  }) {
    if (customName.trim().isNotEmpty) return customName.trim();
    if (channelType == 'chat' && memberNames.isNotEmpty) {
      return memberNames.first;
    }
    if (rawName.isNotEmpty) return rawName;
    if (channelType == 'group' && memberNames.isNotEmpty) {
      return joinNames(memberNames);
    }
    return channelType == 'chat' ? 'Mensaje directo' : 'Canal #$id';
  }

  static String joinNames(List<String> names, {int max = 3}) {
    if (names.isEmpty) return '';
    if (names.length == 1) return names.first;
    if (names.length <= max) {
      return '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';
    }
    final rest = names.length - max;
    return '${names.sublist(0, max).join(', ')} +$rest';
  }

  final int id;
  final String name;
  final String channelType;
  final int unreadCount;
  final String lastMessagePreview;
  final DateTime? lastMessageDate;
  final int? lastMessageAuthorId;
  final String lastMessageAuthorName;
  final bool lastMessageHasAttachment;
  final bool isMuted;
  final String description;
  final int memberCount;

  /// Names / partner ids of the *other* members (direct chats and groups only).
  final List<String> memberNames;
  final List<int> memberPartnerIds;

  bool get isDirectMessage => channelType == 'chat' || channelType == 'group';
  bool get isChat => channelType == 'chat';
  bool get isGroup => channelType == 'group';

  /// Partner shown as the avatar of a 1:1 chat.
  int? get counterpartPartnerId =>
      isChat && memberPartnerIds.isNotEmpty ? memberPartnerIds.first : null;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'channel_type': channelType,
      'unread_count': unreadCount,
      'last_message_preview': lastMessagePreview,
      'last_message_date': lastMessageDate?.toUtc().toIso8601String(),
      'last_message_author_id': lastMessageAuthorId,
      'last_message_author_name': lastMessageAuthorName,
      'last_message_has_attachment': lastMessageHasAttachment,
      'is_muted': isMuted,
      'description': description,
      'member_count': memberCount,
      'member_names': memberNames,
      'member_partner_ids': memberPartnerIds,
    };
  }

  OdooChannel copyWith({
    int? id,
    String? name,
    String? channelType,
    int? unreadCount,
    String? lastMessagePreview,
    DateTime? lastMessageDate,
    int? lastMessageAuthorId,
    String? lastMessageAuthorName,
    bool? lastMessageHasAttachment,
    bool? isMuted,
    String? description,
    int? memberCount,
    List<String>? memberNames,
    List<int>? memberPartnerIds,
  }) {
    return OdooChannel(
      id: id ?? this.id,
      name: name ?? this.name,
      channelType: channelType ?? this.channelType,
      unreadCount: unreadCount ?? this.unreadCount,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageDate: lastMessageDate ?? this.lastMessageDate,
      lastMessageAuthorId: lastMessageAuthorId ?? this.lastMessageAuthorId,
      lastMessageAuthorName:
          lastMessageAuthorName ?? this.lastMessageAuthorName,
      lastMessageHasAttachment:
          lastMessageHasAttachment ?? this.lastMessageHasAttachment,
      isMuted: isMuted ?? this.isMuted,
      description: description ?? this.description,
      memberCount: memberCount ?? this.memberCount,
      memberNames: memberNames ?? this.memberNames,
      memberPartnerIds: memberPartnerIds ?? this.memberPartnerIds,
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
        other.lastMessageAuthorId == lastMessageAuthorId &&
        other.lastMessageAuthorName == lastMessageAuthorName &&
        other.lastMessageHasAttachment == lastMessageHasAttachment &&
        other.isMuted == isMuted &&
        other.description == description &&
        other.memberCount == memberCount &&
        listEquals(other.memberNames, memberNames) &&
        listEquals(other.memberPartnerIds, memberPartnerIds);
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        channelType,
        unreadCount,
        lastMessagePreview,
        lastMessageDate,
        lastMessageAuthorId,
        lastMessageAuthorName,
        lastMessageHasAttachment,
        isMuted,
        description,
        memberCount,
        Object.hashAll(memberNames),
        Object.hashAll(memberPartnerIds),
      );
}
