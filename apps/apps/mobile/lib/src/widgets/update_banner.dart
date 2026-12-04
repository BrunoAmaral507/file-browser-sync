import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../session/session_provider.dart';

import '../l10n/l10n.dart';

/// "Nova versão disponível": compares this app's version with the APK the
/// server offers (`/api/apps/`, scripts/publish-apps.sh — same list as the
/// web's Dispositivos page). "Atualizar" downloads it and hands it to
/// Android's installer (which asks to allow installs from this app the
/// first time). Checked when the screen opens and again whenever the app
/// comes back to the front — a version published while the app sat in the
/// background used to need the app closed and reopened. Nothing shown
/// otherwise.
class UpdateBanner extends ConsumerStatefulWidget {
  const UpdateBanner({super.key});

  @override
  ConsumerState<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends ConsumerState<UpdateBanner>
    with WidgetsBindingObserver {
  LvInstaller? _newer;
  bool _downloading = false;

  /// Bytes of the APK received so far, while downloading.
  int _received = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Not mid-download: the installer coming back would re-check under it.
    if (state == AppLifecycleState.resumed && !_downloading) _check();
  }

  Future<void> _check() async {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    try {
      final current = (await PackageInfo.fromPlatform()).version;
      final newer = newerInstaller(
        await AppsApi(client).list(),
        kind: 'apk',
        current: current,
      );
      if (mounted) setState(() => _newer = newer);
    } catch (_) {
      // Only a hint.
    }
  }

  Future<void> _install() async {
    final client = ref.read(sessionProvider).client;
    final newer = _newer;
    if (client == null || newer == null) return;
    setState(() {
      _downloading = true;
      _received = 0;
      _error = null;
    });
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${newer.name}');
      // Streamed into a temporary name, like every other download this app
      // does: 56 MB of APK in the heap is what gets the app killed, and a
      // half file handed to Android's installer only produces a confusing
      // "app not installed".
      // Already downloaded (the installer was dismissed, or the screen
      // went off and the app came back): the rename below only happens on
      // a complete download, so a file of the advertised size is it.
      if (!(newer.size > 0 &&
          file.existsSync() &&
          file.lengthSync() == newer.size)) {
        final partial = File('${file.path}.part');
        final sink = partial.openWrite();
        try {
          var shownAt = DateTime(0);
          await sink.addStream(
            (await AppsApi(client).downloadStream(newer.name)).map((part) {
              _received += part.length;
              final now = DateTime.now();
              if (mounted &&
                  now.difference(shownAt) > const Duration(milliseconds: 250)) {
                shownAt = now;
                setState(() {});
              }
              return part;
            }),
          );
          await sink.close();
        } catch (_) {
          await sink.close().catchError((_) {});
          if (partial.existsSync()) await partial.delete();
          rethrow;
        }
        await partial.rename(file.path);
      }
      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done && mounted) {
        setState(
          () => _error = context.l10n.updateInstallerFailed(result.message),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = context.l10n.updateDownloadFailed(
            friendlyErrorMessage(e),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final newer = _newer;
    if (newer == null) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final fraction = _downloading && newer.size > 0
        ? (_received / newer.size).clamp(0.0, 1.0)
        : null;
    final message =
        _error ??
        (!_downloading
            ? context.l10n.updateAvailable(newer.version ?? '')
            : fraction == null
            ? context.l10n.updateDownloading(newer.version ?? '')
            : context.l10n.updateDownloadingPct(
                newer.version ?? '',
                (fraction * 100).floor(),
              ));
    return Container(
      width: double.infinity,
      color: colorScheme.primaryContainer,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.system_update, color: colorScheme.onPrimaryContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: colorScheme.onPrimaryContainer),
                ),
              ),
              if (!_downloading)
                // Inverted: the theme's filled button is the bar's own color.
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.onPrimaryContainer,
                    foregroundColor: colorScheme.primaryContainer,
                  ),
                  onPressed: _install,
                  child: Text(context.l10n.updateAction),
                ),
            ],
          ),
          if (_downloading)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 8, 4),
              child: LinearProgressIndicator(
                value: fraction,
                semanticsLabel: message,
                color: colorScheme.onPrimaryContainer,
                backgroundColor: colorScheme.onPrimaryContainer.withValues(
                  alpha: 0.2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
