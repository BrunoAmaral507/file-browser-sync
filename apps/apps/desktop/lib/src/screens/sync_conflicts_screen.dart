import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_ui/lv_ui.dart';

import '../desktop/open_path.dart';
import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../sync/conflict_bulk.dart';
import '../theme/app_theme.dart';
import '../widgets/content_panel.dart';
import '../widgets/dialog_title.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/screen_shortcuts.dart';

/// Lists files Syncthing flagged as conflicting within [folder] and lets the
/// user pick which side stays (POST /api/sync/folders/{id}/conflicts/resolve)
/// — laid out like the web's SyncFolderConflicts.vue: the original file's
/// name, never the raw ".sync-conflict-…" one, and the two versions side by
/// side with their dates and sizes, each with its own "Ficar com…" button.
class SyncConflictsScreen extends ConsumerStatefulWidget {
  const SyncConflictsScreen({super.key, required this.folder});

  final LvSyncFolder folder;

  @override
  ConsumerState<SyncConflictsScreen> createState() =>
      _SyncConflictsScreenState();
}

/// One conflict plus what the server knows about each side (null when the
/// file couldn't be read — e.g. the original was deleted meanwhile).
class _ConflictView {
  _ConflictView(
    this.copy,
    this.current,
    this.copyFile, {
    this.currentText,
    this.copyText,
  });

  final LvConflictCopy copy;
  final FileEntry? current;
  final FileEntry? copyFile;

  /// Each side's content, read from this computer, when it is a small text
  /// file — what lets the two be compared right here instead of guessing
  /// from a date and a size.
  final String? currentText;
  final String? copyText;
}

class _SyncConflictsScreenState extends ConsumerState<SyncConflictsScreen> {
  Future<List<_ConflictView>>? _future;
  String? _busy;

  /// This folder on this computer (local engine config) — both sides of a
  /// conflict exist here too, so they can be opened to compare.
  String? _localRoot;

  /// First 7 characters of this computer's device ID, compared with the
  /// one in a conflict copy's name — never displayed.
  String? _myShortId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  LvApiClient? get _client => ref.read(sessionProvider).client;

  String get _folderName =>
      widget.folder.label.isEmpty ? widget.folder.path : widget.folder.label;

  void _reload() {
    // Block body, not `() => _future = ...` — see sync_errors_screen.dart's
    // _reload for why the arrow form crashes setState() at runtime.
    setState(() {
      _future = _load();
    });
  }

  Future<List<_ConflictView>> _load() async {
    final client = _client;
    if (client == null) return const [];
    final paths = await SyncApi(client).listConflicts(widget.folder.id);
    final coordinator = ref.read(sessionProvider).syncCoordinator;
    if (coordinator != null) {
      try {
        _localRoot = (await coordinator.engine
            .folderPaths())[widget.folder.stFolderId];
        final id = coordinator.engine.deviceId;
        _myShortId = id.length >= 7 ? id.substring(0, 7) : null;
      } catch (_) {
        // Engine not running: no "Abrir", no origin line.
      }
    }
    final files = FilesApi(client);
    final root = widget.folder.path.replaceAll(RegExp(r'^/+|/+$'), '');
    Future<FileEntry?> stat(String rel) async {
      try {
        return await files.get(
          '/${[root, rel].where((p) => p.isNotEmpty).join('/')}',
        );
      } catch (_) {
        return null;
      }
    }

    return Future.wait(
      paths.map((p) async {
        final c = parseConflictPath(p);
        final sides = await Future.wait([
          stat(c.originalPath),
          stat(c.copyPath),
        ]);
        return _ConflictView(
          c,
          sides[0],
          sides[1],
          currentText: await _readText(c.originalPath),
          copyText: await _readText(c.copyPath),
        );
      }),
    );
  }

  /// Up to this size a side is shown inline; bigger files only get "Abrir".
  static const _previewMaxBytes = 64 * 1024;

  /// A side's content from this computer's copy of the folder, or null
  /// when it is not here yet, too big, or not text.
  Future<String?> _readText(String relPath) async {
    final root = _localRoot;
    if (root == null) return null;
    try {
      final file = File('$root/$relPath');
      if (await file.length() > _previewMaxBytes) return null;
      final bytes = await file.readAsBytes();
      if (bytes.contains(0)) return null; // binary
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  }

  /// Opens one side in the desktop's default app for that file type.
  Future<void> _open(String relPath) async {
    final root = _localRoot;
    if (root == null) return;
    final path = '$root/$relPath';
    try {
      if (!File(path).existsSync()) throw StateError('missing');
      if (!await openPath(path)) throw StateError('open failed');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.conflictsCannotOpenFile)),
      );
    }
  }

  /// The file manager on this conflict, the original selected — its
  /// ".sync-conflict" copy sits right next to it.
  Future<void> _reveal(LvConflictCopy c) async {
    final root = _localRoot;
    if (root == null) return;
    final ok = await revealPath('$root/${c.originalPath}');
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.historyCannotOpenFileManager)),
      );
    }
  }

  Future<void> _showContextMenu(Offset position, LvConflictCopy c) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<bool>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(
          value: true,
          child: ListTile(
            leading: const Icon(Icons.folder_open_outlined),
            title: Text(context.l10n.historyShowInFolder),
          ),
        ),
      ],
    );
    if (choice == true) await _reveal(c);
  }

  /// "40 segundos depois" on the side changed last; null on the other side
  /// or a tie.
  static String? _newerBy(FileEntry? a, FileEntry? b) =>
      a != null && b != null && a.modified.isAfter(b.modified)
      ? laterBy(a.modified, b.modified)
      : null;

  /// Where each side's edit was made. The device ID in the copy's name is
  /// whoever edited the CURRENT version (see LvConflictCopy). If that was
  /// this computer, the copy came from elsewhere; otherwise the copy's
  /// origin is unknown, and nothing is claimed about it.
  ({String? current, String? copy}) _origins(LvConflictCopy c) {
    final mine = _myShortId, winner = c.currentEditedBy;
    if (mine == null || winner == null) return (current: null, copy: null);
    final l10n = context.l10n;
    return winner == mine
        ? (
            current: l10n.conflictsEditedHere,
            copy: l10n.conflictsEditedElsewhere,
          )
        : (current: l10n.conflictsEditedElsewhere, copy: null);
  }

  /// [keepCopy] true = the conflicting copy becomes the file ("manter");
  /// false = the current file stays and the copy leaves ("descartar").
  /// Wording mirrors the web's sync.confirmKeepCopy/confirmKeepCurrent.
  Future<void> _confirmResolve(
    _ConflictView c, {
    required bool keepCopy,
  }) async {
    final name = c.copy.name;
    // The original was deleted: "the current version" is the deletion.
    final deleted = c.current == null;
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          // One icon per concept: call_split is "conflict" across the app.
          icon: Icons.call_split,
          color: Theme.of(context).colorScheme.primary,
          text: switch ((keepCopy, deleted)) {
            (true, true) => l10n.conflictsRestoreCopyTitle,
            (true, false) => l10n.conflictsKeepCopyTitle,
            (false, true) => l10n.conflictsKeepDeletedTitle,
            (false, false) => l10n.conflictsKeepCurrentTitle,
          },
        ),
        content: Text(
          // The server archives the losing side as an old version of the
          // original file before changing anything (sync.ResolveConflict),
          // so neither choice loses data — say so instead of scaring.
          switch ((keepCopy, deleted)) {
            (true, true) => l10n.conflictsRestoreCopyMessage(name),
            (true, false) => l10n.conflictsKeepCopyMessage(name),
            (false, true) => l10n.conflictsKeepDeletedMessage(name),
            (false, false) => l10n.conflictsKeepCurrentMessage(name),
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(switch ((keepCopy, deleted)) {
              (true, true) => l10n.conflictsRestoreCopy,
              (true, false) => l10n.conflictsKeepCopy,
              (false, true) => l10n.conflictsKeepDeleted,
              (false, false) => l10n.conflictsKeepCurrent,
            }),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _resolve(c, keepCopy: keepCopy);
  }

  /// "Resolver todos": decides each conflict by [mode], confirms once with
  /// the count, then resolves them one by one (the server archives every
  /// losing side, as for a single one).
  Future<void> _resolveAll(
    List<_ConflictView> conflicts,
    ConflictBulk mode,
  ) async {
    final client = _client;
    if (client == null) return;
    final plan = <(_ConflictView, bool)>[];
    for (final c in conflicts) {
      final keepCopy = conflictBulkKeepsCopy(
        mode,
        currentModified: c.current?.modified,
        copyModified: c.copyFile?.modified,
        currentEditedBy: c.copy.currentEditedBy,
        myShortId: _myShortId,
      );
      if (keepCopy != null) plan.add((c, keepCopy));
    }
    final l10n = context.l10n;
    if (plan.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.conflictsBulkNone)));
      return;
    }
    final skipped = conflicts.length - plan.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogIconTitle(
          icon: Icons.call_split,
          color: Theme.of(context).colorScheme.primary,
          text: l10n.conflictsBulkConfirmTitle(plan.length),
        ),
        content: Text(
          [
            l10n.conflictsBulkConfirmMessage,
            if (skipped > 0) l10n.conflictsBulkSkipped(skipped),
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.conflictsResolveAll),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = '*');
    var done = 0;
    Object? lastError;
    for (final (c, keepCopy) in plan) {
      try {
        await SyncApi(client).resolveConflict(
          widget.folder.id,
          path: c.copy.copyPath,
          action: keepCopy ? LvConflictAction.keep : LvConflictAction.discard,
        );
        done++;
      } catch (e) {
        lastError = e;
      }
    }
    if (!mounted) return;
    setState(() => _busy = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          [
            l10n.conflictsBulkDone(done, plan.length),
            if (lastError != null) friendlyErrorMessage(lastError),
          ].join(' '),
        ),
      ),
    );
    _reload();
  }

  Future<void> _resolve(_ConflictView c, {required bool keepCopy}) async {
    final client = _client;
    if (client == null) return;
    setState(() => _busy = c.copy.copyPath);
    try {
      await SyncApi(client).resolveConflict(
        widget.folder.id,
        path: c.copy.copyPath,
        action: keepCopy ? LvConflictAction.keep : LvConflictAction.discard,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.conflictsResolved(c.copy.name))),
      );
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenShortcuts(
      onRefresh: _reload,
      child: Scaffold(
        appBar: FbSyncAppBar(
          title: context.l10n.conflictsTitle,
          subtitle: _folderName,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: context.l10n.historyRefreshTooltip,
              onPressed: _reload,
            ),
          ],
        ),
        body: ContentPanel(
          child: FutureBuilder<List<_ConflictView>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return PanelMessage(
                  icon: Icons.error_outline,
                  message: context.l10n.conflictsLoadFailed(
                    friendlyErrorMessage(snapshot.error!),
                  ),
                  details: '${snapshot.error}',
                  action: OutlinedButton(
                    onPressed: _reload,
                    child: Text(context.l10n.commonTryAgain),
                  ),
                );
              }
              final conflicts = snapshot.data ?? const [];
              if (conflicts.isEmpty) {
                return PanelMessage(
                  icon: Icons.check_circle_outline,
                  message: context.l10n.conflictsEmpty,
                );
              }
              final colorScheme = Theme.of(context).colorScheme;
              final textTheme = Theme.of(context).textTheme;
              return ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: conflicts.length + 1,
                separatorBuilder: (context, index) => index == 0
                    ? const SizedBox(height: 16)
                    : Divider(height: 32, color: colorScheme.outlineVariant),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    final intro = Text(
                      context.l10n.conflictsIntro,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    );
                    if (conflicts.length < 2) return intro;
                    return Row(
                      children: [
                        Expanded(child: intro),
                        const SizedBox(width: 12),
                        MenuAnchor(
                          menuChildren: [
                            for (final (mode, label) in [
                              (
                                ConflictBulk.newest,
                                context.l10n.conflictsBulkNewest,
                              ),
                              (
                                ConflictBulk.here,
                                context.l10n.conflictsBulkHere,
                              ),
                              (
                                ConflictBulk.elsewhere,
                                context.l10n.conflictsBulkElsewhere,
                              ),
                            ])
                              MenuItemButton(
                                onPressed: () => _resolveAll(conflicts, mode),
                                child: Text(label),
                              ),
                          ],
                          builder: (context, menu, _) => FilledButton.tonalIcon(
                            onPressed: _busy != null
                                ? null
                                : () =>
                                      menu.isOpen ? menu.close() : menu.open(),
                            icon: _busy == '*'
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.done_all, size: 18),
                            label: Text(context.l10n.conflictsResolveAll),
                          ),
                        ),
                      ],
                    );
                  }
                  final c = conflicts[index - 1];
                  final busy = _busy == c.copy.copyPath || _busy == '*';
                  return GestureDetector(
                    onSecondaryTapUp: _localRoot == null
                        ? null
                        : (d) => _showContextMenu(d.globalPosition, c.copy),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.call_split,
                              size: 20,
                              color: colorScheme.tertiary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Tooltip(
                                message: c.copy.originalPath,
                                child: Text(
                                  c.copy.originalPath,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            if (_localRoot != null)
                              TextButton.icon(
                                onPressed: () => _reveal(c.copy),
                                icon: const Icon(
                                  Icons.folder_open_outlined,
                                  size: 18,
                                ),
                                label: Text(context.l10n.historyShowInFolder),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _VersionCard(
                                  heading: context.l10n.conflictsCurrentVersion,
                                  file: c.current,
                                  note: _origins(c.copy).current,
                                  newerBy: _newerBy(c.current, c.copyFile),
                                  text: c.currentText,
                                  otherText: c.copyText,
                                  onOpen:
                                      _localRoot == null || c.current == null
                                      ? null
                                      : () => _open(c.copy.originalPath),
                                  missingText:
                                      context.l10n.conflictsOriginalMissing,
                                  buttonLabel: c.current == null
                                      ? context.l10n.conflictsKeepDeleted
                                      : context.l10n.conflictsKeepCurrent,
                                  onPressed: busy
                                      ? null
                                      : () =>
                                            _confirmResolve(c, keepCopy: false),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _VersionCard(
                                  heading: context.l10n.conflictsCopy,
                                  file: c.copyFile,
                                  note: _origins(c.copy).copy,
                                  newerBy: _newerBy(c.copyFile, c.current),
                                  text: c.copyText,
                                  otherText: c.currentText,
                                  onOpen:
                                      _localRoot == null || c.copyFile == null
                                      ? null
                                      : () => _open(c.copy.copyPath),
                                  missingText:
                                      context.l10n.conflictsCopyUnreadable,
                                  buttonLabel: c.current == null
                                      ? context.l10n.conflictsRestoreCopy
                                      : context
                                            .l10n
                                            .conflictsKeepConflictingCopy,
                                  onPressed: busy
                                      ? null
                                      : () =>
                                            _confirmResolve(c, keepCopy: true),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One side of a conflict: when it was last changed, how big it is, and the
/// button that keeps it.
class _VersionCard extends StatelessWidget {
  const _VersionCard({
    required this.heading,
    required this.file,
    required this.missingText,
    required this.buttonLabel,
    required this.onPressed,
    this.note,
    this.newerBy,
    this.onOpen,
    this.text,
    this.otherText,
  });

  final String heading;
  final FileEntry? file;
  final String missingText;
  final String buttonLabel;
  final VoidCallback? onPressed;

  /// Where this side's edit was made, when known.
  final String? note;

  /// How much later this side was changed ("40 segundos depois"); null
  /// when it is not the newer one.
  final String? newerBy;

  /// This side's content and the other's, when both are small text files
  /// on this computer (see _readText).
  final String? text;
  final String? otherText;

  /// Opens this side locally, to compare before choosing.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final f = file;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Fixed height: the "Mais recente" chip on one side no longer
          // pushes its dates below the other side's.
          SizedBox(
            height: 24,
            child: Row(
              children: [
                Text(
                  heading,
                  style: textTheme.labelMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (newerBy != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: colorScheme.outline),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                    ),
                    child: Text(
                      context.l10n.conflictsNewerBy(newerBy!),
                      style: textTheme.labelSmall,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (f != null) ...[
            Text(
              // Seconds: the two sides often share the same minute.
              context.l10n.conflictsModifiedAt(
                formatDateTimePtBr(f.modified, seconds: true),
              ),
              style: textTheme.bodyMedium,
            ),
            Text(
              [formatFileSize(f.size), ?note].join(' · '),
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ] else
            Text(
              missingText,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          if (text != null && otherText != null) ...[
            const SizedBox(height: 10),
            _TextPreview(text: text!, other: otherText!),
          ],
          const SizedBox(height: 12),
          const Spacer(),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onOpen != null)
                TextButton.icon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(context.l10n.conflictsOpen),
                ),
              OutlinedButton(onPressed: onPressed, child: Text(buttonLabel)),
            ],
          ),
        ],
      ),
    );
  }
}

/// A side's text with the lines the other side doesn't have marked — a
/// plain "what is different here", not a full diff.
class _TextPreview extends StatelessWidget {
  const _TextPreview({required this.text, required this.other});

  final String text;
  final String other;

  Widget _line(
    String line,
    bool differs,
    TextStyle? mono,
    ColorScheme colorScheme,
  ) => Container(
    // A quiet wash, not the attention colour itself: "different", not
    // "danger". The text keeps its normal colour.
    color: differs ? colorScheme.tertiary.withValues(alpha: 0.26) : null,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(
      line.isEmpty ? ' ' : line,
      style: mono,
      softWrap: false,
      overflow: TextOverflow.fade,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final otherLines = const LineSplitter().convert(other).toSet();
    final lines = const LineSplitter().convert(text);
    final onlyHere = lines.where((l) => !otherLines.contains(l)).length;
    final mono = textTheme.bodySmall?.copyWith(fontFamily: LvTheme.monoFamily);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          constraints: const BoxConstraints(maxHeight: 180),
          width: double.infinity,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLowest,
            border: Border.all(color: colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          ),
          child: lines.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    context.l10n.conflictsEmptyFile,
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              // Not a ListView: the cards sit in an IntrinsicHeight, which
              // a lazy viewport cannot answer.
              : SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final line in lines)
                        _line(
                          line,
                          !otherLines.contains(line),
                          mono,
                          colorScheme,
                        ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 4),
        Text(
          context.l10n.conflictsLinesOnlyHere(onlyHere),
          style: textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
