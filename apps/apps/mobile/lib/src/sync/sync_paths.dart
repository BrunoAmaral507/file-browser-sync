import 'package:path_provider/path_provider.dart';

/// Where SyncCoordinator persists its local-folder mapping — shared by the
/// foreground app and the background sync isolate (background_sync.dart),
/// which must resolve to the exact same file since they're really the same
/// on-device sync state seen from two different entry points.
Future<String> syncStateFilePath() async {
  final appSupportDir = await getApplicationSupportDirectory();
  return '${appSupportDir.path}/sync_state.json';
}
