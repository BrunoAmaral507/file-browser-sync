import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_ui/lv_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../activity/activity_days.dart';
import '../autostart/autostart.dart';
import '../preferences/preferences_provider.dart';
import '../session/session_provider.dart';
import '../sync/this_device.dart';
import '../desktop/background_controller.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import '../widgets/app_shell.dart';
import '../widgets/dialog_title.dart';
import '../widgets/content_panel.dart';

/// Account/connection details plus the handful of app preferences that
/// actually do something — the desktop counterpart to ownCloud Desktop's
/// "Definições"/account-status area. Deliberately NOT a full page of
/// toggles for things this app doesn't implement (proxy, tray icon style,
/// pause-on-metered-connection...) — an empty/fake control is worse than no
/// control at all.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _engineReady = false;
  String? _engineError;
  bool _startOnLogin = false;
  Future<List<LvDeviceLink>>? _devices;
  Future<LvVersionUsage>? _retention;
  Future<LvDiskUsage>? _usage;
  String? _version;

  @override
  void initState() {
    super.initState();
    _startOnLogin = Autostart.isSupported && Autostart.isEnabled();
    _prepare();
    PackageInfo.fromPlatform().then((p) {
      if (mounted) setState(() => _version = p.version);
    });
    final client = ref.read(sessionProvider).client;
    if (client != null) {
      _devices = SyncApi(client).listDevices();
      _retention = SyncApi(client).retention();
      _usage = SyncApi(client).usage();
    }
  }

  Future<void> _prepare() async {
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator == null) return;
    try {
      await coordinator.ensureReady();
      if (mounted) setState(() => _engineReady = true);
    } catch (e) {
      if (mounted) setState(() => _engineError = e.toString());
    }
  }

  /// Signing out also stops this computer's sync — say so first (it used
  /// to happen on a single click, right next to "Fechar o app").
  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.logout,
          text: context.l10n.accountLogoutTitle,
        ),
        content: Text(context.l10n.accountLogoutBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.accountLogout),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(sessionProvider.notifier).logout();
    if (mounted) context.go('/login');
  }

  Future<void> _confirmQuit() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.power_settings_new,
          text: context.l10n.accountQuitTitle,
        ),
        content: Text(context.l10n.accountQuitBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.prefsCloseQuit),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await quitApp(ref);
  }

  Future<void> _setStartOnLogin(bool value) async {
    setState(() => _startOnLogin = value);
    try {
      await Autostart.setEnabled(value);
      // The person's own choice from now on — never switched back on.
      await ref.read(appPreferencesProvider.notifier).setAutostartDecided();
    } catch (e) {
      if (!mounted) return;
      setState(() => _startOnLogin = !value);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.accountAutostartFailed(friendlyErrorMessage(e)),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final session = ref.watch(sessionProvider);
    final coordinator = session.syncCoordinator;
    final notifyOnSyncError = ref.watch(
      appPreferencesProvider.select((p) => p.notifyOnSyncError),
    );
    final closeAction = ref.watch(
      appPreferencesProvider.select((p) => p.closeAction),
    );
    final themeMode = ref.watch(
      appPreferencesProvider.select((p) => p.themeMode),
    );
    final language = ref.watch(
      appPreferencesProvider.select((p) => p.language),
    );
    final l10n = context.l10n;

    return AppShell(
      currentIndex: 4,
      child: ContentPanel(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: colorScheme.primaryContainer,
                    foregroundColor: colorScheme.onPrimaryContainer,
                    child: Text(
                      (session.username ?? '?').isEmpty
                          ? '?'
                          : session.username![0].toUpperCase(),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.username ?? '—',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        session.client?.baseUrl ?? '—',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  const Spacer(),
                  // Up here, next to who is signed in — at the end of the
                  // page they sat below Espaço and Versões, out of view.
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      // Closing the window keeps syncing in the background;
                      // this is the one way to really stop it.
                      OutlinedButton.icon(
                        onPressed: _confirmQuit,
                        icon: const Icon(Icons.power_settings_new),
                        label: Text(l10n.prefsCloseQuit),
                      ),
                      // A different weight from Fechar o app: the two used to be
                      // identical twins side by side, and signing out does more
                      // (this computer stops syncing until you sign in again).
                      TextButton.icon(
                        onPressed: _confirmLogout,
                        icon: const Icon(Icons.logout),
                        label: Text(l10n.accountLogout),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 28),
              // Only what the user can act on stays in view. The engine's
              // own vocabulary ("motor") and this device's 56-character ID
              // are for diagnosing problems, so they live under "Detalhes
              // técnicos", collapsed — the product never shows the engine
              // underneath (docs/PRODUCT.md).
              _InfoSection(
                title: l10n.accountEngineTitle,
                rows: [
                  _InfoRow(
                    label: l10n.accountAppVersion,
                    value: _version ?? '—',
                  ),
                  _InfoRow(
                    label: l10n.accountEngineStatus,
                    value: _engineError != null
                        ? l10n.accountEngineNotStarted
                        : (_engineReady
                              ? l10n.accountEngineActive
                              : l10n.accountEngineStarting),
                    valueColor: _engineError != null ? colorScheme.error : null,
                  ),
                  if (_engineError != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        l10n.accountEngineFailedHelp,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  if ((_engineReady && coordinator != null) ||
                      _engineError != null)
                    _TechnicalDetails(
                      deviceId: _engineReady && coordinator != null
                          ? coordinator.engine.deviceId
                          : null,
                      error: _engineError,
                    ),
                ],
              ),
              const SizedBox(height: 24),
              _DevicesSection(
                devices: _devices,
                pairedDeviceLinkId: ref
                    .read(sessionProvider)
                    .syncCoordinator
                    ?.pairedDeviceLinkId,
              ),
              const SizedBox(height: 24),
              _SpaceSection(usage: _usage),
              _RetentionSection(usage: _retention),
              _InfoSection(
                title: l10n.prefsTitle,
                rows: [
                  _SelectRow<String?>(
                    label: l10n.prefsLanguage,
                    value: language,
                    options: {
                      null: l10n.prefsLanguageSystem,
                      'pt': l10n.prefsLanguagePt,
                      'en': l10n.prefsLanguageEn,
                    },
                    onChanged: (value) => ref
                        .read(appPreferencesProvider.notifier)
                        .setLanguage(value),
                  ),
                  _SelectRow<String>(
                    label: l10n.prefsTheme,
                    value: themeMode,
                    options: {
                      'system': l10n.prefsThemeSystem,
                      'light': l10n.prefsThemeLight,
                      'dark': l10n.prefsThemeDark,
                    },
                    onChanged: (value) => ref
                        .read(appPreferencesProvider.notifier)
                        .setThemeMode(value),
                  ),
                  if (Autostart.isSupported)
                    _ToggleRow(
                      label: l10n.prefsStartOnLogin,
                      value: _startOnLogin,
                      onChanged: _setStartOnLogin,
                    ),
                  _ToggleRow(
                    label: l10n.prefsNotifyOnSyncError,
                    value: notifyOnSyncError,
                    onChanged: (value) => ref
                        .read(appPreferencesProvider.notifier)
                        .setNotifyOnSyncError(value),
                  ),
                  if (desktopRunsInBackground)
                    _SelectRow<String?>(
                      label: l10n.prefsCloseWindow,
                      value: closeAction,
                      options: {
                        null: l10n.prefsCloseAsk,
                        'background': l10n.prefsCloseBackground,
                        'quit': l10n.prefsCloseQuit,
                      },
                      onChanged: (value) => ref
                          .read(appPreferencesProvider.notifier)
                          .setCloseAction(value),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The account's paired devices and when each was last in touch — the
/// same presence wording as the web (devicePresenceLabel, 24 h rule).
class _DevicesSection extends StatelessWidget {
  const _DevicesSection({required this.devices, this.pairedDeviceLinkId});

  final Future<List<LvDeviceLink>>? devices;

  /// This install's own DeviceLink id, when it is known — see
  /// SyncCoordinator.pairedDeviceLinkId.
  final String? pairedDeviceLinkId;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<List<LvDeviceLink>>(
      future: devices,
      builder: (context, snapshot) {
        final List<Widget> rows;
        if (snapshot.connectionState != ConnectionState.done) {
          rows = [_InfoRow(label: context.l10n.commonLoading, value: '')];
        } else if (snapshot.hasError || !snapshot.hasData) {
          rows = [
            _InfoRow(
              label: context.l10n.accountDevicesLoadFailed,
              value: context.l10n.stateUnavailable,
              valueColor: colorScheme.onSurfaceVariant,
            ),
          ];
        } else if (snapshot.data!.isEmpty) {
          rows = [_InfoRow(label: context.l10n.accountDevicesEmpty, value: '')];
        } else {
          final devices = snapshot.data!;
          // Which row is us: the DeviceLink id this install kept when it
          // paired, falling back to the hostname. Never both rows when two
          // share a hostname — the pairing date below tells them apart.
          final mine = thisDeviceLinkId(
            devices,
            pairedLinkId: pairedDeviceLinkId,
            hostname: Platform.localHostname,
          );
          final now = DateTime.now();
          rows = [
            for (final d in devices)
              _InfoRow(
                label: d.id == mine
                    ? context.l10n.accountThisComputer(d.name)
                    : (d.name.isEmpty ? d.platform : d.name),
                labelIsName: true,
                sublabel: context.l10n.accountDevicePairedOn(
                  dayLabel(d.pairedAt, now),
                ),
                value: devicePresenceLabel(d),
                valueColor: switch (devicePresence(d)) {
                  LvPresence.online => colorScheme.secondary,
                  LvPresence.stale => colorScheme.tertiary,
                  _ => colorScheme.onSurfaceVariant,
                },
              ),
          ];
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoSection(title: context.l10n.accountDevicesTitle, rows: rows),
            const SizedBox(height: 6),
            Text(
              context.l10n.accountDevicesAndroidNote,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ],
        );
      },
    );
  }
}

/// How much of the quota is used — the same numbers the web's sidebar
/// shows. Near the limit it turns red, like the web's bar, before the
/// server pauses the folders that bring data in.
class _SpaceSection extends StatelessWidget {
  const _SpaceSection({required this.usage});

  final Future<LvDiskUsage>? usage;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LvDiskUsage>(
      future: usage,
      builder: (context, snapshot) {
        final u = snapshot.data;
        if (u == null) return const SizedBox.shrink();
        final colorScheme = Theme.of(context).colorScheme;
        final ratio = u.quota && u.total > 0 ? u.used / u.total : 0.0;
        final nearFull = ratio >= 0.9;
        // Like the web's bar: ochre from 90% (getting full), red only from
        // 97% (about to refuse) — red from 90% read as an alarm too soon.
        final quotaTone = ratio >= 0.97
            ? colorScheme.error
            : colorScheme.tertiary;
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: _InfoSection(
            title: context.l10n.accountSpaceTitle,
            rows: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      diskUsageText(u),
                      style: nearFull
                          ? TextStyle(
                              color: quotaTone,
                              fontWeight: FontWeight.w600,
                            )
                          : null,
                    ),
                    if (u.quota) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusSmall,
                        ),
                        child: LinearProgressIndicator(
                          value: ratio.clamp(0.0, 1.0),
                          minHeight: 4,
                          backgroundColor: colorScheme.outlineVariant,
                          color: nearFull ? quotaTone : colorScheme.primary,
                        ),
                      ),
                    ],
                    if (nearFull) ...[
                      const SizedBox(height: 6),
                      Text(
                        context.l10n.accountQuotaFullHelp,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// How long old versions (and deleted files, kept among them) are kept and
/// what they use — set by an admin on the web, shown here only. Absent when
/// the server cannot say (an older server, or no sync).
class _RetentionSection extends StatelessWidget {
  const _RetentionSection({required this.usage});

  final Future<LvVersionUsage>? usage;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LvVersionUsage>(
      future: usage,
      builder: (context, snapshot) {
        final u = snapshot.data;
        if (u == null) return const SizedBox.shrink();
        final muted = Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: _InfoSection(
            title: context.l10n.accountRetentionTitle,
            rows: [
              // Full width, like the other sections' rows.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(retentionRuleText(u.policy, hasQuota: u.hasQuota)),
                    const SizedBox(height: 4),
                    Text(
                      context.l10n.accountRetentionUsage(
                        versionUsageText(u),
                        u.deletedFiles,
                      ),
                      style: muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Container(
          decoration: BoxDecoration(color: colorScheme.surfaceContainerLow),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: colorScheme.outlineVariant,
                  ),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.labelIsName = false,
    this.sublabel,
  });

  final String label;
  final String value;
  final Color? valueColor;

  /// The label names something (a device), not a field: full-strength, or
  /// a muted name reads as disabled.
  final bool labelIsName;

  /// A quieter second line under the label — what tells two devices with
  /// the same name apart.
  final String? sublabel;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: labelIsName
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                if (sublabel != null)
                  Text(
                    sublabel!,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            value,
            style: TextStyle(color: valueColor, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Collapsed by default: the device ID and the raw startup error, kept
/// selectable for whoever helps diagnose a problem.
class _TechnicalDetails extends StatelessWidget {
  const _TechnicalDetails({this.deviceId, this.error});

  final String? deviceId;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    return Theme(
      // ExpansionTile draws its own dividers; the section already has them.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      // The section's own colored box sits between this tile and the page's
      // Material, which hides ink splashes (Flutter asserts on it): give the
      // tile a transparent Material of its own.
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedAlignment: Alignment.centerLeft,
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(
            context.l10n.accountTechnicalDetails,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          children: [
            if (deviceId != null) ...[
              Text(context.l10n.accountDeviceId, style: small),
              const SizedBox(height: 2),
              SelectableText(
                deviceId!,
                style: small?.copyWith(fontFamily: LvTheme.monoFamily),
              ),
            ],
            if (error != null) ...[
              if (deviceId != null) const SizedBox(height: 8),
              Text(context.l10n.accountStartError, style: small),
              const SizedBox(height: 2),
              SelectableText(error!, style: small),
            ],
          ],
        ),
      ),
    );
  }
}

/// A preference with a few named choices (theme, language, what closing
/// the window does) — a label and a dropdown, flush right like the switches.
class _SelectRow<T> extends StatelessWidget {
  const _SelectRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      // As tall as the switch rows.
      child: Row(
        children: [
          const SizedBox(height: 40),
          Expanded(child: Text(label)),
          DropdownButton<T>(
            value: value,
            underline: const SizedBox.shrink(),
            // Same size as the row labels.
            style: Theme.of(context).textTheme.bodyMedium,
            alignment: AlignmentDirectional.centerEnd,
            isDense: true,
            onChanged: (v) => onChanged(v as T),
            items: [
              for (final o in options.entries)
                DropdownMenuItem<T>(value: o.key, child: Text(o.value)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      // One semantic node: a screen reader reads "Iniciar com o sistema,
      // alternar, desativado" instead of an unlabeled switch.
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
