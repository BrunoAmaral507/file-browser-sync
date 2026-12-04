import 'dart:io';

/// Which backend the integration suites talk to.
///
/// The default is the local test container. `FB_TEST_SERVER` points the same
/// suites at another instance — a server on the LAN, or a real deployment
/// behind a reverse proxy, where the address devices dial for sync is not the
/// host of the API (see settings.Server.SyncAddress). That second case is
/// worth running: it is the one that used to fail silently.
///
/// 127.0.0.1, never "localhost": see the note at the top of compose.yaml.
final testServer =
    Platform.environment['FB_TEST_SERVER'] ?? 'http://127.0.0.1:8880';
