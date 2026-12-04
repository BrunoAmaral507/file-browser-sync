import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// The system folder picker, or a typed path when there is none.
///
/// On Linux `file_picker` asks the desktop portal (xdg-desktop-portal) for the
/// dialog. Where it is not running — lighter desktops, WSL — the call throws,
/// and the button used to do nothing at all (seen on Ubuntu 24.04 under WSL,
/// 2026-12-02). Null is still a plain cancel.
Future<String?> pickDirectory(BuildContext context, String title) async {
  try {
    return await FilePicker.getDirectoryPath(dialogTitle: title);
  } catch (_) {
    if (!context.mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (_) => _TypedDirectoryDialog(title: title),
    );
  }
}

class _TypedDirectoryDialog extends StatefulWidget {
  const _TypedDirectoryDialog({required this.title});

  final String title;

  @override
  State<_TypedDirectoryDialog> createState() => _TypedDirectoryDialogState();
}

class _TypedDirectoryDialogState extends State<_TypedDirectoryDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _path => _controller.text.trim();
  bool get _exists => _path.isNotEmpty && Directory(_path).existsSync();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.pickFolderUnavailable),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (_exists) Navigator.of(context).pop(_path);
            },
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: l10n.otherDevicesAdoptLocalHint,
              errorText: _path.isEmpty || _exists
                  ? null
                  : l10n.otherDevicesAdoptLocalMissing,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _exists ? () => Navigator.of(context).pop(_path) : null,
          child: Text(l10n.pickFolderUse),
        ),
      ],
    );
  }
}
