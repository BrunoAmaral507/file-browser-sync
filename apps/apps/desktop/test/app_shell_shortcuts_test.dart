import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:fbsync_desktop/src/widgets/app_shell.dart';

import 'support/l10n.dart';

void main() {
  late int refreshes;
  late int newFolders;

  Widget app() {
    final router = GoRouter(
      initialLocation: '/sincronizacao',
      routes: [
        for (final (index, path) in [
          (0, '/sincronizacao'),
          (2, '/atividade'),
          (3, '/lixeira'),
          (4, '/conta'),
        ])
          GoRoute(
            path: path,
            builder: (context, state) => AppShell(
              currentIndex: index,
              onRefresh: index == 0 ? () => refreshes++ : null,
              onPrimaryAction: index == 0 ? () => newFolders++ : null,
              child: Text('tela $index'),
            ),
          ),
      ],
    );
    // The shell's update bar reads a provider, as in the app.
    return ProviderScope(
      child: MaterialApp.router(
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        locale: testLocalePt,
        routerConfig: router,
      ),
    );
  }

  setUp(() {
    refreshes = 0;
    newFolders = 0;
  });

  testWidgets('Ctrl+1..4 switch tabs', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('tela 0'), findsOneWidget);

    // Outros aparelhos entrou em segundo lugar: os atalhos das abas
    // seguintes andaram um, e o teste anda junto.
    for (final (key, index) in [
      (LogicalKeyboardKey.digit2, 2),
      (LogicalKeyboardKey.digit3, 3),
      (LogicalKeyboardKey.digit4, 4),
    ]) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('tela $index'), findsOneWidget);
    }
  });

  testWidgets('F5, Ctrl+R and Ctrl+N act on the screen that offers them', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(refreshes, 2);
    expect(newFolders, 1);
  });

  testWidgets('the current tab is announced as selected', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final node = tester.getSemantics(find.bySemanticsLabel('Sincronização'));
    final data = node.getSemanticsData();
    expect(data.flagsCollection.isSelected, Tristate.isTrue);
    expect(data.flagsCollection.isButton, isTrue);
    expect(
      data.hasAction(SemanticsAction.tap),
      isTrue,
      reason: 'a screen reader must still be able to activate the tab',
    );
    final other = tester.getSemantics(find.bySemanticsLabel('Atividade'));
    expect(
      other.getSemanticsData().flagsCollection.isSelected,
      Tristate.isFalse,
    );
    handle.dispose();
  });
}
