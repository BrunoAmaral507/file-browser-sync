// Guards what the reported bug was: clicking "Sincronizar aqui" used to go
// straight to the native picker and, when it returned nothing (on Linux it
// never even opened), the click had no visible effect at all. Now the path
// is on the dialog, typeable, and nothing happens until it names a real
// folder on this computer.
import 'dart:io';

import 'package:fbsync_desktop/src/screens/adopt_folder_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

LvSyncFolder _folder({
  LvSyncMode mode = LvSyncMode.bidirectional,
  bool shared = false,
}) => LvSyncFolder(
  id: 'id-1',
  ownerUserId: 1,
  stFolderId: 'st-1',
  label: 'Fotos',
  path: 'fotos',
  mode: mode,
  paused: false,
  createdAt: DateTime(2026, 11, 9),
  access: shared ? 'edit' : null,
  ownerName: shared ? 'Ana' : null,
);

/// Returns a one-slot box the dialog's result lands in — it only arrives
/// after the dialog pops, which is later than this helper returns.
Future<List<AdoptFolderResult?>> _show(
  WidgetTester tester,
  LvSyncFolder folder,
) async {
  final result = <AdoptFolderResult?>[null];
  // Unreachable on purpose: the dialog's only call is the folder size, a
  // hint it works without.
  final client = LvApiClient(baseUrl: 'http://127.0.0.1:1');
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: testDelegates,
      supportedLocales: testLocales,
      locale: testLocalePt,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            result[0] = await showDialog<AdoptFolderResult>(
              context: context,
              builder: (_) => AdoptFolderDialog(client: client, folder: folder),
            );
          },
          child: const Text('abrir'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('não deixa confirmar enquanto não houver pasta de verdade', (
    tester,
  ) async {
    await _show(tester, _folder());

    final confirm = find.widgetWithText(FilledButton, 'Sincronizar aqui');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.enterText(find.byType(TextField), '/nao/existe/aqui');
    await tester.pumpAndSettle();
    expect(
      find.text('Essa pasta não existe neste computador.'),
      findsOneWidget,
    );
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
  });

  testWidgets('devolve o caminho digitado e a escolha de arquivos virtuais', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('adopt_dialog_test_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final result = await _show(tester, _folder());
    await tester.enterText(find.byType(TextField), dir.path);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Arquivos virtuais'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sincronizar aqui'));
    await tester.pumpAndSettle();

    expect(result[0]?.localPath, dir.path);
    expect(result[0]?.onDemand, isTrue);
  });

  testWidgets('pasta que só recebe não oferece arquivos virtuais', (
    tester,
  ) async {
    await _show(tester, _folder(mode: LvSyncMode.receiveOnly));
    expect(find.text('Arquivos virtuais'), findsNothing);
  });
}
