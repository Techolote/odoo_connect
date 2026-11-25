import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_connect/data/models/server_profile.dart';

void main() {
  group('ServerProfile', () {
    test('serializes and deserializes cleanly without secrets', () {
      const profile = ServerProfile(
        id: 'https___erp.company.com_prod_alice',
        serverUrl: 'https://erp.company.com/',
        database: 'prod',
        username: 'alice@company.com',
        authMode: AuthMode.apiKey,
        uid: 7,
        partnerId: 42,
      );

      final json = profile.toJson();
      expect(json['serverUrl'], 'https://erp.company.com');
      expect(json['authMode'], 'apiKey');
      expect(json.containsKey('password'), isFalse);
      expect(json.containsKey('secret'), isFalse);
      expect(json.containsKey('sessionId'), isFalse);

      final restored = ServerProfile.fromJson(json);
      expect(restored.id, profile.id);
      expect(restored.serverUrl, 'https://erp.company.com');
      expect(restored.database, 'prod');
      expect(restored.username, 'alice@company.com');
      expect(restored.authMode, AuthMode.apiKey);
      expect(restored.uid, 7);
      expect(restored.partnerId, 42);
    });

    test('supports value equality and copyWith', () {
      const first = ServerProfile(
        id: 'p1',
        serverUrl: 'https://erp.example.com',
        database: 'odoo18',
        username: 'admin',
        authMode: AuthMode.password,
        uid: 2,
      );
      final same = first.copyWith();
      final updated = first.copyWith(authMode: AuthMode.apiKey, partnerId: 3);

      expect(first, equals(same));
      expect(first.hashCode, equals(same.hashCode));
      expect(updated, isNot(equals(first)));
      expect(updated.authMode, AuthMode.apiKey);
      expect(updated.partnerId, 3);
    });

    test('detects insecure HTTP and local addresses', () {
      expect(ServerProfile.isInsecureUrl('http://erp.example.com'), isTrue);
      expect(ServerProfile.isInsecureUrl('http://localhost:8069'), isTrue);
      expect(ServerProfile.isInsecureUrl('https://localhost:8069'), isTrue);
      expect(ServerProfile.isInsecureUrl('https://127.0.0.1:8069'), isTrue);
      expect(ServerProfile.isInsecureUrl('https://192.168.1.50:8069'), isTrue);
      expect(ServerProfile.isInsecureUrl('https://erp.company.com'), isFalse);
    });
  });
}
