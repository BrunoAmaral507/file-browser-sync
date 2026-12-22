import 'dart:developer' as developer;
import 'dart:ui';

import 'package:lv_api_client/lv_api_client.dart';
import 'package:workmanager/workmanager.dart';

import '../l10n/l10n.dart';
import '../preferences/preferences_provider.dart';
import '../session/credential_store.dart';
import '../preferences/app_preferences.dart';
import 'pass_lock.dart';
import 'sync_coordinator.dart';
import 'sync_failure_notice.dart';
import 'sync_paths.dart';

const periodicSyncTaskName =
    'io.github.brunoamaral507.filebrowsersync.periodicSync';

/// Registers the periodic background sync task — call once after a
/// successful login (see SessionNotifier.login). Re-registering with the
/// same unique name just replaces the existing schedule, so this is safe
/// to call on every login, not just the first.
///
/// 15 minutes is Android's own enforced minimum for periodic WorkManager
/// tasks — asking for anything shorter is silently clamped up to it, and
/// actual firing can lag well past that under Doze/battery optimization,
/// same as every other app doing periodic background work on Android.
Future<void> schedulePeriodicSync() {
  return Workmanager().registerPeriodicTask(
    periodicSyncTaskName,
    periodicSyncTaskName,
    frequency: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
  );
}

Future<void> cancelPeriodicSync() {
  return Workmanager().cancelByUniqueName(periodicSyncTaskName);
}

/// Lê o idioma escolhido (ou o do sistema) e aplica nos textos sem
/// BuildContext — `appStrings` e o texto compartilhado do lv_api_client.
Future<void> _applySavedLocale() async {
  var saved = const AppPreferences();
  try {
    saved = await AppPreferencesStore(await appPreferencesFile()).load();
  } catch (_) {
    // Sem preferências legíveis: o padrão já é o idioma do sistema.
  }
  applyAppLocale(
    resolveAppLocale(saved.language, PlatformDispatcher.instance.locale),
  );
}

/// Entry point Android calls in a separate background isolate — has none
/// of the running app's state (no logged-in SessionState), so it rebuilds
/// just enough of it from what CredentialStore saved at login time.
@pragma('vm:entry-point')
void backgroundSyncCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // Este isolate não tem os providers do app: o idioma é lido do mesmo
    // preferences.json, senão a notificação de falha sairia sempre em
    // português para quem escolheu English.
    await _applySavedLocale();

    final credentials = await CredentialStore().load();
    if (credentials == null) {
      // Logged out since this was scheduled; nothing to do (and nothing to
      // log in with). Returning true means "done", not "retry".
      return true;
    }

    // The open app is at it: two at once would send the same file twice.
    final lock = await PassLock.tryAcquire();
    if (lock == null) return true;

    final client = LvApiClient(baseUrl: credentials.serverUrl);
    try {
      await AuthApi(client).login(credentials.username, credentials.password);

      final syncApi = SyncApi(client);
      final coordinator = SyncCoordinator(
        syncApi: syncApi,
        client: client,
        stateFilePath: await syncStateFilePath(),
        lockHeld: true,
        shouldYield: () => lock.yieldAsked,
      )..activity.reportToApp();

      final folders = await syncApi.listFolders(includeShared: true);
      final results = await coordinator.syncAll(folders);
      // A pass can finish and still have left files behind — a quota that
      // is full, a name the server refuses. Those are retried whole on
      // every pass, so the run of failures has to be counted (and named)
      // here too, not only when the whole pass throws.
      final reason = results.values
          .map((s) => s.failureReason ?? s.warning)
          .firstWhere(
            (r) => r != null,
            orElse: () => results.values.any((s) => s.offline && !s.yielded)
                ? appStrings.syncOffline
                : null,
          );
      await SyncFailureNotice().record(failed: reason != null, reason: reason);
      return true;
    } catch (e, stack) {
      // Transient (network, server briefly down) vs. permanent (a password
      // changed since login) look the same from here, so a single failure
      // says nothing: WorkManager retries on its own. What used to be
      // wrong is that a permanent one stayed quiet forever — the sync
      // could be stopped for days with `adb logcat` as its only trace.
      // Now a run of them puts a notification on the phone, once.
      await SyncFailureNotice().record(failed: true, reason: '$e');
      developer.log(
        'Background sync failed',
        name: 'fbsync.backgroundSync',
        error: e,
        stackTrace: stack,
      );
      return false;
    } finally {
      client.close();
      lock.release();
    }
  });
}
