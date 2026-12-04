import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/notifications/desktop_notifier.dart';
import 'package:fbsync_desktop/src/notifications/notification_backend.dart';

/// Records what the app asked for instead of showing anything — the backend
/// seam exists so this works without a mock of notify-send or of the Windows
/// toast DLL.
class _RecordingBackend implements NotificationBackend {
  final plain = <(String, String)>[];
  final withActions = <(String, List<String>)>[];
  var closed = 0;

  @override
  Future<void> notify({required String title, required String body}) async =>
      plain.add((title, body));

  @override
  Future<void> notifyWithActions({
    required String title,
    required String body,
    required List<(String, void Function())> actions,
  }) async => withActions.add((title, [for (final a in actions) a.$1]));

  @override
  void closeWaiting() => closed++;
}

void main() {
  late NotificationBackend original;
  late _RecordingBackend recording;

  setUp(() {
    original = DesktopNotifier.backend;
    recording = _RecordingBackend();
    DesktopNotifier.backend = recording;
  });

  tearDown(() => DesktopNotifier.backend = original);

  test('a plain notification reaches the backend', () async {
    await DesktopNotifier.notify(title: 'Título', body: 'Corpo');
    expect(recording.plain, [('Título', 'Corpo')]);
  });

  test('one button arrives as a single action, in order', () async {
    await DesktopNotifier.notifyWithAction(
      title: 'Nova versão',
      body: 'A versão 0.3.7 está disponível.',
      actionLabel: 'Atualizar',
      onAction: () {},
    );
    expect(recording.withActions.single.$1, 'Nova versão');
    expect(recording.withActions.single.$2, ['Atualizar']);
  });

  test('several buttons keep the order the caller gave', () async {
    await DesktopNotifier.notifyWithActions(
      title: 'Compartilharam com você',
      body: 'Viagem 2026',
      actions: [('Ver na web', () {}), ('Sincronizar', () {})],
    );
    expect(recording.withActions.single.$2, ['Ver na web', 'Sincronizar']);
  });

  test('quitting closes what is still waiting for a click', () {
    DesktopNotifier.closeWaiting();
    expect(recording.closed, 1);
  });
}
