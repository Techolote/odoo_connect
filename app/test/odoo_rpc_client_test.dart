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

    test('fetchChannels parses discuss.channel records', () async {
      when(
        () => mockDio.post<Map<String, dynamic>>(
          'https://erp.company.com/web/dataset/call_kw/discuss.channel/search_read',
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/web/dataset/call_kw'),
          statusCode: 200,
          data: <String, dynamic>{
            'jsonrpc': '2.0',
            'result': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 10,
                'name': 'General',
                'channel_type': 'channel',
                'description': '<p>Company announcements</p>',
                'message_unread_counter': 3,
              },
            ],
          },
        ),
      );

      final result = await client.fetchChannels();
      expect(result.isSuccess, isTrue);
      final channels = result.dataOrNull!;
      expect(channels, hasLength(1));
      expect(channels.first.id, 10);
      expect(channels.first.name, 'General');
      expect(channels.first.unreadCount, 3);
      expect(channels.first.lastMessagePreview, 'Company announcements');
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
