import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/screens/trash_screen.dart';
import 'package:fbsync_desktop/src/session/session_provider.dart';

import 'support/l10n.dart';

/// Signed out, or signed in but the session has not produced a client yet
/// — what the screen sees right after the app opens.
class _NoSession extends SessionNotifier {
  _NoSession() : super() {
    state = const SessionState();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // "A lixeira está vazia" is a statement about the server. Without a
  // session there is nothing to make it with, and saying it anyway is what
  // made the Account tab ("1 arquivo apagado na lixeira") and this screen
  // contradict each other.
  testWidgets('no session says it could not load, never "trash is empty"', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [sessionProvider.overrideWith((ref) => _NoSession())],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          locale: testLocalePt,
          home: const Scaffold(body: TrashScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('lixeira está vazia'), findsNothing);
    expect(find.textContaining('Não foi possível carregar'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Tentar de novo'),
      findsOneWidget,
    );
  });
}
