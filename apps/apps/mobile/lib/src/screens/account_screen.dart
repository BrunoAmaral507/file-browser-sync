import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n/l10n.dart';
import '../preferences/preferences_provider.dart';
import '../session/session_provider.dart';
import '../widgets/app_drawer.dart';
import '../widgets/fbsync_app_bar.dart';

/// Minha conta: idioma, tema e sair — o mesmo conteúdo (e o mesmo lugar na
/// navegação) do Perfil da web, que também é onde o "Sair" mora desde que
/// saiu da barra lateral. No desktop isso é a aba Conta.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final username = ref.read(sessionProvider).username ?? '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.accountLogoutTitle),
        content: Text(context.l10n.accountLogoutMessage(username)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.accountLogoutConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(sessionProvider.notifier).logout();
    if (context.mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final prefs = ref.watch(appPreferencesProvider);
    final notifier = ref.read(appPreferencesProvider.notifier);
    final username = ref.watch(sessionProvider).username ?? '';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/arquivos');
      },
      child: Scaffold(
        drawer: const AppDrawer(current: '/conta'),
        appBar: FbSyncAppBar(
          leading: const OpenDrawerButton(),
          title: l10n.accountTitle,
        ),
        body: ListView(
          children: [
            _ChoiceTile<String?>(
              icon: Icons.translate,
              title: l10n.prefsLanguage,
              value: prefs.language,
              options: {
                null: l10n.prefsLanguageSystem,
                'pt': l10n.prefsLanguagePt,
                'en': l10n.prefsLanguageEn,
              },
              onChanged: notifier.setLanguage,
            ),
            const Divider(height: 1),
            _ChoiceTile<String>(
              icon: Icons.brightness_6_outlined,
              title: l10n.prefsTheme,
              value: prefs.themeMode,
              options: {
                'system': l10n.prefsThemeSystem,
                'light': l10n.prefsThemeLight,
                'dark': l10n.prefsThemeDark,
              },
              onChanged: notifier.setThemeMode,
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                Icons.logout,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              title: Text(l10n.accountLogout),
              subtitle: Text(username),
              onTap: () => _confirmLogout(context, ref),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uma linha que mostra a escolha atual e abre as opções num diálogo.
class _ChoiceTile<T> extends StatelessWidget {
  const _ChoiceTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        icon,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: Text(title),
      subtitle: Text(options[value] ?? ''),
      onTap: () async {
        final chosen = await showDialog<_Choice<T>>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(title),
            children: [
              for (final entry in options.entries)
                RadioListTile<T>(
                  value: entry.key,
                  // ignore: deprecated_member_use
                  groupValue: value,
                  title: Text(entry.value),
                  // ignore: deprecated_member_use
                  onChanged: (v) =>
                      Navigator.of(context).pop(_Choice<T>(v as T)),
                ),
            ],
          ),
        );
        if (chosen != null) onChanged(chosen.value);
      },
    );
  }
}

/// Embrulha a escolha para um valor null ("Automático") não se confundir
/// com "o diálogo foi fechado sem escolher".
class _Choice<T> {
  const _Choice(this.value);

  final T value;
}
