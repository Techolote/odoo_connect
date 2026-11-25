import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/utils/result.dart';
import '../../data/models/server_profile.dart';
import 'auth_controller.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _urlController;
  late final TextEditingController _dbController;
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _secretController = TextEditingController();

  AuthMode _authMode = AuthMode.password;
  bool _obscureSecret = true;
  bool _showInsecureWarning = false;

  @override
  void initState() {
    super.initState();
    final config = ref.read(appConfigProvider);
    _urlController = TextEditingController(text: config.defaultOdooUrl);
    _dbController = TextEditingController(text: config.defaultOdooDb);
    _showInsecureWarning = ServerProfile.isInsecureUrl(_urlController.text);
    _urlController.addListener(_onUrlChanged);
  }

  void _onUrlChanged() {
    final insecure = ServerProfile.isInsecureUrl(_urlController.text);
    if (insecure != _showInsecureWarning) {
      setState(() {
        _showInsecureWarning = insecure;
      });
    }
  }

  @override
  void dispose() {
    _urlController.removeListener(_onUrlChanged);
    _urlController.dispose();
    _dbController.dispose();
    _usernameController.dispose();
    _secretController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    await ref.read(authControllerProvider.notifier).login(
          serverUrl: _urlController.text.trim(),
          database: _dbController.text.trim(),
          username: _usernameController.text.trim(),
          secret: _secretController.text,
          authMode: _authMode,
        );
  }

  void _prefillFromProfile(ServerProfile profile) {
    _urlController.text = profile.serverUrl;
    _dbController.text = profile.database;
    _usernameController.text = profile.username;
    setState(() {
      _authMode = profile.authMode;
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    final authState = ref.watch(authControllerProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      final status = next.status;
      if (status is AuthError && previous?.status != status) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(status.message),
            backgroundColor: colorScheme.error,
          ),
        );
      }
    });

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _LoginHeader(
                    appName: config.appName,
                    textTheme: textTheme,
                    colorScheme: colorScheme,
                  ),
                  const SizedBox(height: 24),
                  if (authState.savedProfiles.isNotEmpty) ...<Widget>[
                    _SavedProfilesSection(
                      profiles: authState.savedProfiles,
                      isLoading: authState.isLoading,
                      onQuickLogin: (profile) async {
                        final result = await ref
                            .read(authControllerProvider.notifier)
                            .switchProfile(profile);
                        if (!mounted) return;
                        if (result case Failure(code: 'credentials_required')) {
                          _prefillFromProfile(profile);
                          _secretController.clear();
                        }
                      },
                      onPrefill: _prefillFromProfile,
                      onDelete: (profileId) {
                        ref
                            .read(authControllerProvider.notifier)
                            .deleteProfile(profileId);
                      },
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (_showInsecureWarning) ...<Widget>[
                    const _InsecureConnectionBanner(),
                    const SizedBox(height: 16),
                  ],
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        TextFormField(
                          key: const Key('login_url_field'),
                          controller: _urlController,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Odoo Server URL',
                            hintText: 'https://erp.company.com',
                            prefixIcon: Icon(Icons.dns_outlined),
                          ),
                          validator: _validateUrl,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          key: const Key('login_db_field'),
                          controller: _dbController,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Database',
                            hintText: 'odoo_prod',
                            prefixIcon: Icon(Icons.storage_outlined),
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                                  ? 'Database name is required.'
                                  : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          key: const Key('login_username_field'),
                          controller: _usernameController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Email / Username',
                            hintText: 'user@company.com',
                            prefixIcon: Icon(Icons.person_outline_rounded),
                          ),
                          validator: (value) =>
                              (value == null || value.trim().isEmpty)
                                  ? 'Username is required.'
                                  : null,
                        ),
                        const SizedBox(height: 16),
                        SegmentedButton<AuthMode>(
                          key: const Key('login_auth_mode_toggle'),
                          segments: const <ButtonSegment<AuthMode>>[
                            ButtonSegment<AuthMode>(
                              value: AuthMode.password,
                              label: Text('Password'),
                              icon: Icon(Icons.lock_outline_rounded),
                            ),
                            ButtonSegment<AuthMode>(
                              value: AuthMode.apiKey,
                              label: Text('API Key (2FA)'),
                              icon: Icon(Icons.vpn_key_outlined),
                            ),
                          ],
                          selected: <AuthMode>{_authMode},
                          onSelectionChanged: (selection) {
                            setState(() {
                              _authMode = selection.first;
                            });
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          key: const Key('login_secret_field'),
                          controller: _secretController,
                          obscureText: _obscureSecret,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: _authMode == AuthMode.apiKey
                                ? 'Odoo API Key'
                                : 'Password',
                            hintText: _authMode == AuthMode.apiKey
                                ? 'Paste your Odoo 18 API key'
                                : 'Enter your password',
                            prefixIcon: Icon(
                              _authMode == AuthMode.apiKey
                                  ? Icons.vpn_key_rounded
                                  : Icons.password_rounded,
                            ),
                            suffixIcon: IconButton(
                              onPressed: () {
                                setState(() {
                                  _obscureSecret = !_obscureSecret;
                                });
                              },
                              icon: Icon(
                                _obscureSecret
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) =>
                              (value == null || value.isEmpty)
                                  ? (_authMode == AuthMode.apiKey
                                      ? 'API key is required.'
                                      : 'Password is required.')
                                  : null,
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          key: const Key('login_submit_button'),
                          onPressed: authState.isLoading ? null : _submit,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          child: authState.isLoading
                              ? SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: colorScheme.onPrimary,
                                  ),
                                )
                              : const Text('Sign In'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String? _validateUrl(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Server URL is required.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return 'Enter a valid http:// or https:// URL.';
    }
    return null;
  }
}

class _LoginHeader extends StatelessWidget {
  const _LoginHeader({
    required this.appName,
    required this.textTheme,
    required this.colorScheme,
  });

  final String appName;
  final TextTheme textTheme;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        CircleAvatar(
          radius: 34,
          backgroundColor: colorScheme.primaryContainer,
          foregroundColor: colorScheme.onPrimaryContainer,
          child: const Icon(Icons.forum_rounded, size: 34),
        ),
        const SizedBox(height: 14),
        Text(
          appName,
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          'Connect to your corporate Odoo 18 Discuss server',
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _InsecureConnectionBanner extends StatelessWidget {
  const _InsecureConnectionBanner();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: const Key('insecure_http_warning'),
      color: colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: <Widget>[
            Icon(
              Icons.warning_amber_rounded,
              color: colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Unencrypted HTTP or local server detected. Use HTTPS in production.',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedProfilesSection extends StatelessWidget {
  const _SavedProfilesSection({
    required this.profiles,
    required this.isLoading,
    required this.onQuickLogin,
    required this.onPrefill,
    required this.onDelete,
  });

  final List<ServerProfile> profiles;
  final bool isLoading;
  final ValueChanged<ServerProfile> onQuickLogin;
  final ValueChanged<ServerProfile> onPrefill;
  final ValueChanged<String> onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'Saved server profiles',
          style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        ...profiles.map(
          (profile) => Card(
            key: ValueKey<String>(profile.id),
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(profile.displayLabel),
              subtitle: Text(
                profile.serverUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: isLoading ? null : () => onQuickLogin(profile),
              onLongPress: () => onPrefill(profile),
              trailing: IconButton(
                tooltip: 'Remove profile',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: isLoading ? null : () => onDelete(profile.id),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
