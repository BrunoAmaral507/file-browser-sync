import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../files/opened_file.dart';
import '../l10n/l10n.dart';
import '../session/session_provider.dart';
import '../widgets/app_drawer.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/message_panel.dart';

/// Everything on the server, like the web: browse folders, download a file
/// on demand and open it with the phone's own app. Separate from
/// FilesScreen, which lists only what this phone syncs and opens it from
/// disk — this screen is the one that needs the network.
class ServerFilesScreen extends ConsumerStatefulWidget {
  const ServerFilesScreen({super.key});

  @override
  ConsumerState<ServerFilesScreen> createState() => _ServerFilesScreenState();
}

class _ServerFilesScreenState extends ConsumerState<ServerFilesScreen>
    with WidgetsBindingObserver {
  String _path = '/';
  Future<FileEntry>? _future;

  /// The file being downloaded to open, if any.
  String? _opening;

  /// The last file handed to another app, while it is worth watching.
  OpenedFile? _opened;

  /// Set once that file comes back changed: the banner offering to send it
  /// to the server, which is the only way an edit made out there ever
  /// gets back in.
  OpenedFile? _changed;

  bool _sending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Coming back from the other app is the moment to look: there is no
  /// notification when something else writes to our cache.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final opened = _opened;
    if (opened == null || !opened.changed) return;
    setState(() {
      _changed = opened;
      _opened = null;
    });
  }

  Future<void> _sendBack(OpenedFile opened) async {
    final client = ref.read(sessionProvider).client;
    if (client == null || _sending) return;
    setState(() => _sending = true);
    try {
      // Streamed, like the sync engine's own passes: readAsBytes on a
      // video the person just edited runs the app out of heap and Android
      // kills it mid-send.
      final stat = await opened.file.stat();
      await _files(client).uploadFile(
        opened.serverPath,
        length: stat.size,
        key: 'aberto-${stat.size}-${stat.modified.microsecondsSinceEpoch}',
        open: opened.file.openRead,
      );
      if (!mounted) return;
      setState(() => _changed = null);
      _snack(context.l10n.filesSendBackDone(opened.name));
      _load();
    } catch (e) {
      if (!mounted) return;
      _snack(
        context.l10n.filesSendBackFailed(
          opened.name,
          friendlyErrorMessage(e),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _load() {
    final client = ref.read(sessionProvider).client;
    if (client == null) return;
    // Must be a block body: an arrow body's implicit return would be the
    // Future the assignment evaluates to, and setState asserts its callback
    // returns void (it doesn't await one — this only reassigns the field
    // setState itself schedules a rebuild for; FutureBuilder does the wait).
    setState(() {
      _future = _files(client).get(_path);
    });
  }

  Future<void> _refresh() async {
    _load();
    try {
      await _future;
    } catch (_) {
      // The list shows the error.
    }
  }

  void _openFolder(FileEntry entry) {
    setState(() => _path = entry.path);
    _load();
  }

  void _goUp() {
    if (_path == '/') return;
    final segments = _segments..removeLast();
    setState(() => _path = segments.isEmpty ? '/' : '/${segments.join('/')}');
    _load();
  }

  List<String> get _segments => _path.split('/')..removeWhere((s) => s.isEmpty);

  // What others shared with me is in my files too (the server resolves
  // it), so one files API serves all.
  FilesApi _files(LvApiClient client) => FilesApi(client);

  String get _rootName => context.l10n.filesRoot;

  /// Downloads the file to the app's cache and hands it to the phone's own
  /// app for that type (gallery, PDF viewer, video player…).
  Future<void> _openFile(FileEntry entry) async {
    final client = ref.read(sessionProvider).client;
    if (client == null || _opening != null) return;
    setState(() => _opening = entry.name);
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/abrir');
      await dir.create(recursive: true);
      final file = File('${dir.path}/${entry.name}');
      // Streamed into a temporary name, the same two reasons as
      // PollingSyncEngine._download: a film held whole in memory (raw) gets
      // the app killed, and a download cut halfway must never be what is
      // handed to another app — or saved back over the good copy later.
      final partial = File('${file.path}.fbsync-part');
      final sink = partial.openWrite();
      try {
        await sink.addStream(await _files(client).rawStream(entry.path));
        await sink.close();
      } catch (_) {
        await sink.close().catchError((_) {});
        if (partial.existsSync()) await partial.delete();
        rethrow;
      }
      await partial.rename(file.path);
      final result = await OpenFilex.open(file.path);
      if (!mounted) return;
      if (result.type == ResultType.done) {
        // Watched from here on: whatever the other app saves lands in this
        // copy and nowhere else.
        _opened = OpenedFile.of(file, entry.path, entry.name);
      }
      if (result.type == ResultType.noAppToOpen) {
        _snack(context.l10n.filesNoAppToOpen(entry.name));
      } else if (result.type != ResultType.done) {
        _snack(context.l10n.filesCannotOpen(entry.name));
      }
    } catch (e) {
      if (mounted) {
        _snack(
          context.l10n.filesCannotDownload(entry.name, friendlyErrorMessage(e)),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final segments = _segments;
    final atRoot = segments.isEmpty;

    return PopScope(
      // Back goes up a folder; only at the top does it leave the app.
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goUp();
      },
      child: Scaffold(
        drawer: const AppDrawer(current: '/servidor'),
        appBar: FbSyncAppBar(
          // Na raiz o lugar do voltar é o do menu, como na web; dentro de
          // uma subpasta o voltar sobe um nível, que é o que importa ali.
          leading: atRoot
              ? const OpenDrawerButton()
              : BackToButton(onPressed: _goUp),
          title: atRoot ? _rootName : segments.last,
          subtitle: atRoot
              ? null
              : [_rootName, ...segments.take(segments.length - 1)].join(' › '),
        ),
        body: Column(
          children: [
            if (_opening != null)
              Semantics(
                liveRegion: true,
                label: context.l10n.filesOpening(_opening!),
                child: const LinearProgressIndicator(minHeight: 3),
              ),
            if (_changed != null)
              _SendBackBanner(
                name: _changed!.name,
                sending: _sending,
                onSend: () => _sendBack(_changed!),
                onDismiss: () => setState(() => _changed = null),
              ),
            Expanded(
              child: FutureBuilder<FileEntry>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return MessagePanel(
                      icon: Icons.cloud_off,
                      message: context.l10n.filesLoadFailed(
                        friendlyErrorMessage(snapshot.error!),
                      ),
                      action: OutlinedButton(
                        onPressed: _load,
                        child: Text(context.l10n.commonRetry),
                      ),
                    );
                  }
                  // Folders first, then files — each by name.
                  final entries = [...snapshot.data!.items]
                    ..sort((a, b) {
                      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
                      return a.name.toLowerCase().compareTo(
                        b.name.toLowerCase(),
                      );
                    });
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: entries.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 120),
                              MessagePanel(
                                icon: Icons.folder_open,
                                message: context.l10n.filesEmpty,
                              ),
                            ],
                          )
                        : ListView.separated(
                            itemCount: entries.length,
                            separatorBuilder: (context, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final entry = entries[index];
                              return ListTile(
                                minTileHeight: 56,
                                // Someone else's item shared with me: a
                                // folder or file like any other, with its
                                // own icon.
                                leading: Icon(
                                  entry.isShared
                                      ? (entry.isDir
                                            ? Icons.folder_shared
                                            : Icons.file_present_outlined)
                                      : entry.isDir
                                      ? Icons.folder
                                      : _iconFor(entry),
                                  color: entry.isDir
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                  semanticLabel: entry.isShared
                                      ? context.l10n.filesSharedBy(
                                          entry.sharedBy ?? '',
                                        )
                                      : null,
                                ),
                                title: Text(entry.name),
                                subtitle: Text(
                                  entry.isDir
                                      ? relativeTimePtBr(entry.modified)
                                      : '${formatFileSize(entry.size)} · '
                                            '${relativeTimePtBr(entry.modified)}',
                                ),
                                onTap: entry.isDir
                                    ? () => _openFolder(entry)
                                    : () => _openFile(entry),
                              );
                            },
                          ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _iconFor(FileEntry entry) => switch (entry.type) {
    'image' => Icons.image_outlined,
    'video' => Icons.movie_outlined,
    'audio' => Icons.music_note_outlined,
    'pdf' => Icons.picture_as_pdf_outlined,
    'text' || 'textImmutable' => Icons.description_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

/// "Você alterou X neste celular" — the offer to put that edit on the
/// server. Without it the edit stays in a cache Android may clear.
class _SendBackBanner extends StatelessWidget {
  const _SendBackBanner({
    required this.name,
    required this.sending,
    required this.onSend,
    required this.onDismiss,
  });

  final String name;
  final bool sending;
  final VoidCallback onSend;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.filesChangedHere(name),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.filesChangedHereHint,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: sending ? null : onSend,
                        child: Text(l10n.filesSendBack),
                      ),
                      const SizedBox(width: 8),
                      if (sending)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: l10n.commonNotNow,
              onPressed: sending ? null : onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}
