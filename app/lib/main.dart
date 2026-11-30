import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'app.dart';
import 'data/services/offline_cache_service.dart';
import 'data/services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The app UI is in Spanish: dates ("ayer", "lun", "12 mar") follow suit.
  Intl.defaultLocale = 'es';
  await initializeDateFormatting('es');

  try {
    await dotenv.load(fileName: '.env');
  } catch (_) {
    // .env is optional; --dart-define values are preferred for white-label builds.
  }

  final container = ProviderContainer();
  await container.read(offlineCacheServiceProvider).init();
  await container.read(pushNotificationServiceProvider).initialize();

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const OdooConnectApp(),
    ),
  );
}
