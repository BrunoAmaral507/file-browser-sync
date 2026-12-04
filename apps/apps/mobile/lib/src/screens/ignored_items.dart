import 'package:flutter/material.dart';
import 'package:lv_api_client/lv_api_client.dart';
import 'package:lv_ui/lv_ui.dart';

import '../l10n/l10n.dart';
import 'folders_shared.dart';

List<String> ignoredLines(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

/// The first line this phone cannot follow (see [IgnoreRules.parse]), or
/// null. Said while typing: once saved, it would stop the folder from
/// syncing here.
String? unreadableIgnoredLine(String text) {
  for (final line in ignoredLines(text)) {
    try {
      IgnoreRules.parse([line]);
    } on FormatException {
      return line;
    }
  }
  return null;
}

class IgnoredItemsField extends StatelessWidget {
  const IgnoredItemsField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.lines = 3,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final bad = unreadableIgnoredLine(controller.text);
    return TextField(
      controller: controller,
      minLines: lines,
      maxLines: lines,
      keyboardType: TextInputType.multiline,
      autocorrect: false,
      enableSuggestions: false,
      style: const TextStyle(fontFamily: LvTheme.monoFamily),
      decoration: InputDecoration(
        labelText: context.l10n.ignoredLabel,
        alignLabelWithHint: true,
        hintText: '*.tmp\nnode_modules',
        helperText: context.l10n.ignoredHelp,
        helperMaxLines: 20,
        errorText: bad == null ? null : context.l10n.ignoredBadLine(bad),
        errorMaxLines: 3,
      ),
      onChanged: (_) => onChanged(),
    );
  }
}

/// "Itens ignorados" of an existing folder; true when something was saved.
Future<bool> showIgnoredItems(
  BuildContext context,
  SyncApi api,
  LvSyncFolder folder,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _IgnoredItemsDialog(api: api, folder: folder),
    ) ??
    false;

class _IgnoredItemsDialog extends StatefulWidget {
  const _IgnoredItemsDialog({required this.api, required this.folder});

  final SyncApi api;
  final LvSyncFolder folder;

  @override
  State<_IgnoredItemsDialog> createState() => _IgnoredItemsDialogState();
}

class _IgnoredItemsDialogState extends State<_IgnoredItemsDialog> {
  final _controller = TextEditingController();

  /// Null until read. Saving over rules that could not be read would erase
  /// them, so without it there is nothing to save.
  List<String>? _before;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final lines = await widget.api.listIgnorePatterns(widget.folder.id);
      if (!mounted) return;
      setState(() {
        _before = lines;
        _controller.text = lines.join('\n');
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyErrorMessage(e));
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.setIgnorePatterns(
        widget.folder.id,
        ignoredLines(_controller.text),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final loaded = _before != null;
    return AlertDialog(
      title: Text('${l10n.ignoredTitle} · ${folderName(widget.folder)}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (loaded)
              Padding(
                // Room for the field's floating label.
                padding: const EdgeInsets.only(top: 8),
                child: IgnoredItemsField(
                  controller: _controller,
                  lines: 6,
                  onChanged: () => setState(() {}),
                ),
              )
            else if (_error == null)
              const Center(child: CircularProgressIndicator()),
            if (_error case final error?)
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        if (!loaded && _error != null)
          FilledButton(onPressed: _load, child: Text(l10n.commonRetry))
        else
          FilledButton(
            onPressed:
                !loaded ||
                    _saving ||
                    unreadableIgnoredLine(_controller.text) != null
                ? null
                : _save,
            child: Text(l10n.ignoredSave),
          ),
      ],
    );
  }
}
