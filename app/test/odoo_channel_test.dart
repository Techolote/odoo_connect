import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:odoo_connect/core/utils/date_labels.dart';
import 'package:odoo_connect/data/models/odoo_attachment.dart';
import 'package:odoo_connect/data/models/odoo_channel.dart';
import 'package:odoo_connect/shared/widgets/avatar_circle.dart';

void main() {
  group('OdooChannel.resolveDisplayName', () {
    test('direct chat shows the other person, not "Alice, Me"', () {
      expect(
        OdooChannel.resolveDisplayName(
          id: 1,
          rawName: 'Alice Doe, Me',
          channelType: 'chat',
          memberNames: const <String>['Alice Doe'],
        ),
        'Alice Doe',
      );
    });

    test('unnamed group lists members', () {
      expect(
        OdooChannel.resolveDisplayName(
          id: 2,
          rawName: '',
          channelType: 'group',
          memberNames: const <String>['Ana', 'Bob', 'Caro', 'Dan', 'Eve'],
        ),
        'Ana, Bob, Caro +2',
      );
    });

    test('named group keeps its name and custom name wins', () {
      expect(
        OdooChannel.resolveDisplayName(
          id: 3,
          rawName: 'Sales team',
          channelType: 'group',
          memberNames: const <String>['Ana', 'Bob'],
        ),
        'Sales team',
      );
      expect(
        OdooChannel.resolveDisplayName(
          id: 3,
          rawName: 'Sales team',
          channelType: 'group',
          customName: 'Ventas 🔥',
        ),
        'Ventas 🔥',
      );
    });

    test('cache round-trip keeps resolved name and members', () {
      const channel = OdooChannel(
        id: 9,
        name: 'Alice Doe',
        channelType: 'chat',
        memberNames: <String>['Alice Doe'],
        memberPartnerIds: <int>[7],
        unreadCount: 2,
      );
      expect(OdooChannel.fromJson(channel.toJson()), channel);
    });
  });

  test('AvatarCircle.initials handles accents, emoji and single words', () {
    expect(AvatarCircle.initials('Álvaro Núñez'), 'ÁN');
    expect(AvatarCircle.initials('odoo'), 'OD');
    expect(AvatarCircle.initials('  '), '?');
    expect(AvatarCircle.initials('🔥 Ventas Norte'), 'VN');
  });

  test('OdooAttachment classifies by mimetype', () {
    expect(const OdooAttachment(id: 1, mimetype: 'image/png').kind, AttachmentKind.image);
    expect(const OdooAttachment(id: 1, mimetype: 'image/svg+xml').kind, AttachmentKind.file);
    expect(const OdooAttachment(id: 1, mimetype: 'audio/mp4').kind, AttachmentKind.audio);
    expect(OdooAttachment.guessMimetype('Report.PDF'), 'application/pdf');
    expect(const OdooAttachment(id: 1, fileSize: 1536).readableSize, '1.5 KB');
  });

  test('DateLabels', () async {
    await initializeDateFormatting('es');
    Intl.defaultLocale = 'es';
    expect(
      DateLabels.conversationTimestamp(DateTime(2026, 3, 16, 9), now: DateTime(2026, 3, 18, 15)),
      'lun',
    );
    final now = DateTime(2026, 3, 18, 15);
    expect(DateLabels.conversationTimestamp(DateTime(2026, 3, 18, 9, 5), now: now), '9:05');
    expect(DateLabels.conversationTimestamp(DateTime(2026, 3, 17, 23), now: now), 'Ayer');
    expect(DateLabels.daySeparator(DateTime(2026, 3, 18, 1), now: now), 'Hoy');
  });
}
