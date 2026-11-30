import 'package:flutter/material.dart';

import '../../data/models/odoo_channel.dart';
import 'avatar_circle.dart';

/// Avatar for a conversation: the other person's photo for 1:1 chats, stacked
/// members for groups and a colored "#" for channels.
class ConversationAvatar extends StatelessWidget {
  const ConversationAvatar({
    super.key,
    required this.channel,
    required this.partnerAvatarUrl,
    required this.headers,
    this.radius = 26,
  });

  final OdooChannel channel;
  final String Function(int partnerId) partnerAvatarUrl;
  final Map<String, String> headers;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (channel.isChat) {
      final partnerId = channel.counterpartPartnerId;
      return AvatarCircle(
        label: channel.name,
        radius: radius,
        imageUrl: partnerId != null ? partnerAvatarUrl(partnerId) : null,
        headers: headers,
      );
    }
    if (channel.isGroup) {
      return GroupAvatar(
        names: channel.memberNames,
        radius: radius,
        imageUrls: channel.memberPartnerIds
            .take(2)
            .map(partnerAvatarUrl)
            .toList(growable: false),
        headers: headers,
      );
    }
    return AvatarCircle(
      label: channel.name,
      radius: radius,
      icon: Icons.tag_rounded,
    );
  }
}
