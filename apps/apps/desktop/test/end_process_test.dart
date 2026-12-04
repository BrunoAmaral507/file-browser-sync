import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/desktop/background_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> steps;

  setUp(() {
    steps = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('fbsync/window'), (
          call,
        ) async {
          steps.add(call.method);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('fbsync/window'), null);
  });

  test(
    'lets go of the instance only after the local Syncthing stopped',
    () async {
      await endProcess(
        () async => steps.add('stopSync'),
        exitProcess: (code) => steps.add('exit $code'),
      );

      // A launch while quitting is reopened at releaseInstance — never while
      // this instance's Syncthing still runs on the same folders.
      expect(steps, ['beginQuit', 'stopSync', 'releaseInstance', 'exit 0']);
    },
  );

  test(
    'still exits when stopping fails (the window is already gone)',
    () async {
      await expectLater(
        endProcess(
          () async => throw StateError('falhou'),
          exitProcess: (code) => steps.add('exit $code'),
        ),
        throwsStateError,
      );

      expect(steps, ['beginQuit', 'releaseInstance', 'exit 0']);
    },
  );

  // The Windows update starts the installer inside this callback, and
  // Process.start only asks the system for the process. Calling the callback
  // without awaiting it meant exit() killed the app before Windows had
  // created the installer: the app closed, nothing was installed, and the
  // next start was on the same version. Measured before the fix: 0 of 5
  // detached spawns survived the exit, 5 of 5 after it.
  test('waits for the exit callback to finish (the Windows update)', () async {
    var installerStarted = false;
    await endProcess(
      () async {},
      exitProcess: (code) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        installerStarted = true;
      },
    );

    expect(
      installerStarted,
      isTrue,
      reason: 'o app sairia antes de o instalador existir',
    );
  });

  test('frees the tray icon before exiting, even if stopping fails', () async {
    disposeTray = () => steps.add('disposeTray');
    addTearDown(() => disposeTray = null);
    await expectLater(
      endProcess(
        () async => throw StateError('falhou'),
        exitProcess: (code) => steps.add('exit $code'),
      ),
      throwsStateError,
    );

    expect(steps, ['beginQuit', 'disposeTray', 'releaseInstance', 'exit 0']);
  });

  test('works with no session (nothing to stop)', () async {
    await endProcess(
      () => null,
      exitProcess: (code) => steps.add('exit $code'),
    );

    expect(steps, ['beginQuit', 'releaseInstance', 'exit 0']);
  });
}
