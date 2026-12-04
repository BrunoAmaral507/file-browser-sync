import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lv_api_client/lv_api_client.dart';

import '../l10n/l10n.dart';
import '../widgets/dialog_title.dart';
import '../widgets/pick_directory.dart';

class AdoptFolderResult {
  AdoptFolderResult({required this.localPath, required this.onDemand});

  final String localPath;

  /// "Arquivos virtuais": what is not opened shows as placeholders.
  final bool onDemand;
}

/// Where a folder that already exists in the account goes on THIS computer.
///
/// Taking a folder over used to open the native directory picker and
/// nothing else: there was no way to see what had been chosen before it
/// happened, no choice between local and virtual files (so a 300 GB folder
/// started downloading whole), and — reported on Linux, where the picker
/// never appeared — a null from the picker simply returned, leaving the
/// click with no visible effect at all.
///
/// So the path lives in a field on this dialog. The picker fills it in;
/// typing it also works, which is the way out when the picker cannot open
/// (file_picker needs zenity/kdialog on Linux and says nothing when they
/// are missing).
///
/// Nothing about the folder itself is editable here: path, name and mode
/// belong to the server and to whoever created it.
class AdoptFolderDialog extends StatefulWidget {
  const AdoptFolderDialog({
    super.key,
    required this.client,
    required this.folder,
  });

  final LvApiClient client;
  final LvSyncFolder folder;

  @override
  State<AdoptFolderDialog> createState() => _AdoptFolderDialogState();
}

class _AdoptFolderDialogState extends State<AdoptFolderDialog> {
  final _localController = TextEditingController();
  ({int bytes, int files, bool partial})? _serverSize;
  bool _onDemand = false;

  @override
  void initState() {
    super.initState();
    _localController.addListener(() => setState(() {}));
    _loadSize();
  }

  @override
  void dispose() {
    _localController.dispose();
    super.dispose();
  }

  String get _name =>
      widget.folder.label.isEmpty ? widget.folder.path : widget.folder.label;

  /// Virtual files only make sense when this computer may hold back what it
  /// has not opened — a folder it only receives from is the whole point of
  /// having it here, and read-only shares are not ours to keep partial.
  bool get _offerOnDemand =>
      widget.folder.mode != LvSyncMode.receiveOnly && widget.folder.canEdit;

  String get _localPath => _localController.text.trim();

  bool get _localExists =>
      _localPath.isNotEmpty && Directory(_localPath).existsSync();

  Future<void> _loadSize() async {
    try {
      final size = await FilesApi(widget.client).size('/${widget.folder.path}');
      if (mounted) setState(() => _serverSize = size);
    } catch (_) {
      // Only a hint; the dialog works without it.
    }
  }

  String? get _sizeText {
    final size = _serverSize;
    if (size == null) return null;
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

  Future<void> _pickLocal() async {
    final dir = await pickDirectory(
      context,
      context.l10n.otherDevicesPickFolder(_name),
    );
    // Null is a cancel AND a picker that could not open — indistinguishable
    // here, which is why the field below stays typeable either way.
    if (dir == null || !mounted) return;
    _localController.text = dir;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final sectionTitle = theme.textTheme.titleSmall;

    return AlertDialog(
      title: DialogIconTitle(
        icon: widget.folder.isShared
            ? Icons.folder_shared_outlined
            : Icons.cloud_download_outlined,
        text: l10n.otherDevicesAdoptTitle(_name),
        color: colorScheme.primary,
      ),
      content: SizedBox(
        width: 536,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  widget.folder.path,
                  widget.folder.mode.deviceLabel,
                  if (widget.folder.isShared)
                    widget.folder.canEdit
                        ? l10n.syncFoldersCanEditFrom(
                            widget.folder.ownerName ?? '',
                          )
                        : l10n.syncFoldersReadOnlyFrom(
                            widget.folder.ownerName ?? '',
                          ),
                ].join(' · '),
                style: muted,
              ),
              const SizedBox(height: 4),
              Text(
                widget.folder.mode.deviceHelp(l10n.newFolderThisDevice),
                style: muted,
              ),
              const SizedBox(height: 20),
              Text(l10n.newFolderOnThisComputer, style: sectionTitle),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickLocal,
                    icon: const Icon(Icons.folder_open),
                    label: Text(
                      _localPath.isEmpty
                          ? l10n.newFolderChooseLocal
                          : l10n.newFolderChangeLocal,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _localController,
                      decoration: InputDecoration(
                        isDense: true,
                        border: const OutlineInputBorder(),
                        hintText: l10n.otherDevicesAdoptLocalHint,
                        errorText: _localPath.isEmpty || _localExists
                            ? null
                            : l10n.otherDevicesAdoptLocalMissing,
                      ),
                    ),
                  ),
                ],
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
              ],
              if (_sizeText != null) ...[
                const SizedBox(height: 6),
                Text(_sizeText!, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 2),
              ],
              if (_offerOnDemand)
                Text(
                  _onDemand
                      ? l10n.newFolderVirtualHelp
                      : l10n.newFolderLocalHelp,
                  style: muted,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: !_localExists
              ? null
              : () => Navigator.of(context).pop(
                  AdoptFolderResult(
                    localPath: _localPath,
                    onDemand: _offerOnDemand && _onDemand,
                  ),
                ),
          child: Text(l10n.otherDevicesAdoptSubmit),
        ),
      ],
    );
  }
}
