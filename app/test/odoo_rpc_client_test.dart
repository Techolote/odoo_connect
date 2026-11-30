import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:odoo_connect/core/utils/result.dart';
import 'package:odoo_connect/data/services/odoo_rpc_client.dart';

class MockDio extends Mock implements Dio {}

void main() {
  late MockDio mockDio;
  late OdooRpcClient client;

  setUpAll(() {
    registerFallbackValue(Options());
  });

  setUp(() {
    mockDio = MockDio();
    client = OdooRpcClient(dio: mockDio);
  });

  group('OdooRpcClient.authenticate', () {
    test('captures session_id from Set-Cookie header and configures client',
        () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          'https://erp.company.com/web/session/authenticate',
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(
            path: 'https://erp.company.com/web/session/authenticate',
          ),
          statusCode: 200,
          headers: Headers.fromMap(<String, List<String>>{
            'set-cookie': <String>[
              'session_id=abc123session; Path=/; HttpOnly',
            ],
          }),
          data: <String, dynamic>{
            'jsonrpc': '2.0',
            'id': 1,
            'result': <String, dynamic>{
              'uid': 2,
              'partner_id': 3,
              'db': 'odoo18',
            },
          },
        ),
      );

      final result = await client.authenticate(
        serverUrl: 'https://erp.company.com/',
        db: 'odoo18',
        username: 'admin',
        secret: 'test_secret',
      );

      expect(result, isA<Success<OdooAuthSession>>());
      final session = (result as Success<OdooAuthSession>).data;
      expect(session.uid, 2);
      expect(session.partnerId, 3);
      expect(session.sessionId, 'abc123session');
      expect(client.isConfigured, isTrue);
      expect(client.authHeaders['Cookie'], 'session_id=abc123session');
    });

    test('returns Failure when uid is false (invalid credentials)', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          'https://erp.company.com/web/session/authenticate',
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(
            path: 'https://erp.company.com/web/session/authenticate',
          ),
          statusCode: 200,
          data: <String, dynamic>{
            'jsonrpc': '2.0',
            'id': 1,
            'result': <String, dynamic>{'uid': false},
          },
        ),
      );

      final result = await client.authenticate(
        serverUrl: 'https://erp.company.com',
        db: 'odoo18',
        username: 'admin',
        secret: 'wrong',
      );

      expect(result, isA<Failure<OdooAuthSession>>());
    });
  });

  group('OdooRpcClient authenticated calls', () {
    setUp(() {
      client.configure(
        baseUrl: 'https://erp.company.com',
        sessionId: 'valid_sid',
      );
    });

    test('checkAddonHealth returns Success(true) when addon responds ok',
        () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          'https://erp.company.com/odoo_connect/health',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/odoo_connect/health'),
          statusCode: 200,
          data: <String, dynamic>{
            'jsonrpc': '2.0',
            'result': <String, dynamic>{'status': 'ok'},
          },
        ),
      );

      final result = await client.checkAddonHealth();
      expect(result, const Success<bool>(true));
    });

    test('checkAddonHealth returns Failure with addon_missing on 404',
        () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          'https://erp.company.com/odoo_connect/health',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: '/odoo_connect/health'),
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: RequestOptions(path: '/odoo_connect/health'),
            statusCode: 404,
          ),
        ),
      );

      final result = await client.checkAddonHealth();
      expect(result, isA<Failure<bool>>());
      expect((result as Failure<bool>).code, 'addon_missing');
    });

    test('fetchChannels resolves memberships, names, unread and last message',
        () async {
      Response<Map<String, dynamic>> ok(dynamic result) =>
          Response<Map<String, dynamic>>(
            requestOptions: RequestOptions(path: '/web/dataset/call_kw'),
            statusCode: 200,
            data: <String, dynamic>{'jsonrpc': '2.0', 'result': result},
          );

      const base = 'https://erp.company.com/web/dataset/call_kw';
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '$base/discuss.channel.member/search_read',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((invocation) async {
        final body = invocation.namedArguments[#data] as Map<String, dynamic>;
        final domain = (body['params']['args'] as List<dynamic>).first.toString();
        if (domain.contains('is_self, =, true')) {
          return ok(<Map<String, dynamic>>[
            <String, dynamic>{
              'channel_id': <dynamic>[10, 'General'],
              'message_unread_counter': 3,
              'custom_channel_name': false,
              'custom_notifications': false,
              'mute_until_dt': false,
              'last_interest_dt': '2026-01-01 10:00:00',
            },
            <String, dynamic>{
              'channel_id': <dynamic>[11, 'Alice, Me'],
              'message_unread_counter': 0,
              'custom_channel_name': false,
              'custom_notifications': 'no_notif',
              'mute_until_dt': false,
              'last_interest_dt': '2026-01-01 09:00:00',
            },
            <String, dynamic>{
              'channel_id': <dynamic>[12, false],
              'message_unread_counter': 1,
              'custom_channel_name': false,
              'custom_notifications': false,
              'mute_until_dt': false,
              'last_interest_dt': '2026-01-01 08:00:00',
            },
          ]);
        }
        return ok(<Map<String, dynamic>>[
          <String, dynamic>{'channel_id': <dynamic>[11, 'Alice, Me'], 'partner_id': <dynamic>[7, 'Alice Doe']},
          <String, dynamic>{'channel_id': <dynamic>[12, false], 'partner_id': <dynamic>[7, 'Alice Doe']},
          <String, dynamic>{'channel_id': <dynamic>[12, false], 'partner_id': <dynamic>[8, 'Bob Roe']},
        ]);
      });
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '$base/discuss.channel/read',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => ok(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 10,
            'name': 'General',
            'channel_type': 'channel',
            'description': '<p>Company announcements</p>',
            'member_count': 12,
          },
          <String, dynamic>{'id': 11, 'name': 'Alice, Me', 'channel_type': 'chat', 'member_count': 2},
          <String, dynamic>{'id': 12, 'name': '', 'channel_type': 'group', 'member_count': 3},
        ]),
      );
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '$base/mail.message/read_group',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => ok(<Map<String, dynamic>>[
          <String, dynamic>{'res_id': 10, 'id': 501},
        ]),
      );
      when(
        () => mockDio.post<Map<String, dynamic>>(
          '$base/mail.message/read',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => ok(<Map<String, dynamic>>[
          <String, dynamic>{
            'id': 501,
            'res_id': 10,
            'body': '<p>Deploy <b>done</b></p>',
            'author_id': <dynamic>[7, 'Alice Doe'],
            'attachment_ids': <int>[],
            'date': '2026-01-01 11:00:00',
          },
        ]),
      );

      final result = await client.fetchChannels();
      expect(result.isSuccess, isTrue);
      final channels = result.dataOrNull!;
      expect(channels.map((c) => c.id), <int>[10, 11, 12]);

      final general = channels[0];
      expect(general.name, 'General');
      expect(general.unreadCount, 3);
      expect(general.lastMessagePreview, 'Deploy done');
      expect(general.lastMessageAuthorName, 'Alice Doe');

      final chat = channels[1];
      expect(chat.name, 'Alice Doe');
      expect(chat.counterpartPartnerId, 7);
      expect(chat.isMuted, isTrue);

      final group = channels[2];
      expect(group.name, 'Alice Doe y Bob Roe');
      expect(group.memberPartnerIds, <int>[7, 8]);
    });

    test('postMessage returns created message id', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          'https://erp.company.com/web/dataset/call_kw/discuss.channel/message_post',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/web/dataset/call_kw'),
          statusCode: 200,
          data: <String, dynamic>{
            'jsonrpc': '2.0',
            'result': 555,
          },
        ),
      );

      final result = await client.postMessage(10, 'Hello team');
      expect(result, const Success<int>(555));
    });
  });
}
