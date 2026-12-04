import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../desktop/background_controller.dart';
import '../router.dart';
import '../session/session_provider.dart';
import 'desktop_notifier.dart';
import '../l10n/l10n.dart';

/// Bumped whenever a notice goes out — the Sincronização screen re-reads
/// its "A Lixeira ocupa…" banner then, so both show up together.
final trashNoticeProvider = StateProvider<int>((ref) => 0);

/// What a notice says: files that went to the Lixeira while the quota was
/// at least [TrashQuotaCheck.threshold] used.
class TrashQuotaNotice {
  const TrashQuotaNotice({
    required this.files,
    required this.bytes,
    required this.used,
    required this.total,
  });

  final int files;
  final int bytes;
  final int used;
  final int total;

  String get title => appStrings.trashQuotaTitle;

  String get body => appStrings.trashQuotaBody(
    files,
    formatFileSize(bytes),
    formatFileSize(used),
    formatFileSize(total),
  );
}

/// Decides whether deleting on this computer deserves a notice: files
/// deleted here go to the server's Lixeira, which counts in the quota — so
/// with the quota (nearly) full, deleting frees nothing until the Lixeira
/// is emptied. Emptying stays a deliberate step on the Lixeira tab: a
/// mistaken delete must never lose a file for good.
class TrashQuotaCheck {
  TrashQuotaCheck({
    required this.usage,
    required this.retention,
    required this.listTrash,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _since = _now();
  }

  /// Same point as the web sidebar's red bar.
  static const threshold = 0.9;

  final Future<LvDiskUsage> Function() usage;
  final Future<LvVersionUsage> Function() retention;
  final Future<List<LvTrashItem>> Function() listTrash;
  final DateTime Function() _now;

  /// Lixeira items newer than this have not been told about yet.
  late DateTime _since;

  Future<TrashQuotaNotice?> check() async {
    final u = await usage();
    if (!u.quota || u.total <= 0 || u.used / u.total < threshold) {
      // Deletions while there is room are no news later either.
      _since = _now();
      return null;
    }
    if (!(await retention()).policy.countsTowardQuota) {
      _since = _now();
      return null;
    }
    final fresh = (await listTrash())
        .where((i) => i.latestTaken.isAfter(_since))
        .toList();
    if (fresh.isEmpty) return null;
    _since = fresh
        .map((i) => i.latestTaken)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    return TrashQuotaNotice(
      files: fresh.length,
      bytes: fresh.fold(0, (sum, i) => sum + i.latestSize),
      used: u.used,
      total: u.total,
    );
  }
}

/// Wraps the app: after files are deleted on this computer, tells the user
/// when they went to a Lixeira that keeps the quota full, with a button
/// that opens the Lixeira tab. Checks only after local deletions (the
/// server's usage figure walks the whole folder), [settle] after the last
/// one — the server applies them within a second or two — once more
/// [retry] later if nothing had arrived yet, and at most once per
/// [cooldown]; what happens meanwhile goes in the next notice.
class TrashQuotaNotices extends ConsumerStatefulWidget {
  const TrashQuotaNotices({super.key, required this.child});

  final Widget child;

  static const settle = Duration(seconds: 5);
  static const retry = Duration(seconds: 15);
  static const cooldown = Duration(minutes: 5);

  @override
  ConsumerState<TrashQuotaNotices> createState() => _TrashQuotaNoticesState();
}

class _TrashQuotaNoticesState extends ConsumerState<TrashQuotaNotices> {
  StreamSubscription<void>? _deletions;
  Timer? _timer;
  TrashQuotaCheck? _check;
  DateTime? _lastNotice;

  @override
  void initState() {
    super.initState();
    _watch(ref.read(sessionProvider));
  }

  Future<void> _watch(SessionState session) async {
    await _deletions?.cancel();
    _deletions = null;
    _timer?.cancel();
    _check = null;
    final coordinator = session.syncCoordinator;
    final client = session.client;
    if (coordinator == null || client == null) return;
    final api = SyncApi(client);
    final check = _check = TrashQuotaCheck(
      usage: api.usage,
      retention: api.retention,
      listTrash: api.listTrash,
    );
    try {
      await coordinator.ensureReady();
    } catch (_) {
      return; // The folder screen says why sync can't start.
    }
    if (!mounted || _check != check) return;
    _deletions = coordinator.watchLocalDeletions().listen((_) => _schedule());
  }

  void _schedule() {
    var wait = TrashQuotaNotices.settle;
    final last = _lastNotice;
    if (last != null) {
      final cooling =
          TrashQuotaNotices.cooldown - DateTime.now().difference(last);
      if (cooling > wait) wait = cooling;
    }
    _timer?.cancel();
    _timer = Timer(wait, () => _run(retryIfNothing: true));
  }

  Future<void> _run({bool retryIfNothing = false}) async {
    final check = _check;
    if (check == null) return;
    TrashQuotaNotice? notice;
    try {
      notice = await check.check();
    } catch (_) {
      return; // Only a hint.
    }
    if (!mounted) return;
    if (notice == null) {
      // The server may not have applied the deletion yet (a folder that is
      // not held waits for Syncthing's own pass): look once more.
      if (retryIfNothing && _timer?.isActive != true) {
        _timer = Timer(TrashQuotaNotices.retry, _run);
      }
      return;
    }
    _lastNotice = DateTime.now();
    ref.read(trashNoticeProvider.notifier).state++;
    await DesktopNotifier.notifyWithAction(
      title: notice.title,
      body: notice.body,
      actionLabel: appStrings.trashQuotaOpen,
      onAction: _openTrash,
    );
  }

  void _openTrash() {
    WindowChannel.show();
    final context = rootNavigatorKey.currentContext;
    if (context != null) GoRouter.of(context).go('/lixeira');
  }

  @override
  void dispose() {
    _deletions?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sessionProvider.select((s) => s.syncCoordinator),
      (previous, next) => _watch(ref.read(sessionProvider)),
    );
    return widget.child;
  }
}
