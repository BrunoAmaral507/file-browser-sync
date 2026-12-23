import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_ui/lv_ui.dart';

import '../l10n/l10n.dart';
import '../widgets/dialog_title.dart';
import '../widgets/pick_directory.dart';

class NewFolderFormResult {
  NewFolderFormResult({
    required this.localPath,
    required this.label,
    required this.serverPath,
    required this.mode,
    required this.ignorePatterns,
    this.onDemand = false,
  });

  final String localPath;
  final String label;
  final String serverPath;
  final LvSyncMode mode;
  final List<String> ignorePatterns;

  /// "Arquivos virtuais": what is not opened shows as placeholders.
  final bool onDemand;
}

/// Server paths are scope-relative without slashes ("teste/scripts").
String _normalize(String path) =>
    path.trim().replaceAll(RegExp(r'^/+|/+$'), '');

String _basename(String path) {
  final parts = path.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? '' : parts.last;
}

/// True when [path] is, contains, or sits inside an already-synced folder —
/// the server refuses nested sync folders, so say it before "Criar".
bool _overlapsSynced(String path, Set<String> synced) => synced.any(
  (s) => path == s || path.startsWith('$s/') || s.startsWith('$path/'),
);

/// Overlaps only because a synced folder sits *inside* [path] ("Jogos/Online"
/// holding "Jogos/Online/Hytale"): a new subfolder of it is still fine — say
/// that, instead of a refusal that reads as a dead end.
bool _holdsSynced(String path, Set<String> synced) =>
    !synced.any((s) => path == s || path.startsWith('$s/')) &&
    synced.any((s) => s.startsWith('$path/'));

enum _ServerPathState {
  empty,
  checking,
  exists,
  willCreate,
  isFile,
  synced,
  holdsSynced,
}

/// Both ends of a new synced folder on one screen. It used to open the
/// native folder picker first, with no explanation, and then ask for the
/// server side as free text — a typo silently created another folder on
/// the server. Now: "Neste computador" (native picker), "No servidor"
/// (browse the real folders, or type and see whether it exists or will be
/// created), the name defaulting to the local folder's, and ignore
/// patterns tucked under "Opções avançadas".
class NewFolderDialog extends StatefulWidget {
  const NewFolderDialog({
    super.key,
    required this.client,
    required this.syncedServerPaths,
  });

  final LvApiClient client;

  /// Normalized server paths of the folders already synced.
  final Set<String> syncedServerPaths;

  @override
  State<NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<NewFolderDialog> {
  final _labelController = TextEditingController();
  // The server side as "Salvar como": where the folder sits (picked) and
  // its name (typed). One "Pasta no servidor" path read as "the folder this
  // one goes into" — people picked Jogos/Online for F:\PZServer.
  String _serverParent = '';
  final _serverNameController = TextEditingController();
  final _ignorePatternsController = TextEditingController();

  /// The form's scroll — opening "Opções avançadas" scrolls to it, or on a
  /// short window the field opened below the visible area.
  final _scrollController = ScrollController();
  LvSyncMode _mode = LvSyncMode.bidirectional;
  bool _onDemand = false;

  /// What the chosen server folder holds — to weigh "Tudo" against "Só o
  /// que eu abrir". Null while unknown (new folder, still counting).
  ({int bytes, int files, bool partial})? _serverSize;

  /// Only where this computer receives files: a backup of it (the server
  /// only receives) downloads nothing anyway.
  bool get _offerOnDemand => _mode != LvSyncMode.receiveOnly;
  String? _localPath;
  bool _labelEdited = false;
  bool _advancedOpen = false;
  _ServerPathState _serverState = _ServerPathState.empty;
  Timer? _checkDebounce;
  int _checkSeq = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    _checkDebounce?.cancel();
    _labelController.dispose();
    _serverNameController.dispose();
    _ignorePatternsController.dispose();
    super.dispose();
  }

  Future<void> _pickLocal() async {
    final dir = await pickDirectory(
      context,
      context.l10n.newFolderPickLocalTitle,
    );
    if (dir == null || !mounted) return;
    final name = _basename(dir);
    setState(() {
      _localPath = dir;
      if (!_labelEdited) _labelController.text = name;
    });
    if (_serverNameController.text.trim().isEmpty && name.isNotEmpty) {
      _serverNameController.text = name;
      _scheduleCheck(immediate: true);
    }
  }

  String get _serverPath {
    final name = _normalize(_serverNameController.text);
    if (name.isEmpty) return '';
    return _serverParent.isEmpty ? name : '$_serverParent/$name';
  }

  void _scheduleCheck({bool immediate = false}) {
    _checkDebounce?.cancel();
    final path = _serverPath;
    if (path.isEmpty) {
      setState(() => _serverState = _ServerPathState.empty);
      return;
    }
    if (_overlapsSynced(path, widget.syncedServerPaths)) {
      setState(
        () => _serverState = _holdsSynced(path, widget.syncedServerPaths)
            ? _ServerPathState.holdsSynced
            : _ServerPathState.synced,
      );
      return;
    }
    setState(() => _serverState = _ServerPathState.checking);
    _checkDebounce = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 400),
      () => _check(path),
    );
  }

  Future<void> _check(String path) async {
    final seq = ++_checkSeq;
    _ServerPathState result;
    try {
      final entry = await FilesApi(widget.client).get('/$path');
      result = entry.isDir ? _ServerPathState.exists : _ServerPathState.isFile;
      if (result == _ServerPathState.exists) _loadSize(path, seq);
    } on LvApiException catch (e) {
      result = e.statusCode == 404
          ? _ServerPathState.willCreate
          : _ServerPathState.empty;
    } catch (_) {
      result = _ServerPathState.empty;
    }
    if (!mounted || seq != _checkSeq) return;
    setState(() {
      _serverState = result;
      if (result != _ServerPathState.exists) _serverSize = null;
    });
  }

  Future<void> _loadSize(String path, int seq) async {
    setState(() => _serverSize = null);
    try {
      final size = await FilesApi(widget.client).size('/$path');
      if (mounted && seq == _checkSeq) setState(() => _serverSize = size);
    } catch (_) {
      // Only a hint.
    }
  }

  /// "12,3 GB em 1.234 arquivos" for the choice below.
  String? get _sizeText {
    final size = _serverSize;
    if (_serverState != _ServerPathState.exists || size == null) return null;
    return size.partial
        ? context.l10n.newFolderServerSizePartial(
            formatFileSize(size.bytes),
            size.files,
          )
        : context.l10n.newFolderServerSize(
            formatFileSize(size.bytes),
            size.files,
          );
  }

  Future<void> _browseServer() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => ServerFolderPicker(
        client: widget.client,
        syncedServerPaths: widget.syncedServerPaths,
        initialPath: _serverParent,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _serverParent = picked);
      _scheduleCheck(immediate: true);
    }
  }

  bool get _canCreate =>
      _localPath != null &&
      (_serverState == _ServerPathState.exists ||
          _serverState == _ServerPathState.willCreate);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final sectionTitle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
    );

    final l10n = context.l10n;
    final (serverHint, serverHintIsError) = switch (_serverState) {
      _ServerPathState.empty => (l10n.newFolderHintEmpty, false),
      _ServerPathState.checking => (l10n.newFolderHintChecking, false),
      _ServerPathState.exists => (l10n.newFolderHintExists, false),
      _ServerPathState.willCreate => (l10n.newFolderHintWillCreate, false),
      _ServerPathState.isFile => (l10n.newFolderHintIsFile, true),
      _ServerPathState.synced => (l10n.newFolderHintSynced, true),
      _ServerPathState.holdsSynced => (l10n.newFolderHintHoldsSynced, true),
    };

    return AlertDialog(
      title: DialogIconTitle(
        icon: Icons.create_new_folder_outlined,
        text: l10n.shellSyncFolder,
        color: colorScheme.primary,
      ),
      content: SizedBox(
        width: 536,
        // Always-visible thumb: on a short screen it is the only sign that
        // more options sit below the fold (desktop hides it until hover).
        child: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _scrollController,
            // A gutter for the scrollbar, which otherwise sits on top of the
            // fields' right corners once "Opções avançadas" makes it scroll.
            padding: const EdgeInsets.only(right: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.newFolderIntro, style: muted),
                const SizedBox(height: 20),
                Text(l10n.newFolderOnThisComputer, style: sectionTitle),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickLocal,
                      icon: const Icon(Icons.folder_open),
                      label: Text(
                        _localPath == null
                            ? l10n.newFolderChooseLocal
                            : l10n.newFolderChangeLocal,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _localPath ?? l10n.newFolderNoLocal,
                        overflow: TextOverflow.ellipsis,
                        style: _localPath == null
                            ? muted
                            : theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(l10n.newFolderOnServer, style: sectionTitle),
                const SizedBox(height: 8),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: _browseServer,
                      icon: const Icon(Icons.dns_outlined),
                      label: Text(l10n.newFolderBrowse),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.newFolderServerIn(
                          _serverParent.isEmpty
                              ? l10n.newFolderServerRoot
                              : _serverParent,
                        ),
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _serverNameController,
                  decoration: InputDecoration(
                    labelText: l10n.newFolderServerFolder,
                    hintText: l10n.newFolderServerFolderHint,
                  ),
                  onChanged: (_) => _scheduleCheck(),
                ),
                const SizedBox(height: 6),
                if (_serverPath.isNotEmpty) ...[
                  Text(
                    '/$_serverPath',
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  serverHint,
                  style: muted?.copyWith(
                    color: serverHintIsError ? colorScheme.error : null,
                  ),
                ),
                if (_offerOnDemand) ...[
                  const SizedBox(height: 20),
                  Text(l10n.newFolderFilesHere, style: sectionTitle),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(
                        value: false,
                        icon: const Icon(Icons.computer),
                        label: Text(l10n.newFolderLocalFiles),
                      ),
                      ButtonSegment(
                        value: true,
                        icon: const Icon(Icons.cloud_outlined),
                        label: Text(l10n.newFolderVirtualFiles),
                      ),
                    ],
                    selected: {_onDemand},
                    onSelectionChanged: (v) =>
                        setState(() => _onDemand = v.first),
                  ),
                  const SizedBox(height: 6),
                  if (_sizeText != null) ...[
                    Text(_sizeText!, style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 2),
                  ],
                  Text(
                    _onDemand
                        ? l10n.newFolderVirtualHelp
                        : l10n.newFolderLocalHelp,
                    style: muted,
                  ),
                ],
                const SizedBox(height: 8),
                // Not an ExpansionTile: it reveals its body from the middle
                // out, so the options showed up before their area had
                // opened. This one grows from the top.
                Semantics(
                  button: true,
                  expanded: _advancedOpen,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () {
                      setState(() => _advancedOpen = !_advancedOpen);
                      if (!_advancedOpen) return;
                      // After the expand animation (200 ms) and the frame
                      // that lays out its final height — scrolling any sooner
                      // stopped short of the help text. The section is the
                      // form's last, so the end shows field and help.
                      Future.delayed(const Duration(milliseconds: 260), () {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted || !_scrollController.hasClients) return;
                          _scrollController.animateTo(
                            _scrollController.position.maxScrollExtent,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOut,
                          );
                        });
                        WidgetsBinding.instance.scheduleFrame();
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.newFolderAdvanced,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                          AnimatedRotation(
                            turns: _advancedOpen ? 0.5 : 0,
                            duration: const Duration(milliseconds: 200),
                            child: Icon(
                              Icons.expand_more,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeInOut,
                  alignment: Alignment.topCenter,
                  child: !_advancedOpen
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          // Top room for the field's floating label.
                          padding: const EdgeInsets.only(top: 8, bottom: 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // "Enviar e receber" fits almost everyone: the choice
                              // moved here so "Opções avançadas" shows without
                              // scrolling at the window's 1000 × 800.
                              DropdownButtonFormField<LvSyncMode>(
                                initialValue: _mode,
                                decoration: InputDecoration(
                                  labelText: l10n.newFolderMode,
                                ),
                                items: [
                                  for (final mode in const [
                                    LvSyncMode.bidirectional,
                                    LvSyncMode.receiveOnly,
                                    LvSyncMode.sendOnly,
                                  ])
                                    DropdownMenuItem(
                                      value: mode,
                                      child: Text(mode.deviceLabel),
                                    ),
                                ],
                                onChanged: (value) =>
                                    setState(() => _mode = value!),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _mode.deviceHelp(l10n.newFolderThisDevice),
                                style: muted,
                              ),
                              const SizedBox(height: 16),
                              // Filled in from the server folder's name; only worth
                              // changing for whoever wants another label in the list
                              // — it used to be asked right after the server path.
                              TextField(
                                controller: _labelController,
                                decoration: InputDecoration(
                                  labelText: l10n.newFolderLabel,
                                  helperText: l10n.newFolderLabelHelp,
                                  // Two lines: on one the end was cut ("…o mesmo nome
                                  // da ...").
                                  helperMaxLines: 2,
                                ),
                                onChanged: (_) => _labelEdited = true,
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: _ignorePatternsController,
                                maxLines: 3,
                                style: const TextStyle(
                                  fontFamily: LvTheme.monoFamily,
                                ),
                                decoration: InputDecoration(
                                  labelText: l10n.newFolderIgnored,
                                  hintText: '*.tmp\nnode_modules',
                                  // Same examples as the folder's own ⋮ → Itens
                                  // ignorados dialog: the box was blank otherwise.
                                  helperText: l10n.newFolderIgnoredHelp,
                                  helperMaxLines: 4,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        // A disabled button that never says why is a dead end.
        if (!_canCreate)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              _localPath == null
                  ? l10n.newFolderMissingLocal
                  : l10n.newFolderMissingServer,
              style: muted,
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: !_canCreate
              ? null
              : () {
                  final serverPath = _serverPath;
                  final label = _labelController.text.trim();
                  Navigator.of(context).pop(
                    NewFolderFormResult(
                      localPath: _localPath!,
                      label: label.isEmpty ? _basename(serverPath) : label,
                      serverPath: serverPath,
                      mode: _mode,
                      onDemand: _offerOnDemand && _onDemand,
                      ignorePatterns: _ignorePatternsController.text
                          .split('\n')
                          .map((line) => line.trim())
                          .where((line) => line.isNotEmpty)
                          .toList(),
                    ),
                  );
                },
          child: Text(l10n.newFolderSubmit),
        ),
      ],
    );
  }
}

/// Browses the user's folders on the server (directories only), marks the
/// ones already synced, and can create a new folder in place. Pops the
/// chosen scope-relative path.
class ServerFolderPicker extends StatefulWidget {
  const ServerFolderPicker({
    super.key,
    required this.client,
    required this.syncedServerPaths,
    this.initialPath = '',
  });

  final LvApiClient client;
  final Set<String> syncedServerPaths;
  final String initialPath;

  @override
  State<ServerFolderPicker> createState() => _ServerFolderPickerState();
}

class _ServerFolderPickerState extends State<ServerFolderPicker> {
  String _path = '';
  Future<List<FileEntry>>? _future;
  final _newNameController = TextEditingController();
  bool _creating = false;
  String? _createError;

  @override
  void initState() {
    super.initState();
    _open(widget.initialPath);
  }

  @override
  void dispose() {
    _newNameController.dispose();
    super.dispose();
  }

  void _open(String path) {
    setState(() {
      _path = path;
      _creating = false;
      _createError = null;
      _future = FilesApi(widget.client)
          .get(path.isEmpty ? '/' : '/$path/')
          .then(
            (entry) =>
                entry.items
                    .where((e) => e.isDir && !e.name.startsWith('.'))
                    .toList()
                  ..sort(
                    (a, b) =>
                        a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                  ),
          );
    });
  }

  String _child(String name) => _path.isEmpty ? name : '$_path/$name';

  Future<void> _createHere() async {
    final name = _newNameController.text.trim();
    if (name.isEmpty || name.contains('/')) {
      setState(
        () => _createError = name.isEmpty
            ? context.l10n.newFolderNameEmpty
            : context.l10n.newFolderNameSlash,
      );
      return;
    }
    try {
      await FilesApi(widget.client).createDirectory('/${_child(name)}');
      _newNameController.clear();
      _open(_child(name));
    } catch (e) {
      setState(() => _createError = friendlyErrorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final segments = _path.isEmpty ? <String>[] : _path.split('/');
    // A place for the new folder: anywhere but inside a synced one (a
    // folder merely holding synced ones is fine — the new one sits beside).
    final currentSynced =
        _path.isNotEmpty &&
        widget.syncedServerPaths.any(
          (s) => _path == s || _path.startsWith('$s/'),
        );
    final l10n = context.l10n;

    return AlertDialog(
      title: DialogIconTitle(
        icon: Icons.dns_outlined,
        text: l10n.newFolderServerLocation,
        color: colorScheme.primary,
      ),
      content: SizedBox(
        width: 480,
        height: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: () => _open(''),
                  child: Text(l10n.pickerHome),
                ),
                for (var i = 0; i < segments.length; i++) ...[
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  TextButton(
                    onPressed: () =>
                        _open(segments.sublist(0, i + 1).join('/')),
                    child: Text(segments[i]),
                  ),
                ],
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder<List<FileEntry>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(
                        friendlyErrorMessage(snapshot.error!),
                        textAlign: TextAlign.center,
                      ),
                    );
                  }
                  final dirs = snapshot.data ?? const [];
                  if (dirs.isEmpty) {
                    return Center(
                      child: Text(
                        l10n.pickerEmpty,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: dirs.length,
                    itemBuilder: (context, index) {
                      final dir = dirs[index];
                      final path = _child(dir.name);
                      final synced = widget.syncedServerPaths.contains(path);
                      return ListTile(
                        dense: true,
                        // Someone else's folder shared with me: a folder
                        // like any other, with its own icon.
                        leading: Tooltip(
                          message: dir.isShared
                              ? (dir.sharedCanEdit
                                    ? l10n.pickerSharedCanEdit(
                                        dir.sharedBy ?? '',
                                      )
                                    : l10n.pickerSharedCanView(
                                        dir.sharedBy ?? '',
                                      ))
                              : '',
                          child: Icon(
                            synced
                                ? Icons.sync
                                : dir.isShared
                                ? Icons.folder_shared
                                : Icons.folder,
                            color: colorScheme.primary,
                          ),
                        ),
                        title: Text(dir.name),
                        subtitle: synced
                            ? Text(l10n.pickerAlreadySynced)
                            : null,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(path),
                      );
                    },
                  );
                },
              ),
            ),
            const Divider(height: 1),
            const SizedBox(height: 8),
            if (_creating)
              Row(
                // An error grows the field downwards; the button stays put.
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newNameController,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: l10n.pickerNewFolderName,
                        errorText: _createError,
                      ),
                      onSubmitted: (_) => _createHere(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _createHere,
                    child: Text(l10n.pickerCreate),
                  ),
                ],
              )
            else
              TextButton.icon(
                onPressed: () => setState(() => _creating = true),
                icon: const Icon(Icons.create_new_folder_outlined),
                label: Text(l10n.pickerNewFolderHere),
              ),
            if (currentSynced)
              Text(
                l10n.pickerThisSynced,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: currentSynced
              ? null
              : () => Navigator.of(context).pop(_path),
          child: Text(
            _path.isEmpty ? l10n.pickerUseThis : l10n.pickerUse(segments.last),
          ),
        ),
      ],
    );
  }
}
