import 'dart:io';

import 'package:fbsync_mobile/src/screens/login_screen.dart';
import 'package:fbsync_mobile/src/session/session_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

class _FailingLogin extends SessionNotifier {
  _FailingLogin(this.error);

  final Object error;

  @override
  Future<void> login({
    required String serverUrl,
    required String username,
    required String password,
  }) async => throw error;
}

void main() {
  for (final (error, message) in [
    (LvApiException(403, ''), 'Usuário ou senha incorretos.'),
    (LvApiException(404, ''), 'Não há um File Browser Sync nesse endereço'),
    (LvApiException(405, ''), 'Não há um File Browser Sync nesse endereço'),
    (LvApiException(502, ''), 'O servidor teve um problema'),
    (
      const SocketException('no host'),
      'Confira o endereço digitado e a sua conexão.',
    ),
  ]) {
    testWidgets('a login that fails with $error says why', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith((ref) => _FailingLogin(error)),
          ],
          child: const MaterialApp(
            localizationsDelegates: testDelegates,
            supportedLocales: testLocales,
            locale: testLocalePt,
            home: LoginScreen(),
          ),
        ),
      );
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'https://outro.example');
      await tester.enterText(fields.at(1), 'ana');
      await tester.enterText(fields.at(2), 'x');
      await tester.ensureVisible(find.text('Entrar'));
      await tester.tap(find.text('Entrar'));
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);
    });
  }
}
