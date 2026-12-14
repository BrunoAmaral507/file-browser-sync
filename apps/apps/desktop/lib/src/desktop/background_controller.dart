import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:tray_manager/tray_manager.dart' as tray;

import '../activity/activity_log.dart';
import '../l10n/l10n.dart';
import '../notifications/desktop_notifier.dart';
import '../preferences/preferences_provider.dart';
import '../router.dart';
import '../session/session_provider.dart';
import '../sync/folders_here.dart';
import '../update/app_update.dart';
import '../widgets/dialog_title.dart';
import 'placeholder_opener.dart';
import 'window_channel.dart';

// WindowChannel lives in window_channel.dart; re-exported here because
// screens and notifications already import it from this file.
export 'window_channel.dart';

/// Whether this system has a runner that keeps the app alive with its window
/// closed (linux/runner/my_application.cc, windows/runner/window_bridge.cpp).
/// Gates the preferences that only mean something there.
bool get desktopRunsInBackground => Platform.isLinux || Platform.isWindows;

/// Pauses or resumes every synced folder — from the tray and from the
/// summary header. Never resumes a folder the server paused because its
/// disk is gone: that one comes back on its own when the disk does.
Future<void> setAllSyncPaused(WidgetRef ref, {required bool pause}) async {
  final coordinator = ref.read(sessionProvider).syncCoordinator;
  final client = ref.read(sessionProvider).client;
  if (coordinator == null || client == null) return;
  // Only the folders THIS computer syncs: pausing is server-side, so a
  // "pause everything" here would otherwise stop folders that live on the
  // phone and never touched this machine.
  final folders = foldersHere(
    await SyncApi(client).listFolders(),
    await coordinator.engine.folderPaths(),
  );
  for (final f in folders.where((f) => f.paused != pause)) {
    // Both come back on their own; the server refuses resuming a full
    // quota anyway.
    if (!pause &&
        (f.pausedReason == 'disk-missing' ||
            f.pausedReason == 'quota-exceeded')) {
      continue;
    }
    await coordinator.setFolderPaused(f.id, pause);
  }
}

/// Stops this computer's sync engine and ends the process — "Sair" from the
/// tray or from Conta. Closing the window no longer does this: it only
/// hides the window and syncing carries on (see [BackgroundController]).
Future<void> quitApp(WidgetRef ref) =>
    endProcess(() => ref.read(sessionProvider).syncCoordinator?.dispose());

/// After an update: quits like "Sair" and starts the new version.
Future<void> restartApp(WidgetRef ref) async {
  await WindowChannel.requestReopen();
  await quitApp(ref);
}

/// Frees the tray icon, set while one exists. An icon still alive when the
/// process ends crashed it on every exit on Windows: nativeapi destroys the
/// icon after the taskbar watcher its destructor uses.
void Function()? disposeTray;

/// Every way out of the app — "Sair", Ctrl+C, SIGTERM — ends here: stop the
/// local Syncthing, then let go of the single-instance name, then exit.
/// Opening the app while this runs used to do nothing at all (the launch
/// went to this dying process); now it opens once this one is gone, never
/// next to a Syncthing still running on the same folders. Exits even if
/// stopping fails — the window is already gone by then.
Future<void> endProcess(
  Future<void>? Function() stopSync, {
  FutureOr<void> Function(int) exitProcess = exit,
}) async {
  await WindowChannel.beginQuit();
  DesktopNotifier.closeWaiting();
  try {
    await stopSync();
  } finally {
    disposeTray?.call();
    await WindowChannel.releaseInstance();
    // Awaited: the Windows update path starts the installer in here, and
    // Process.start is asynchronous. Called without the await, exit() killed
    // this process before Windows had created the installer's one, so the
    // app closed and nothing was ever installed (measured: 0 of 5 spawns
    // survived without the await, 5 of 5 with it).
    await exitProcess(0);
  }
}

/// Keeps the app useful with its window closed — the desktop app is the
/// thing that syncs this computer, so it must keep doing that after the
/// user closes the window like any other app (the critique's top issue:
/// closing used to stop syncing in silence).
///
/// - While a session is active the close button hides the window instead
///   of quitting; the first time, a notification says so.
/// - A tray icon (shown wherever the desktop hosts StatusNotifierItems —
///   KDE, XFCE, Ubuntu, GNOME with the AppIndicator extension) mirrors the
///   sync summary and offers Abrir / pausar tudo / Sair. Where there is no
///   tray, everything still works: launching the app again brings the
///   window back (the runner is single-instance).
class BackgroundController extends ConsumerStatefulWidget {
  const BackgroundController({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<BackgroundController> createState() =>
      _BackgroundControllerState();
}

class _BackgroundControllerState extends ConsumerState<BackgroundController> {
  tray.TrayIcon? _trayIcon;
  tray.MenuItem? _statusItem;
  tray.MenuItem? _pauseItem;
  tray.MenuItem? _openItem;
  tray.MenuItem? _quitItem;
  String? _currentIcon;
  bool _allPaused = false;
  Timer? _poll;
  Timer? _refreshDebounce;

  bool _hidden = false;
  LvSummaryReason? _lastReason;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WindowChannel.listen(
      onCloseRequested: _onCloseRequested,
      onHidden: () {
        _hidden = true;
        _onWindowHidden();
      },
      onShown: () {
        _hidden = false;
        // Closing the window only hides it, so for the user this IS opening
        // the app — the moment a new version should be offered.
        ref.read(appUpdateProvider.notifier).check();
      },
      onOpenFiles: _openPlaceholders,
      onQuitRequested: () => quitApp(ref),
    );
    WindowChannel.takePendingOpens().then((paths) {
      if (paths.isNotEmpty) _openPlaceholders(paths);
    });
    _syncHideOnClose(ref.read(sessionProvider));
    _poll = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _refreshDebounce?.cancel();
    _disposeTray();
    super.dispose();
  }

  void _disposeTray() {
    final icon = _trayIcon;
    if (icon == null) return;
    disposeTray = null;
    _trayIcon = null;
    // So a tray made after the next login gets its image.
    _currentIcon = null;
    icon.dispose();
  }

  void _openPlaceholders(List<String> paths) =>
      openPlaceholders(() => ref.read(sessionProvider), paths);

  void _syncHideOnClose(SessionState session) {
    WindowChannel.setHideOnClose(session.isLoggedIn);
    if (session.isLoggedIn) {
      registerPlaceholderType();
      _ensureTray();
      _refresh();
    } else {
      // Not just hidden: with nobody signed in the × ends the process
      // without going through endProcess.
      _disposeTray();
    }
  }

  /// The close button with a session active.
  Future<void> _onCloseRequested() async {
    // Conta → Preferências decides, and "Perguntar" means it. This used to
    // check for a tray host first and hide whenever it found one — which on
    // Windows is always, so the question there was never asked no matter
    // what the preference said.
    final remembered = ref.read(appPreferencesProvider).closeAction;
    if (remembered == 'quit') {
      await quitApp(ref);
      return;
    }
    if (remembered == 'background') {
      await WindowChannel.hide();
      return;
    }
    final context = rootNavigatorKey.currentContext;
    if (context == null || _asking) return;
    _asking = true;
    var remember = false;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: DialogIconTitle(
            icon: Icons.sync,
            text: context.l10n.closeAskTitle,
            color: Theme.of(context).colorScheme.primary,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.closeAskBody),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: remember,
                onChanged: (v) => setState(() => remember = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(context.l10n.closeAskRemember),
                subtitle: Text(context.l10n.closeAskRememberHint),
              ),
            ],
          ),
          actions: [
            // The × is one pixel from the maximize button: leaving had to
            // be undoable without guessing that Esc works.
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.l10n.commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('quit'),
              child: Text(context.l10n.prefsCloseQuit),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop('background'),
              child: Text(context.l10n.prefsCloseBackground),
            ),
          ],
        ),
      ),
    );
    _asking = false;
    if (choice == null) return; // dismissed: keep the window as it is
    if (remember) {
      await ref.read(appPreferencesProvider.notifier).setCloseAction(choice);
    }
    if (choice == 'quit') {
      await quitApp(ref);
    } else {
      await WindowChannel.hide();
    }
  }

  Future<void> _onWindowHidden() async {
    if (ref.read(appPreferencesProvider).backgroundHintShown) return;
    await DesktopNotifier.notify(
      title: appStrings.notifBackgroundTitle,
      body: appStrings.notifBackgroundBody,
    );
    await ref.read(appPreferencesProvider.notifier).setBackgroundHintShown();
  }

  void _ensureTray() {
    if (_trayIcon != null || !desktopRunsInBackground) return;
    try {
      if (!tray.TrayManager.instance.isSupported()) return;
      final icon = tray.TrayIcon.create();
      if (icon == null) return;
      icon.setTooltip('File Browser Sync');

      final menu = tray.Menu.create()!;
      final status = tray.MenuItem.createWithLabelAndType(
        appStrings.trayChecking,
        tray.MenuItemType.normal,
      )!..isEnabled = false;
      final open = tray.MenuItem.createWithLabelAndType(
        appStrings.trayOpen,
        tray.MenuItemType.normal,
      )!;
      open.addListener((e) {
        if (e is tray.MenuItemClickedEvent) WindowChannel.show();
      });
      final pause = tray.MenuItem.createWithLabelAndType(
        appStrings.trayPauseAll,
        tray.MenuItemType.normal,
      )!;
      pause.addListener((e) {
        if (e is tray.MenuItemClickedEvent) {
          setAllSyncPaused(ref, pause: !_allPaused).whenComplete(_refresh);
        }
      });
      final quit = tray.MenuItem.createWithLabelAndType(
        appStrings.trayQuit,
        tray.MenuItemType.normal,
      )!;
      quit.addListener((e) {
        if (e is tray.MenuItemClickedEvent) quitApp(ref);
      });
      menu
        ..addItem(status)
        ..addSeparator()
        ..addItem(open)
        ..addItem(pause)
        ..addSeparator()
        ..addItem(quit);
      icon.setContextMenu(menu);
      // Without a trigger the menu is not exported over DBus at all
      // (Menu=/NO_DBUSMENU) and KDE/AppIndicator panels show nothing on
      // click. On Linux any click opens it — the panels' usual convention.
      //
      // Windows has no panel in front of the icon: the clicks arrive here,
      // and the convention is the other one — right button for the menu,
      // left button to open the app. With "clicked" the right button did
      // nothing at all and the window had no way back.
      icon.setContextMenuTrigger(
        Platform.isWindows
            ? tray.ContextMenuTrigger.rightClicked
            : tray.ContextMenuTrigger.clicked,
      );
      if (Platform.isWindows) {
        icon.addListener((e) {
          if (e is tray.TrayIconClickedEvent ||
              e is tray.TrayIconDoubleClickedEvent) {
            WindowChannel.show();
          }
        });
      }
      _trayIcon = icon;
      disposeTray = _disposeTray;
      _statusItem = status;
      _pauseItem = pause;
      _openItem = open;
      _quitItem = quit;
      _setIcon('muted');
      // Last, after the menu and trigger: the item must end up "Active" —
      // panels hide "Passive" ones.
      icon.setVisible(true);
    } catch (_) {
      // No tray host on this desktop (or the native library failed): the
      // app keeps working without the icon — reopening it from the app
      // menu brings the window back.
      _trayIcon = null;
    }
  }

  void _setIcon(String name) {
    final icon = _trayIcon;
    if (icon == null || _currentIcon == name) return;
    icon.icon = tray.ImageAsset.fromAsset('assets/tray/$name.png');
    _currentIcon = name;
  }

  void _scheduleRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(seconds: 2), _refresh);
  }

  /// Same summary as the Sincronização tab (syncSummary), so the icon and
  /// the window never disagree.
  Future<void> _refresh() async {
    final client = ref.read(sessionProvider).client;
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (client == null || coordinator == null) return;
    final api = SyncApi(client);
    try {
      // The same half the window shows: a folder the account has only on
      // another device is not this computer's status, and is not ours to
      // pause from here.
      final folders = foldersHere(
        await api.listFolders(),
        await coordinator.engine.folderPaths(),
      );
      final inputs = await Future.wait(
        folders.map((f) async {
          LvFolderStatus? status;
          var conflicts = 0;
          var localErrors = 0;
          var localStopped = false;
          try {
            final local = await ref
                .read(sessionProvider)
                .syncCoordinator
                ?.engine
                .localFolderStatus(f.stFolderId);
            localErrors = local?.errors ?? 0;
            localStopped = local?.state == 'error';
          } catch (_) {}
          try {
            status = await api.folderStatus(f.id);
          } catch (_) {}
          try {
            conflicts = (await api.listConflicts(f.id)).length;
          } catch (_) {}
          return LvFolderSummaryInput(
            paused: f.paused,
            state: localStopped
                ? 'error'
                : (status?.state.isEmpty ?? true ? null : status!.state),
            diskMissing:
                f.pausedReason == 'disk-missing' ||
                (status?.diskMissing ?? false),
            quotaFull: f.quotaHeld || (status?.quotaFull ?? false),
            conflicts: conflicts,
            // Both sides, as on the folder card.
            fileErrors: (status?.fileErrors ?? 0) + localErrors,
          );
        }),
      );
      List<LvDeviceLink>? devices;
      try {
        devices = await api.listDevices();
      } catch (_) {}
      if (!mounted) return;
      final summary = syncSummary(
        inputs,
        devices,
        thisDeviceName: ref.read(sessionProvider).syncCoordinator?.deviceName,
      );
      _notifyIfWorse(summary);
      _allPaused = folders.isNotEmpty && folders.every((f) => f.paused);
      _statusItem?.label = summary.headline;
      _pauseItem?.label = _allPaused
          ? appStrings.trayResumeAll
          : appStrings.trayPauseAll;
      _pauseItem?.isEnabled = folders.isNotEmpty;
      _trayIcon
        ?..setTooltip(appStrings.trayTooltipStatus(summary.headline))
        ..setVisible(true);
      _setIcon(switch (summary.tone) {
        LvSummaryTone.ok => 'ok',
        LvSummaryTone.busy => 'busy',
        LvSummaryTone.attention => 'attention',
        LvSummaryTone.error => 'error',
        LvSummaryTone.muted => 'muted',
      });
      // "Conectando ao servidor…" right after start lasts seconds: look
      // again soon instead of keeping the yellow icon for the whole minute.
      if (summary.reason == LvSummaryReason.checking) {
        _refreshDebounce?.cancel();
        _refreshDebounce = Timer(const Duration(seconds: 10), _refresh);
      }
    } catch (e) {
      if (!mounted) return;
      _statusItem?.label = friendlyErrorMessage(e);
      _setIcon('error');
    }
  }

  /// With the window hidden there is nothing on screen (and on stock GNOME
  /// no tray icon): say so when the summary turns into a problem — once
  /// per new problem, and only if the user wants failure notifications.
  void _notifyIfWorse(LvSyncSummary summary) {
    final reason = summary.reason;
    final previous = _lastReason;
    _lastReason = reason;
    final isProblem =
        summary.tone == LvSummaryTone.error ||
        reason == LvSummaryReason.conflicts;
    if (!_hidden || !isProblem || reason == previous) return;
    if (!ref.read(appPreferencesProvider).notifyOnSyncError) return;
    DesktopNotifier.notify(
      title: appStrings.notifProblemTitle(summary.headline),
      body: appStrings.notifProblemBody,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (previous, next) {
      if (previous?.isLoggedIn != next.isLoggedIn) _syncHideOnClose(next);
    });
    // Anything that happened (a sync finished, an error) can change the
    // summary: refresh shortly after, instead of waiting for the minute.
    ref.listen(activityLogProvider, (previous, next) => _scheduleRefresh());
    // Language changed in Conta: the tray menu is native, it doesn't
    // rebuild with the widgets. Labels from the new locale directly (not
    // appStrings: main's listener may not have run yet), then a refresh
    // redoes the status line and tooltip in the new language.
    ref.listen<Locale>(appLocaleProvider, (_, locale) {
      final s = lookupAppLocalizations(locale);
      _openItem?.label = s.trayOpen;
      _quitItem?.label = s.trayQuit;
      _pauseItem?.label = _allPaused ? s.trayResumeAll : s.trayPauseAll;
      _scheduleRefresh();
    });
    return widget.child;
  }
}
