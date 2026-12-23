import 'package:flutter/material.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../widgets/fbsync_app_bar.dart';
import '../widgets/message_panel.dart';

/// A folder on the server, without outer slashes ("Fotos/Viagem"), and
/// whether it is still to be created.
typedef ServerFolderChoice = ({String path, bool isNew});

String normalizeServerPath(String path) =>
    path.trim().replaceAll(RegExp(r'^/+|/+$'), '');

/// Browse the server and use a folder there, or name a new one. Typed by
/// hand, a typo quietly made another folder on the server.
class ServerFolderPicker extends StatefulWidget {
  const ServerFolderPicker({
    super.key,
    required this.files,
    required this.synced,
    required this.suggestedName,
  });

  final FilesApi files;

  /// Folders already synced, normalized: the server refuses one inside or
  /// around another.
  final Set<String> synced;

  /// The phone folder's own name, offered for a new one.
  final String suggestedName;

  @override
  State<ServerFolderPicker> createState() => _ServerFolderPickerState();
}

class _ServerFolderPickerState extends State<ServerFolderPicker> {
  String _path = '';
  late Future<List<FileEntry>> _future = _list();

  Future<List<FileEntry>> _list() async =>
      (await widget.files.get(_path.isEmpty ? '/' : '/$_path/')).items;

  void _open(String path) => setState(() {
    _path = path;
    _future = _list();
  });

  void _goUp() => _open(
    _path.contains('/') ? _path.substring(0, _path.lastIndexOf('/')) : '',
  );

  String _child(String name) => _path.isEmpty ? name : '$_path/$name';

  bool _isOrInsideSynced(String path) =>
      widget.synced.any((s) => path == s || path.startsWith('$s/'));

  bool _holdsSynced(String path) =>
      widget.synced.any((s) => s.startsWith('$path/'));

  Future<void> _newFolder(List<FileEntry> here) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _NameDialog(
        initial: widget.suggestedName,
        problem: (name) {
          final l10n = context.l10n;
          if (name.contains('/') || name.startsWith('.')) {
            return l10n.pickNameInvalid;
          }
          if (here.any((e) => e.name == name)) return l10n.pickNameTaken;
          return null;
        },
      ),
    );
    if (name == null || !mounted) return;
    Navigator.of(context).pop((path: _child(name), isNew: true));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final segments = _path.isEmpty ? <String>[] : _path.split('/');
    final inside = _isOrInsideSynced(_path);
    final holds = segments.isNotEmpty && _holdsSynced(_path);
    return PopScope(
      canPop: segments.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goUp();
      },
      child: Scaffold(
        appBar: FbSyncAppBar(
          leading: BackToButton(
            onPressed: segments.isEmpty
                ? () => Navigator.of(context).pop()
                : _goUp,
          ),
          title: segments.isEmpty ? l10n.pickTitle : segments.last,
          subtitle: [
            l10n.filesRoot,
            ...segments.take(segments.isEmpty ? 0 : segments.length - 1),
          ].join(' › '),
          actions: [
            // Back goes up a level, so leaving needs its own button.
            if (segments.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: l10n.commonCancel,
                onPressed: () => Navigator.of(context).pop(),
              ),
          ],
        ),
        body: FutureBuilder<List<FileEntry>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return MessagePanel(
                icon: Icons.cloud_off,
                message: l10n.filesLoadFailed(
                  friendlyErrorMessage(snapshot.error!),
                ),
                action: OutlinedButton(
                  onPressed: () => _open(_path),
                  child: Text(l10n.commonRetry),
                ),
              );
            }
            final here = snapshot.data!;
            final dirs =
                here.where((e) => e.isDir && !e.name.startsWith('.')).toList()
                  ..sort(
                    (a, b) =>
                        a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                  );
            return Column(
              children: [
                Expanded(
                  child: dirs.isEmpty
                      ? MessagePanel(
                          icon: Icons.folder_open,
                          message: l10n.pickEmpty,
                        )
                      : ListView.separated(
                          itemCount: dirs.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final dir = dirs[index];
                            final synced = widget.synced.contains(
                              _child(dir.name),
                            );
                            return ListTile(
                              minTileHeight: 56,
                              leading: Icon(
                                dir.isShared
                                    ? Icons.folder_shared
                                    : Icons.folder,
                                color: colorScheme.primary,
                                semanticLabel: dir.isShared
                                    ? l10n.filesSharedBy(dir.sharedBy ?? '')
                                    : null,
                              ),
                              title: Text(dir.name),
                              subtitle: synced
                                  ? Text(l10n.pickAlreadySynced)
                                  : null,
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _open(_child(dir.name)),
                            );
                          },
                        ),
                ),
                const Divider(height: 1),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (inside || holds) ...[
                          Text(
                            inside
                                ? l10n.pickInsideSynced
                                : l10n.pickHoldsSynced,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        OutlinedButton.icon(
                          onPressed: inside ? null : () => _newFolder(here),
                          icon: const Icon(Icons.create_new_folder_outlined),
                          label: Text(l10n.pickNewFolder),
                        ),
                        if (segments.isNotEmpty)
                          FilledButton(
                            onPressed: inside || holds
                                ? null
                                : () =>
                                      Navigator.of(context)
                                          .pop((path: _path, isNew: false)),
                            child: Text(
                              l10n.pickUse(segments.last),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial, required this.problem});

  final String initial;
  final String? Function(String name) problem;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _controller.text.trim();
    final problem = name.isEmpty ? null : widget.problem(name);
    final ok = name.isNotEmpty && problem == null;
    return AlertDialog(
      title: Text(context.l10n.pickNewFolder),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: context.l10n.syncNameLabel,
          errorText: problem,
          errorMaxLines: 3,
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          if (ok) Navigator.of(context).pop(name);
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          onPressed: ok ? () => Navigator.of(context).pop(name) : null,
          child: Text(context.l10n.pickUseName),
        ),
      ],
    );
  }
}
