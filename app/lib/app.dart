import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/app_config.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'data/services/push_notification_service.dart';
import 'features/auth/auth_controller.dart';

class OdooConnectApp extends ConsumerStatefulWidget {
  const OdooConnectApp({super.key});

  @override
  ConsumerState<OdooConnectApp> createState() => _OdooConnectAppState();
}

class _OdooConnectAppState extends ConsumerState<OdooConnectApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final router = ref.read(appRouterProvider);
      ref.read(pushNotificationServiceProvider).setNavigationCallback(
        (int channelId) {
          router.go('/channels/$channelId');
        },
      );
      ref.read(authControllerProvider.notifier).initialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: config.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(config.primarySeedColor),
      darkTheme: AppTheme.dark(config.primarySeedColor),
      themeMode: ThemeMode.system,
      locale: const Locale('es'),
      routerConfig: router,
      supportedLocales: const <Locale>[
        Locale('es'),
        Locale('en'),
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
