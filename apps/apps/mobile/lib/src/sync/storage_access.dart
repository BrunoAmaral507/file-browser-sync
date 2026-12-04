import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../l10n/l10n.dart';

/// "Acesso a todos os arquivos" (MANAGE_EXTERNAL_STORAGE, Android 11+) —
/// what lets PollingSyncEngine read and write any phone folder as plain
/// files, media folders (DCIM/Camera, Pictures…) included. The folder
/// picker's own document permission is refused there, and without it a
/// folder lists only this app's own files (see PollingSyncEngine).
class StorageAccess {
  StorageAccess._();

  /// Through permission_handler — a registered plugin, so it also answers
  /// in WorkManager's background isolate (an app-only MethodChannel would
  /// not), which is where most passes run.
  static Future<bool> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return await Permission.manageExternalStorage.isGranted;
    } catch (_) {
      // Unknown: refuse rather than risk a pass on a partial listing.
      return false;
    }
  }

  static Future<void> openSettings() async {
    try {
      await Permission.manageExternalStorage.request();
    } catch (_) {
      await openAppSettings();
    }
  }

  /// Explains, opens the system screen, and waits for the person to come
  /// back; true when access is there in the end.
  static Future<bool> ensure(BuildContext context) async {
    if (await hasAllFilesAccess()) return true;
    if (!context.mounted) return false;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.folder_shared_outlined),
        title: Text(context.l10n.storageAccessTitle),
        content: Text(context.l10n.storageAccessMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.l10n.commonNotNow),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.l10n.storageAccessOpenSettings),
          ),
        ],
      ),
    );
    if (go != true) return false;
    await openSettings();
    return hasAllFilesAccess();
  }
}

/// A phone folder this app may not read or write (no "Acesso a todos os
/// arquivos"). Thrown by PollingSyncEngine; the screen offers the setting.
class StorageAccessDenied implements Exception {
  const StorageAccessDenied(this.path);

  final String path;

  @override
  String toString() => appStrings.storageAccessDenied;
}
