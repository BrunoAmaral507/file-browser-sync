import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../desktop/background_controller.dart';
import '../desktop/open_path.dart';
import '../notifications/desktop_notifier.dart';
import '../session/session_provider.dart';
import '../l10n/l10n.dart';

enum AppUpdatePhase {
  none,
  available,
  downloading,

  /// Windows only: the installer is running and the app is closing to let it
  /// replace its own files. Nothing for the user to do — the installer brings
  /// the app back.
  installing,
  installed,
  failed,
}

class AppUpdateState {
  const AppUpdateState({
    this.phase = AppUpdatePhase.none,
    this.installer,
    this.message,
    this.progress,
  });

  final AppUpdatePhase phase;

  /// The newer installer the server offers.
  final LvInstaller? installer;

  /// What went wrong, or where the file went.
  final String? message;

  /// 0..1 while downloading, when the size is known.
  final double? progress;

  AppUpdateState copyWith({
    AppUpdatePhase? phase,
    String? message,
    double? progress,
  }) => AppUpdateState(
    phase: phase ?? this.phase,
    installer: installer,
    message: message,
    progress: progress,
  );
}

/// "Nova versão disponível": compares this app's version with the
/// installers the server offers (`/api/apps/`, the same ones as the web's
/// Dispositivos page — scripts/publish-apps.sh), at login, every hour and
/// whenever the window comes back.
/// Says it once per version with a notification, and keeps a bar on top of
/// every tab until it is installed. Installing:
/// - AppImage: the new file replaces the running one in place (a running
///   AppImage keeps working from the old one) — then "Reiniciar".
/// - .deb: the system asks for the password (pkexec + apt) — then
///   "Reiniciar". Without pkexec it opens the package in the system's
///   installer.
class AppUpdateNotifier extends StateNotifier<AppUpdateState> {
  AppUpdateNotifier(this._ref) : super(const AppUpdateState());

  final Ref _ref;
  Timer? _timer;
  String? _notified;

  /// "Depois": that version's bar stays away until the app opens again.
  String? _postponed;

  /// The kind this install can update from: on Windows the .exe installer,
  /// an AppImage knows its own file, and anything else was installed from
  /// the .deb. Without the Windows case a Windows user would be offered a
  /// .deb — and nothing would ever install.
  static String get installKind {
    if (Platform.isWindows) return 'exe';
    return Platform.environment.containsKey('APPIMAGE') ? 'appimage' : 'deb';
  }

  void start() {
    _timer ??= Timer.periodic(const Duration(hours: 1), (_) => check());
    check();
  }

  Future<void> check() async {
    final client = _ref.read(sessionProvider).client;
    if (client == null) return;
    if (state.phase == AppUpdatePhase.downloading ||
        state.phase == AppUpdatePhase.installing ||
        state.phase == AppUpdatePhase.installed) {
      return;
    }
    try {
      final current = (await PackageInfo.fromPlatform()).version;
      final newer = newerInstaller(
        await AppsApi(client).list(),
        kind: installKind,
        current: current,
      );
      if (newer == null) {
        state = const AppUpdateState();
        return;
      }
      if (newer.version == _postponed) {
        state = const AppUpdateState();
        return;
      }
      state = AppUpdateState(phase: AppUpdatePhase.available, installer: newer);
      if (_notified != newer.version) {
        _notified = newer.version;
        await DesktopNotifier.notifyWithAction(
          title: appStrings.updateNotifTitle,
          body: appStrings.updateNotifBody('${newer.version}'),
          actionLabel: appStrings.updateNotifAction,
          onAction: () {
            WindowChannel.show();
            install();
          },
        );
      }
    } catch (_) {
      // Next check tries again; nothing to say about a failed look.
    }
  }

  /// Hides the bar for this version until the app opens again.
  void later() {
    _postponed = state.installer?.version;
    state = const AppUpdateState();
  }

  Future<void> install() async {
    final installer = state.installer;
    final client = _ref.read(sessionProvider).client;
    if (installer == null || client == null) return;
    if (state.phase == AppUpdatePhase.downloading) return;
    state = state.copyWith(phase: AppUpdatePhase.downloading);
    try {
      var shown = -1;
      final bytes = await AppsApi(client).download(
        installer.name,
        onProgress: (received, total) {
          if (total == null || total == 0) return;
          // A new state per whole percent, not per network chunk.
          final pct = received * 100 ~/ total;
          if (pct == shown) return;
          shown = pct;
          state = state.copyWith(
            phase: AppUpdatePhase.downloading,
            progress: received / total,
          );
        },
      );
      if (Platform.isWindows) {
        await _installWindows(installer.name, bytes);
        return;
      }
      final appImage = Platform.environment['APPIMAGE'];
      if (installer.kind == 'appimage' && appImage != null) {
        final next = File('$appImage.novo');
        await next.writeAsBytes(bytes, flush: true);
        await Process.run('chmod', ['755', next.path]);
        await next.rename(appImage);
        state = state.copyWith(phase: AppUpdatePhase.installed);
        return;
      }
      final dir = Directory('${Platform.environment['HOME']}/Downloads')
        ..createSync(recursive: true);
      final deb = File('${dir.path}/${installer.name}');
      await deb.writeAsBytes(bytes, flush: true);
      final result = await _pkexecInstall(deb.path);
      if (result == 0) {
        state = state.copyWith(phase: AppUpdatePhase.installed);
      } else if (result == null) {
        // No pkexec: the desktop's own installer takes it from here.
        await openPath(deb.path);
        state = state.copyWith(
          phase: AppUpdatePhase.failed,
          message: appStrings.updateDebOpened,
        );
      } else {
        state = state.copyWith(
          phase: AppUpdatePhase.available,
          message: appStrings.updateDebCancelled(installer.name),
        );
      }
    } catch (e) {
      state = state.copyWith(
        phase: AppUpdatePhase.available,
        message: appStrings.updateDownloadFailed(friendlyErrorMessage(e)),
      );
    }
  }

  /// Windows: the installer runs silently and the app has to get out of the
  /// way, since it cannot replace its own files while running. Everything in
  /// order — stop the local Syncthing, let go of the single-instance name,
  /// start the installer, exit — and the installer's own [Run] entry brings
  /// the app back on the new version.
  ///
  /// Deliberately no requestReopen here: the runner would start a new
  /// instance right away, in the middle of the installation, holding the very
  /// files being replaced.
  Future<void> _installWindows(String name, List<int> bytes) async {
    final dir = await getTemporaryDirectory();
    final setup = File('${dir.path}${Platform.pathSeparator}$name');
    await setup.writeAsBytes(bytes, flush: true);
    state = state.copyWith(phase: AppUpdatePhase.installing);
    // One frame with the message before the window goes away.
    await Future.delayed(const Duration(milliseconds: 400));
    await endProcess(
      () => _ref.read(sessionProvider).syncCoordinator?.dispose(),
      exitProcess: (code) async {
        // /SILENT: no wizard. /CLOSEAPPLICATIONS: anything still holding a
        // file (this process is already on its way out). /NORESTART: the
        // installer never reboots the machine on its own.
        //
        // The await is the whole update: Process.start only asks for the
        // process, and exiting before it answers meant Windows never created
        // it. The app closed, nothing was installed, and the next start was
        // on the same version -- which is exactly what happened to a real
        // install on 2026-11-12, and had never worked: the earlier "test"
        // ran setup.exe from a shell, not from here.
        await Process.start(setup.path, [
          '/SILENT',
          '/CLOSEAPPLICATIONS',
          '/NORESTART',
        ], mode: ProcessStartMode.detached);
        exit(code);
      },
    );
  }

  /// Exit code of `pkexec apt-get install <deb>`, null without pkexec.
  Future<int?> _pkexecInstall(String path) async {
    try {
      final r = await Process.run('pkexec', [
        'apt-get',
        'install',
        '-y',
        '--allow-downgrades',
        path,
      ]);
      // 127: pkexec itself missing from PATH in some shells.
      return r.exitCode == 127 ? null : r.exitCode;
    } on ProcessException {
      return null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final appUpdateProvider =
    StateNotifierProvider<AppUpdateNotifier, AppUpdateState>(
      AppUpdateNotifier.new,
    );
