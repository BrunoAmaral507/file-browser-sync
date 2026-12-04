import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:path_provider/path_provider.dart';

import '../desktop/background_controller.dart';
import '../desktop/open_path.dart';
import '../router.dart';
import '../session/session_provider.dart';
import '../sync/sync_coordinator.dart' show homeDirSuffixForServer;
import 'desktop_notifier.dart';
import '../l10n/l10n.dart';

/// "zzdono compartilhou “Viagem 2026” com você" — said once.
({String title, String body}) newShareText(List<FileEntry> fresh) {
  if (fresh.length == 1) {
    final i = fresh.first;
    return (
      title: appStrings.shareOneTitle,
      body: appStrings.shareOneBody('${i.sharedBy}', i.name),
    );
  }
  return (
    title: appStrings.shareManyTitle,
    body: appStrings.shareManyBody(fresh.length),
  );
}

/// Where "Ver na web" leads: the shared item in my files on the server
/// (it shows up at their root), or the root itself for several.
String newShareWebUrl(String baseUrl, List<FileEntry> fresh) {
  final base = baseUrl.replaceFirst(RegExp(r'/+$'), '');
  if (fresh.length != 1) return '$base/files/';
  final i = fresh.first;
  return '$base/files/${Uri.encodeComponent(i.name)}${i.isDir ? '/' : ''}';
}

/// Wraps the app: looks for new shares on login and every [every], also
/// with the window closed, and offers "Sincronizar" (the add-folder dialog,
/// where the shared item is listed with its icon).
class ShareNotices extends ConsumerStatefulWidget {
  const ShareNotices({super.key, required this.child});

  final Widget child;

  static const every = Duration(minutes: 5);

  @override
  ConsumerState<ShareNotices> createState() => _ShareNoticesState();
}

class _ShareNoticesState extends ConsumerState<ShareNotices> {
  Timer? _timer;
  NewShareCheck? _check;
  LvApiClient? _client;

  @override
  void initState() {
    super.initState();
    _watch(ref.read(sessionProvider));
  }

  Future<void> _watch(SessionState session) async {
    final client = session.client;
    // initState and the session listener both land here for the same
    // login: two checks at once would both see the share as new.
    if (identical(client, _client)) return;
    _client = client;
    _timer?.cancel();
    _check = null;
    if (client == null) return;
    final dir = await getApplicationSupportDirectory();
    final user = session.username ?? 'usuario';
    final check = _check = NewShareCheck(
      listRoot: () => FilesApi(client).get('/'),
      store: File(
        '${dir.path}/shared-seen-${homeDirSuffixForServer(client.baseUrl)}'
        '-$user.json',
      ),
    );
    if (!mounted) return;
    await _run(check);
    _timer = Timer.periodic(ShareNotices.every, (_) => _run(check));
  }

  Future<void> _run(NewShareCheck check) async {
    if (_check != check) return;
    List<FileEntry> fresh;
    try {
      fresh = await check.check();
    } catch (_) {
      return; // Only a notice.
    }
    if (fresh.isEmpty || !mounted || _check != check) return;
    final text = newShareText(fresh);
    final url = newShareWebUrl(_client!.baseUrl, fresh);
    await DesktopNotifier.notifyWithActions(
      title: text.title,
      body: text.body,
      actions: [
        // Just looking comes first: nothing is downloaded.
        (appStrings.shareViewOnWeb, () => openPath(url)),
        (appStrings.shareSync, _openAdd),
      ],
    );
  }

  void _openAdd() {
    WindowChannel.show();
    final context = rootNavigatorKey.currentContext;
    if (context != null) GoRouter.of(context).go('/sincronizacao?nova=1');
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sessionProvider.select((s) => s.client),
      (previous, next) => _watch(ref.read(sessionProvider)),
    );
    return widget.child;
  }
}
