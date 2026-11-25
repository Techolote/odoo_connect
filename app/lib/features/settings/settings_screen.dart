import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/server_profile.dart';
import '../../data/repositories/chat_repository.dart';
import '../auth/auth_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final isWsConnected =
        ref.watch(webSocketConnectedProvider).valueOrNull ?? false;
    final activeProfile = authState.activeProfile;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          if (activeProfile != null)
            _ActiveProfileCard(profile: activeProfile),
          const SizedBox(height: 16),
          _ConnectionStatusCard(
            addonHealthy: authState.addonHealthy,
            addonWarning: authState.addonWarning,
            isWebSocketConnected: isWsConnected,
            onCheckHealth: authController.refreshAddonHealth,
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Notification sound & vibration'),
                  subtitle: const Text('Applies to foreground alerts'),
                  value: authState.notificationSoundEnabled,
                  onChanged: authController.setNotificationSoundEnabled,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('Sync FCM push token'),
                  subtitle: const Text(
                    'Re-register this device with the Odoo addon',
                  ),
                  onTap: () async {
                    final result = await authController.syncPushToken();
                    if (!context.mounted) return;
                    final message = result.when(
                      success: (_) => 'Push token synced with Odoo.',
                      failure: (msg, _) => msg,
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(message)),
                    );
                  },
                ),
              ],
            ),
          ),
          if (authState.savedProfiles.length > 1) ...<Widget>[
            const SizedBox(height: 20),
            Text(
              'Switch server profile',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            ...authState.savedProfiles.map(
              (profile) => _ProfileSwitchTile(
                key: ValueKey<String>(profile.id),
                profile: profile,
                isActive: profile.id == activeProfile?.id,
                onSelect: () => authController.switchProfile(profile),
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton.tonalIcon(
            onPressed: authState.isLoading ? null : authController.logout,
            style: FilledButton.styleFrom(
              backgroundColor: colorScheme.errorContainer,
              foregroundColor: colorScheme.onErrorContainer,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign Out & Unregister Device'),
          ),
        ],
      ),
    );
  }
}

class _ActiveProfileCard extends StatelessWidget {
  const _ActiveProfileCard({required this.profile});

  final ServerProfile profile;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.verified_user_outlined),
        title: Text(profile.displayLabel),
        subtitle: Text(
          '${profile.serverUrl} • ${profile.authMode == AuthMode.apiKey ? 'API Key' : 'Password'}',
        ),
      ),
    );
  }
}

class _ConnectionStatusCard extends StatelessWidget {
  const _ConnectionStatusCard({
    required this.addonHealthy,
    required this.addonWarning,
    required this.isWebSocketConnected,
    required this.onCheckHealth,
  });

  final bool? addonHealthy;
  final String? addonWarning;
  final bool isWebSocketConnected;
  final VoidCallback onCheckHealth;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final healthLabel = switch (addonHealthy) {
      true => 'odoo_connect addon: Healthy',
      false => addonWarning ?? 'odoo_connect addon: Unavailable',
      null => 'odoo_connect addon: Not checked',
    };

    return Card(
      child: Column(
        children: <Widget>[
          ListTile(
            leading: Icon(
              isWebSocketConnected
                  ? Icons.wifi_rounded
                  : Icons.wifi_off_rounded,
              color: isWebSocketConnected
                  ? colorScheme.primary
                  : colorScheme.outline,
            ),
            title: const Text('Odoo WebSocket'),
            subtitle: Text(
              isWebSocketConnected ? 'Connected' : 'Disconnected',
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(
              addonHealthy == true
                  ? Icons.check_circle_outline_rounded
                  : Icons.error_outline_rounded,
              color: addonHealthy == true
                  ? colorScheme.primary
                  : colorScheme.error,
            ),
            title: const Text('Push Addon Status'),
            subtitle: Text(healthLabel),
            trailing: IconButton(
              tooltip: 'Recheck addon health',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: onCheckHealth,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileSwitchTile extends StatelessWidget {
  const _ProfileSwitchTile({
    super.key,
    required this.profile,
    required this.isActive,
    required this.onSelect,
  });

  final ServerProfile profile;
  final bool isActive;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          isActive
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
        ),
        title: Text(profile.displayLabel),
        subtitle: Text(profile.serverUrl),
        onTap: isActive ? null : onSelect,
      ),
    );
  }
}
