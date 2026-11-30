import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/server_profile.dart';
import '../../data/repositories/chat_repository.dart';
import '../../shared/widgets/avatar_circle.dart';
import '../auth/auth_controller.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);
    final authController = ref.read(authControllerProvider.notifier);
    final repository = ref.watch(chatRepositoryProvider);
    final isWsConnected =
        ref.watch(webSocketConnectedProvider).valueOrNull ?? false;
    final activeProfile = authState.activeProfile;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          if (activeProfile != null)
            _ProfileHeader(
              profile: activeProfile,
              avatarUrl: activeProfile.partnerId != null
                  ? repository.partnerAvatarUrl(activeProfile.partnerId!)
                  : null,
              headers: repository.authHeaders,
            ),
          const _SectionTitle('Conexión'),
          Card(
            child: Column(
              children: <Widget>[
                _StatusTile(
                  icon: isWsConnected ? Icons.bolt_rounded : Icons.bolt_outlined,
                  title: 'Actualizaciones en tiempo real',
                  subtitle: isWsConnected ? 'Conectado' : 'Reconectando…',
                  ok: isWsConnected,
                ),
                const Divider(indent: 72),
                _StatusTile(
                  icon: Icons.notifications_active_rounded,
                  title: 'Módulo de notificaciones',
                  subtitle: switch (authState.addonHealthy) {
                    true => 'Instalado y funcionando',
                    false => authState.addonWarning ?? 'No disponible en este servidor',
                    null => 'Sin verificar',
                  },
                  ok: authState.addonHealthy == true,
                  trailing: IconButton(
                    tooltip: 'Verificar de nuevo',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: authController.refreshAddonHealth,
                  ),
                ),
              ],
            ),
          ),
          const _SectionTitle('Notificaciones'),
          Card(
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  secondary: const _TileIcon(Icons.volume_up_rounded),
                  title: const Text('Sonido y vibración'),
                  subtitle: const Text('Para avisos con la app abierta'),
                  value: authState.notificationSoundEnabled,
                  onChanged: authController.setNotificationSoundEnabled,
                ),
                const Divider(indent: 72),
                ListTile(
                  leading: const _TileIcon(Icons.sync_rounded),
                  title: const Text('Volver a registrar este dispositivo'),
                  subtitle: const Text('Soluciona notificaciones que no llegan'),
                  onTap: () async {
                    final result = await authController.syncPushToken();
                    if (!context.mounted) return;
                    final message = result.when(
                      success: (_) => 'Dispositivo registrado en Odoo.',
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
            const _SectionTitle('Cuentas'),
            Card(
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < authState.savedProfiles.length; i++) ...<Widget>[
                    if (i > 0) const Divider(indent: 72),
                    _ProfileSwitchTile(
                      key: ValueKey<String>(authState.savedProfiles[i].id),
                      profile: authState.savedProfiles[i],
                      isActive: authState.savedProfiles[i].id == activeProfile?.id,
                      onSelect: () =>
                          authController.switchProfile(authState.savedProfiles[i]),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 28),
          OutlinedButton.icon(
            onPressed: authState.isLoading
                ? null
                : () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (dialogContext) => AlertDialog(
                        title: const Text('¿Cerrar sesión?'),
                        content: const Text(
                          'Este dispositivo dejará de recibir notificaciones de esta cuenta.',
                        ),
                        actions: <Widget>[
                          TextButton(
                            onPressed: () => Navigator.of(dialogContext).pop(false),
                            child: const Text('Cancelar'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(96, 40),
                              backgroundColor: scheme.error,
                              foregroundColor: scheme.onError,
                            ),
                            onPressed: () => Navigator.of(dialogContext).pop(true),
                            child: const Text('Cerrar sesión'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) await authController.logout();
                  },
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.error,
              side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
            ),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Cerrar sesión y quitar dispositivo'),
          ),
        ],
      ),
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.profile,
    required this.avatarUrl,
    required this.headers,
  });

  final ServerProfile profile;
  final String? avatarUrl;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final host = Uri.tryParse(profile.serverUrl)?.host ?? profile.serverUrl;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: <Widget>[
          AvatarCircle(
            label: profile.displayLabel,
            radius: 44,
            imageUrl: avatarUrl,
            headers: headers,
          ),
          const SizedBox(height: 14),
          Text(
            profile.displayLabel,
            textAlign: TextAlign.center,
            style: text.titleLarge,
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              _Pill(icon: Icons.dns_rounded, label: host),
              _Pill(icon: Icons.storage_rounded, label: profile.database),
              _Pill(
                icon: profile.authMode == AuthMode.apiKey
                    ? Icons.vpn_key_rounded
                    : Icons.lock_rounded,
                label: profile.authMode == AuthMode.apiKey ? 'Clave API' : 'Contraseña',
              ),
            ],
          ),
          if (profile.serverUrl.startsWith('http://')) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              'Conexión sin cifrar',
              style: text.labelMedium?.copyWith(color: scheme.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
      ),
    );
  }
}

class _TileIcon extends StatelessWidget {
  const _TileIcon(this.icon, {this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: accent, size: 22),
    );
  }
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.ok,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool ok;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = ok ? const Color(0xFF2EB67D) : scheme.error;
    return ListTile(
      leading: _TileIcon(icon, color: color),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: trailing,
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
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: AvatarCircle(label: profile.displayLabel, radius: 20),
      title: Text(profile.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        Uri.tryParse(profile.serverUrl)?.host ?? profile.serverUrl,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: isActive
          ? Icon(Icons.check_circle_rounded, color: scheme.primary)
          : const Icon(Icons.chevron_right_rounded),
      onTap: isActive ? null : onSelect,
    );
  }
}
