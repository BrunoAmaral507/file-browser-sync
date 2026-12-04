import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:path_provider/path_provider.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../sync/sync_coordinator.dart';
import '../sync/sync_event_description.dart';
import 'activity_store.dart';

/// The app's languages, for telling what an entry is by its text. Entries
/// are saved as text (activity_store.dart) and keep the language they were
/// written in, so one read back from disk may be in the other language.
final _entryLanguages = [
  for (final locale in appLocales) lookupAppLocalizations(locale),
];

bool _startsWithAny(String text, String Function(AppLocalizations) of) =>
    _entryLanguages.any((s) => text.startsWith(of(s)));

/// "Sincronização concluída" in any of the app's languages.
bool isSyncDoneText(String text) =>
    _startsWithAny(text, (s) => s.eventSyncDone);

/// What kind of change an entry is, by its text (also for entries read
/// back from disk): every row used to carry the same check mark.
IconData activityIcon(String text, {required bool isError}) {
  if (isError) return Icons.error_outline;
  // "Apagado no servidor: x" — the prefix before where it happened.
  if (_startsWithAny(text, (s) => s.eventDeleted('').trim())) {
    return Icons.delete_outline;
  }
  // "Recebido neste computador" — its first word.
  if (_startsWithAny(text, (s) => s.eventReceivedHere.split(' ').first)) {
    return Icons.download_outlined;
  }
  if (_startsWithAny(text, (s) => s.eventUpdatedOnServer)) {
    return Icons.cloud_done_outlined;
  }
  if (isSyncDoneText(text)) return Icons.check_circle_outline;
  return Icons.sync;
}

class ActivityEntry {
  const ActivityEntry({
    required this.time,
    required this.icon,
    required this.isError,
    required this.text,
    required this.folderLabel,
  });

  final DateTime time;
  final IconData icon;
  final bool isError;
  final String text;
  final String? folderLabel;
}

class ActivityLogState {
  const ActivityLogState({this.entries = const [], this.error, this.total = 0});

  /// Newest first, at most [ActivityLog.maxEntries].
  final List<ActivityEntry> entries;
  final String? error;

  /// How many entries were ever added — lets a listener tell exactly which
  /// entries are new even once the list is capped (see
  /// SyncErrorNotifications).
  final int total;

  /// The entries added since [previous].
  List<ActivityEntry> addedSince(ActivityLogState? previous) {
    final n = total - (previous?.total ?? 0);
    return entries.take(n.clamp(0, entries.length)).toList();
  }
}

/// The "Atividade" feed, collected for as long as the user is logged in —
/// not only while ActivityScreen is the visible tab. It used to subscribe
/// in the screen itself, so everything that synced while the user looked
/// at the folder list (the common case) was simply never recorded, and the
/// tab said "Nenhuma atividade" right after files had moved.
/// Kept alive app-wide by SyncErrorNotifications (main.dart); recreated —
/// and so emptied — only when the session's coordinator changes
/// (login/logout).
class ActivityLog extends StateNotifier<ActivityLogState> {
  ActivityLog(this._coordinator, this._client, {this.store})
    : super(const ActivityLogState()) {
    _start();
  }

  static const maxEntries = ActivityStore.maxEntries;

  /// Where this account's activity persists (null = memory only).
  final ActivityStore? store;
  Timer? _saveDebounce;

  final SyncCoordinator? _coordinator;
  final LvApiClient? _client;
  StreamSubscription<LvSyncEvent>? _subscription;
  StreamSubscription<LvSyncEvent>? _localSubscription;
  Map<String, String> _folderLabels = {};

  /// Each folder's raw state right before its most recent StateChanged
  /// event, keyed by stFolderId — lets describeSyncEvents tell a genuine
  /// "just finished syncing" (syncing/scanning → idle) apart from a routine
  /// re-poll (idle → idle) or a wait state giving up (sync-waiting → idle).
  final Map<String, String> _lastRawState = {};

  Future<void> _start() async {
    final coordinator = _coordinator;
    if (coordinator == null) return;
    // What was recorded before this run. total stays 0: none of it is
    // "new", so nothing old gets notified again.
    final saved = await store?.load() ?? const <ActivityEntry>[];
    if (mounted && saved.isNotEmpty && state.entries.isEmpty) {
      state = ActivityLogState(entries: saved, total: 0);
    }
    try {
      await coordinator.ensureReady();
      await _loadLabels();
      if (!mounted) return;
      _subscription = coordinator.watchEvents().listen(_onEvent);
      _localSubscription = coordinator.watchLocalEvents().listen(
        (e) => _onEvent(e, onThisDevice: true),
      );
    } catch (e) {
      if (mounted) {
        state = ActivityLogState(
          entries: state.entries,
          error: e.toString(),
          total: state.total,
        );
      }
    }
  }

  Future<void> _loadLabels() async {
    final client = _client;
    if (client == null) return;
    try {
      final folders = await SyncApi(client).listFolders();
      _folderLabels = {
        for (final f in folders)
          f.stFolderId: f.label.isEmpty ? f.path : f.label,
      };
    } catch (_) {
      // Best-effort: entries fall back to the folder ID.
    }
  }

  void _onEvent(LvSyncEvent event, {bool onThisDevice = false}) {
    final folderId = event.folderId;
    final previousState = folderId == null ? null : _lastRawState[folderId];
    final descriptions = describeSyncEvents(
      event,
      previousState: previousState,
      onThisDevice: onThisDevice,
    );
    if (event.type == 'StateChanged' && folderId != null) {
      final to = event.data['to'] as String?;
      if (to != null) _lastRawState[folderId] = to;
    }
    if (descriptions.isEmpty) return;
    // Syncthing repeats some events (an error state is often reported twice
    // in a row): the same line for the same folder within a minute adds
    // nothing — and would notify twice.
    final latest = state.entries.isEmpty ? null : state.entries.first;
    if (descriptions.length == 1 &&
        latest != null &&
        latest.text == descriptions.single.text &&
        latest.folderLabel ==
            (_folderLabels[folderId] ?? appStrings.activityDefaultFolder) &&
        event.time.difference(latest.time).abs() < const Duration(minutes: 1)) {
      return;
    }
    // A folder created after login: learn its label for the next entries.
    if (folderId != null && !_folderLabels.containsKey(folderId)) {
      _loadLabels();
    }
    // Never the raw Syncthing folder ID when the label isn't known yet.
    final folderLabel =
        _folderLabels[folderId] ?? appStrings.activityDefaultFolder;
    final added = descriptions.length;
    final entries = [
      // Newest first; several entries from one event (e.g. FolderErrors
      // with multiple files) keep their own order.
      for (final description in descriptions)
        ActivityEntry(
          time: event.time,
          icon: activityIcon(description.text, isError: description.isError),
          isError: description.isError,
          text: description.text,
          folderLabel: folderLabel,
        ),
      ...state.entries,
    ];
    state = ActivityLogState(
      entries: entries.length > maxEntries
          ? entries.sublist(0, maxEntries)
          : entries,
      total: state.total + added,
    );
    _saveDebounce?.cancel();
    _saveDebounce = Timer(
      const Duration(seconds: 2),
      () => store?.save(state.entries),
    );
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    store?.save(state.entries);
    _subscription?.cancel();
    _localSubscription?.cancel();
    super.dispose();
  }
}

final activityLogProvider =
    StateNotifierProvider<ActivityLog, ActivityLogState>((ref) {
      final coordinator = ref.watch(
        sessionProvider.select((s) => s.syncCoordinator),
      );
      final session = ref.read(sessionProvider);
      final client = session.client;
      return ActivityLog(
        coordinator,
        client,
        store: client == null
            ? null
            : ActivityStore.lazy(
                getApplicationSupportDirectory().then(
                  (dir) => File(
                    '${dir.path}/activity-'
                    '${_accountKey(client.baseUrl, session.username ?? '')}'
                    '.json',
                  ),
                ),
              ),
      );
    });

/// One activity file per server + user, without the address or name in
/// the file name.
String _accountKey(String baseUrl, String username) => sha256
    .convert(utf8.encode('$baseUrl|$username'))
    .toString()
    .substring(0, 16);
