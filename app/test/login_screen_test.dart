import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:odoo_connect/core/config/app_config.dart';
import 'package:odoo_connect/data/repositories/auth_repository.dart';
import 'package:odoo_connect/features/auth/auth_controller.dart';
import 'package:odoo_connect/features/auth/login_screen.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAuthRepository mockRepository;

  setUp(() {
    mockRepository = MockAuthRepository();
  });

  Widget buildTestApp({AppConfig? config}) {
    final effectiveConfig = config ??
        const AppConfig(
          appName: 'Odoo Connect',
          defaultOdooUrl: '',
          defaultOdooDb: '',
          enableVoip: false,
          primaryColorHex: '#714B67',
          webrtcSignalingUrl: '',
        );

    return ProviderScope(
      overrides: <Override>[
        appConfigProvider.overrideWithValue(effectiveConfig),
        authRepositoryProvider.overrideWithValue(mockRepository),
        authControllerProvider.overrideWith(
          (ref) => AuthController(mockRepository),
        ),
      ],
      child: const MaterialApp(home: LoginScreen()),
    );
  }

  testWidgets('validates required fields and invalid URLs on submit',
      (tester) async {
    await tester.pumpWidget(buildTestApp());

    await tester.ensureVisible(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('La URL del servidor es obligatoria.'), findsOneWidget);
    expect(find.text('La base de datos es obligatoria.'), findsOneWidget);
    expect(find.text('El usuario es obligatorio.'), findsOneWidget);
    expect(find.text('La contraseña es obligatoria.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('login_url_field')),
      'not-a-valid-url',
    );
    await tester.ensureVisible(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('Escribe una URL válida que empiece con http:// o https://.'), findsOneWidget);
  });

  testWidgets('shows HTTP security warning for http:// and hides for https://',
      (tester) async {
    await tester.pumpWidget(buildTestApp());

    expect(find.byKey(const Key('insecure_http_warning')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('login_url_field')),
      'http://localhost:8069',
    );
    await tester.pump();

    expect(find.byKey(const Key('insecure_http_warning')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('login_url_field')),
      'https://erp.company.com',
    );
    await tester.pump();

    expect(find.byKey(const Key('insecure_http_warning')), findsNothing);
  });

  testWidgets('toggles between Password and API Key authentication modes',
      (tester) async {
    await tester.pumpWidget(buildTestApp());

    expect(find.text('Contraseña'), findsWidgets);
    expect(find.text('Clave API de Odoo'), findsNothing);

    await tester.tap(find.text('Clave API (2FA)'));
    await tester.pumpAndSettle();

    expect(find.text('Clave API de Odoo'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('login_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('La clave API es obligatoria.'), findsOneWidget);
  });
}
