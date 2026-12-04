import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:open_filex/open_filex.dart';

import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../sync/storage_access.dart';
import '../sync/sync_activity.dart';
import '../sync/sync_coordinator.dart';
import '../widgets/fbsync_app_bar.dart';
import 'folders_shared.dart';

/// One synced folder as it is on the phone: the files that are already
/// here, read straight from disk. Opening one costs no network — the point
/// of syncing it in the first place. ServerFilesScreen is the opposite
/// screen (everything on the server, downloaded on demand).
class LocalFolderScreen extends ConsumerStatefulWidget {
  const LocalFolderScreen({
    super.key,
    required this.folderId,
    this.subPath = '',
  });

  final String folderId;

  /// A subfolder inside it ("Viagem/Dia 1"), or '' for the folder itself.
  /// Opened by tapping a subfolder; the back button climbs one level.
  final String subPath;

  @override
  ConsumerState<LocalFolderScreen> createState() => _LocalFolderScreenState();
}

/// What the screen needs, resolved together: the server's folder (for its
/// name) and this phone's copy of it.
typedef _LocalFolder = ({
  LvSyncFolder folder,
  String name,
  String localPath,
  List<FileSystemEntity> entries,
  bool hasAccess,
});

class _LocalFolderScreenState extends ConsumerState<LocalFolderScreen> {
  Future<_LocalFolder>? _future;

  /// The file being handed to another app, if any.
  String? _opening;

  SyncActivity? _activity;

  /// Read once here: "ref" cannot be used after the screen is gone, and a
  /// copy outlives it when the person goes back.
  SyncCoordinator? _coordinator;
  bool _wasBusy = false;

  @override
  void initState() {
    super.initState();
    _coordinator = ref.read(sessionProvider).syncCoordinator;
    _activity = _coordinator?.activity;
    _activity?.addListener(_activityChanged);
    _reload();
  }

  @override
  void dispose() {
    _activity?.removeListener(_activityChanged);
    super.dispose();
  }

  /// A pass here ended: what it brought down shows up in the list.
  void _activityChanged() {
    final busy = _activity!.value.containsKey(widget.folderId);
    if (_wasBusy && !busy && mounted) _reload();
    _wasBusy = busy;
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<_LocalFolder> _load() async {
    final session = ref.read(sessionProvider);
    final client = session.client;
    final coordinator = session.syncCoordinator;
    if (client == null || coordinator == null) {
      throw StateError('no session');
    }
    final folders = await SyncApi(client).listFolders(includeShared: true);
    final folder = folders.where((f) => f.id == widget.folderId).firstOrNull;
    final localPath = await coordinator.localPathFor(widget.folderId);
    if (folder == null || localPath == null) {
      // Stopped syncing here while the screen was open.
      throw StateError('not on this phone');
    }
    // Without "Acesso a todos os arquivos" Android lists only the files
    // this app itself created — no error, just a short list. Saying so
    // beats showing a folder that looks half empty.
    final hasAccess = await StorageAccess.hasAllFilesAccess();
    final dir = Directory(
      widget.subPath.isEmpty ? localPath : '$localPath/${widget.subPath}',
    );
    final entries = await dir.exists()
        ? await dir.list(followLinks: false).toList()
        : <FileSystemEntity>[];
    entries.removeWhere((e) => _name(e).startsWith('.'));
    entries.sort((a, b) {
      final aDir = a is Directory;
      if (aDir != (b is Directory)) return aDir ? -1 : 1;
      return _name(a).toLowerCase().compareTo(_name(b).toLowerCase());
    });
    return (
      folder: folder,
      name: widget.subPath.isEmpty
          ? folderName(folder)
          : widget.subPath.split('/').last,
      localPath: localPath,
      entries: entries,
      hasAccess: hasAccess,
    );
  }

  static String _name(FileSystemEntity entity) =>
      entity.path.split('/').where((s) => s.isNotEmpty).last;

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _open(File file) async {
    if (_opening != null) return;
    setState(() => _opening = _name(file));
    try {
      final result = await OpenFilex.open(file.path);
      if (!mounted) return;
      if (result.type == ResultType.noAppToOpen) {
        _snack(context.l10n.filesNoAppToOpen(_name(file)));
      } else if (result.type != ResultType.done) {
        _snack(context.l10n.filesCannotOpen(_name(file)));
      }
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  /// Whether what is changed here goes up: not in a folder the server only
  /// sends, nor in one shared with "Pode ver" — there a deletion here is
  /// never followed and the item would just be missing on this phone.
  static bool _editable(LvSyncFolder folder) =>
      folder.canEdit && folder.mode != LvSyncMode.sendOnly;

  /// A change made here reaches the server with the next pass — run it now
  /// instead of waiting up to 15 minutes. Its outcome shows on the folder's
  /// status in Arquivos, like any other pass.
  void _syncSoon(LvSyncFolder folder) => syncSoon(_coordinator, folder);

  /// Asks for a name in [dirPath] and returns the free path it names, or
  /// null (cancelled, unchanged, invalid or taken — the last two said).
  Future<String?> _askName({
    required String title,
    required String action,
    required String dirPath,
    String initial = '',
    bool keepInitial = false,
  }) async {
    final controller = TextEditingController(text: initial);
    // The name without the extension starts selected, ready to be typed over.
    final dot = initial.lastIndexOf('.');
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: dot > 0 ? dot : initial.length,
    );
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: keepInitial || initial.isEmpty
                ? context.l10n.phoneName
                : context.l10n.phoneNewName,
          ),
          onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(action),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return null;
    // Renaming to the same name is nothing; a kept default ("Novo
    // arquivo.txt") is a choice.
    if (name == initial && !keepInitial) return null;
    // A dot name is hidden from sync (the marker, partial downloads) and a
    // "/" would put it somewhere else.
    if (name.contains('/') || name.startsWith('.')) {
      _snack(context.l10n.phoneRenameInvalid);
      return null;
    }
    final target = '$dirPath/$name';
    if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      _snack(context.l10n.phoneRenameExists(name));
      return null;
    }
    return target;
  }

  /// Runs a change on disk, then the pass that sends it up — also when the
  /// person left the folder meanwhile: the pass used to be asked through
  /// this screen, and a big copy that finished after going back was never
  /// sent until something else started a pass (2026-12-02).
  Future<void> _change(
    LvSyncFolder folder,
    Future<void> Function() action, {
    String Function()? done,
  }) async {
    final coordinator = _coordinator;
    try {
      await action();
    } on FileSystemException catch (e) {
      if (mounted) _snack(context.l10n.phoneActionFailed(e.message));
      return;
    }
    syncSoon(coordinator, folder);
    if (!mounted) return;
    if (done != null) _snack(done());
    _reload();
  }

  /// Shown on the folder's row and inside it, wherever the person goes
  /// while it runs; cleared by whoever set it.
  Future<void> _copying(Future<void> Function() copy) async {
    final activity = _activity;
    final id = widget.folderId;
    activity?.set(id, const FolderActivity(copying: true));
    try {
      await copy();
    } finally {
      if (activity?.local[id]?.copying ?? false) activity!.set(id, null);
    }
  }

  Future<void> _rename(LvSyncFolder folder, FileSystemEntity entry) async {
    final target = await _askName(
      title: context.l10n.phoneRename,
      action: context.l10n.phoneRename,
      dirPath: entry.parent.path,
      initial: _name(entry),
    );
    if (target == null) return;
    await _change(folder, () => entry.rename(target));
  }

  String _here(_LocalFolder data) => widget.subPath.isEmpty
      ? data.localPath
      : '${data.localPath}/${widget.subPath}';

  Future<void> _newFolder(_LocalFolder data) async {
    final target = await _askName(
      title: context.l10n.phoneNewFolder,
      action: context.l10n.phoneCreate,
      dirPath: _here(data),
    );
    if (target == null) return;
    await _change(data.folder, () => Directory(target).create());
  }

  Future<void> _newFile(_LocalFolder data) async {
    final target = await _askName(
      title: context.l10n.phoneNewFile,
      action: context.l10n.phoneCreate,
      dirPath: _here(data),
      initial: context.l10n.phoneNewFileDefault,
      keepInitial: true,
    );
    if (target == null) return;
    await _change(data.folder, () => File(target).create(exclusive: true));
  }

  /// "nome (2).ext" — the first free name in [dir], so a copy never
  /// replaces a file that is already here.
  static String _freePath(String dir, String name) {
    var candidate = '$dir/$name';
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (
      var n = 2;
      FileSystemEntity.typeSync(candidate) != FileSystemEntityType.notFound;
      n++
    ) {
      candidate = '$dir/$stem ($n)$ext';
    }
    return candidate;
  }

  /// Copies under a hidden name and renames at the end: an app closed
  /// mid-copy used to leave a cut file under the real name, which the next
  /// pass would have sent as if whole (2026-12-02).
  /// A leftover hidden copy is swept by the sync pass after an hour.
  static Future<void> _copyWhole(File from, String to) async {
    final slash = to.lastIndexOf('/');
    final temp = File(
      '${to.substring(0, slash)}/.${to.substring(slash + 1)}.fbsync-part',
    );
    await from.copy(temp.path);
    await temp.rename(to);
  }

  Future<void> _copyFiles(_LocalFolder data) async {
    final dir = _here(data);
    var started = false;
    // A copy cut by closing the app left its picker copy in the cache.
    await FilePicker.clearTemporaryFiles();
    try {
      // Android copies a picked file before handing it over, and that took
      // seconds with nothing on screen for a big one (2026-12-01).
      final picked = await FilePicker.pickFiles(
        onFileLoading: (status) {
          if (status == FilePickerStatus.picking && !started) {
            started = true;
            _activity?.set(
              widget.folderId,
              const FolderActivity(copying: true),
            );
          }
        },
      );
      final paths = picked.map((f) => f.path).nonNulls.toList();
      if (paths.isEmpty) return;
      await _copying(
        () => _change(data.folder, () async {
          for (final p in paths) {
            // Streamed by the OS: a video copies without passing through
            // the heap.
            await _copyWhole(File(p), _freePath(dir, p.split('/').last));
          }
        }, done: () => context.l10n.phoneCopied(paths.length)),
      );
    } finally {
      final activity = _activity;
      if (activity?.local[widget.folderId]?.copying ?? false) {
        activity!.set(widget.folderId, null);
      }
      // file_picker hands out copies in the app's cache; they are ours to
      // remove, also when copying failed (700 MB were left behind).
      await FilePicker.clearTemporaryFiles();
    }
  }

  Future<void> _copyFolder(_LocalFolder data) async {
    await StorageAccess.ensure(context);
    if (!mounted) return;
    final source = await FilePicker.getDirectoryPath();
    if (source == null || !mounted) return;
    final dir = _here(data);
    // Into itself (or into one of its own subfolders) would never end.
    if (dir == source || dir.startsWith('$source/')) {
      _snack(context.l10n.phoneCopyIntoItself);
      return;
    }
    final target = _freePath(
      dir,
      source.split('/').where((s) => s.isNotEmpty).last,
    );
    var count = 0;
    Future<void> copyTree(Directory from, String to) async {
      await Directory(to).create(recursive: true);
      await for (final e in from.list(followLinks: false)) {
        final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        // Never another folder's sync marker (it would claim this copy),
        // nor anything else hidden — sync skips those anyway.
        if (name.startsWith('.')) continue;
        if (e is Directory) {
          await copyTree(e, '$to/$name');
        } else if (e is File) {
          await _copyWhole(e, '$to/$name');
          count++;
        }
      }
    }

    await _copying(
      () => _change(
        data.folder,
        () => copyTree(Directory(source), target),
        done: () => context.l10n.phoneCopied(count),
      ),
    );
  }

  Future<void> _addSheet(_LocalFolder data) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: Text(context.l10n.phoneNewFolder),
              onTap: () => Navigator.of(context).pop('pasta'),
            ),
            ListTile(
              leading: const Icon(Icons.note_add_outlined),
              title: Text(context.l10n.phoneNewFile),
              onTap: () => Navigator.of(context).pop('arquivo'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.file_copy_outlined),
              title: Text(context.l10n.phoneCopyFiles),
              subtitle: Text(context.l10n.phoneCopyHint),
              onTap: () => Navigator.of(context).pop('copiar-arquivos'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_folder_upload_outlined),
              title: Text(context.l10n.phoneCopyFolder),
              onTap: () => Navigator.of(context).pop('copiar-pasta'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'pasta':
        await _newFolder(data);
      case 'arquivo':
        await _newFile(data);
      case 'copiar-arquivos':
        await _copyFiles(data);
      case 'copiar-pasta':
        await _copyFolder(data);
    }
  }

  Future<void> _delete(LvSyncFolder folder, FileSystemEntity entry) async {
    final isDir = entry is Directory;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.phoneDeleteTitle(_name(entry))),
        content: Text(
          isDir
              ? context.l10n.phoneDeleteFolderMessage
              : context.l10n.phoneDeleteFileMessage,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.phoneDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await entry.delete(recursive: true);
    } on FileSystemException catch (e) {
      if (mounted) _snack(context.l10n.phoneActionFailed(e.message));
      return;
    }
    _syncSoon(folder);
    _reload();
  }

  Widget _menu(_LocalFolder data, FileSystemEntity entry) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: context.l10n.phoneItemOptions(_name(entry)),
      onSelected: (value) {
        if (value == 'abrir' && entry is File) _open(entry);
        if (value == 'renomear') _rename(data.folder, entry);
        if (value == 'excluir') _delete(data.folder, entry);
      },
      itemBuilder: (context) => [
        if (entry is File)
          PopupMenuItem(
            value: 'abrir',
            child: ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text(context.l10n.commonOpen),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        PopupMenuItem(
          value: 'renomear',
          child: ListTile(
            leading: const Icon(Icons.drive_file_rename_outline),
            title: Text(context.l10n.phoneRename),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'excluir',
          child: ListTile(
            leading: Icon(Icons.delete_outline, color: colorScheme.error),
            title: Text(
              context.l10n.phoneDelete,
              style: TextStyle(color: colorScheme.error),
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_LocalFolder>(
      future: _future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return Scaffold(
          appBar: FbSyncAppBar(
            leading: BackToButton(onPressed: () => Navigator.of(context).pop()),
            title: data?.name ?? context.l10n.phoneTitle,
            subtitle: data == null ? null : phoneFolderLabel(data.localPath),
          ),
          body: Column(
            children: [
              if (_opening != null)
                Semantics(
                  liveRegion: true,
                  label: context.l10n.filesOpening(_opening!),
                  child: const LinearProgressIndicator(minHeight: 3),
                ),
              if (_activity case final activity?)
                FolderActivityBar(
                  activity: activity,
                  folderId: widget.folderId,
                ),
              Expanded(child: _body(context, snapshot)),
            ],
          ),
          floatingActionButton:
              data != null && data.hasAccess && _editable(data.folder)
              ? FloatingActionButton.extended(
                  onPressed: () => _addSheet(data),
                  icon: const Icon(Icons.add),
                  label: Text(context.l10n.phoneAdd),
                )
              : null,
        );
      },
    );
  }

  Widget _body(BuildContext context, AsyncSnapshot<_LocalFolder> snapshot) {
    final colorScheme = Theme.of(context).colorScheme;
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return EmptyMessage(
        icon: Icons.folder_off_outlined,
        text: context.l10n.phoneFolderLoadFailed(
          friendlyErrorMessage(snapshot.error!),
        ),
        action: OutlinedButton(
          onPressed: _reload,
          child: Text(context.l10n.commonRetry),
        ),
      );
    }
    final data = snapshot.data!;
    if (!data.hasAccess) {
      return EmptyMessage(
        icon: Icons.folder_shared_outlined,
        text: context.l10n.phoneNeedsAccess,
        action: FilledButton(
          onPressed: () async {
            if (await StorageAccess.ensure(context)) _reload();
          },
          child: Text(context.l10n.commonAllow),
        ),
      );
    }
    if (data.entries.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 80),
          EmptyMessage(
            icon: Icons.folder_open,
            text: context.l10n.phoneFolderEmpty,
          ),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: () async => _reload(),
      child: ListView.separated(
        // Room for the "Adicionar" button over the last row's ⋮.
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: data.entries.length,
        separatorBuilder: (context, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final entry = data.entries[index];
          final name = _name(entry);
          final menu = _editable(data.folder) ? _menu(data, entry) : null;
          // Subfolders sync like everything else (PollingSyncEngine walks
          // them), so they open into the same screen, one level down.
          if (entry is Directory) {
            return ListTile(
              minTileHeight: 56,
              leading: Icon(Icons.folder, color: colorScheme.primary),
              title: Text(name),
              trailing: menu ?? const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => LocalFolderScreen(
                    folderId: widget.folderId,
                    subPath: widget.subPath.isEmpty
                        ? name
                        : '${widget.subPath}/$name',
                  ),
                ),
              ),
            );
          }
          if (entry is! File) return const SizedBox.shrink();
          final stat = entry.statSync();
          return ListTile(
            minTileHeight: 56,
            leading: Icon(
              Icons.insert_drive_file_outlined,
              color: colorScheme.onSurfaceVariant,
            ),
            title: Text(name),
            subtitle: Text(
              '${formatFileSize(stat.size)} · '
              '${relativeTimePtBr(stat.modified)}',
            ),
            trailing: menu,
            onTap: () => _open(entry),
          );
        },
      ),
    );
  }
}
