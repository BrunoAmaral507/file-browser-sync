import 'dart:io';

/// Which backend the integration suites talk to.
///
/// 127.0.0.1, never "localhost": on Windows that name resolves to ::1 first
/// and Docker Desktop publishes IPv4 only, so the request hangs on the IPv6
/// attempt instead of failing (the note at the top of compose.yaml). These
/// suites carried "localhost" and could not run on this machine at all.
///
/// `FB_TEST_SERVER` points them at another instance — a server on the LAN or
/// a real deployment — which is how the Android engine gets exercised against
/// something other than the container next door.
final testServer =
    Platform.environment['FB_TEST_SERVER'] ?? 'http://127.0.0.1:8880';
