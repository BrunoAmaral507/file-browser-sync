import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/widgets/pick_directory.dart';

import 'support/l10n.dart';

/// No picker on this system: the base class throws, like file_picker_linux
/// does without xdg-desktop-portal.
class _NoPicker extends FilePickerPlatform {}

void main() {
  testWidgets('no system picker: the path is typed instead', (tester) async {
    FilePickerPlatform.instance = _NoPicker();
    final dir = Directory.systemTemp.createTempSync('pick');
    addTearDown(() => dir.deleteSync());
    String? picked = 'unset';

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: testDelegates,
        supportedLocales: testLocales,
        locale: testLocalePt,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await pickDirectory(context, 'Pasta'),
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.textContaining('não abriu'), findsOneWidget);

    final use = find.widgetWithText(FilledButton, 'Usar esta pasta');
    await tester.enterText(find.byType(TextField), '${dir.path}-nao-existe');
    await tester.pump();
    expect(tester.widget<FilledButton>(use).onPressed, isNull);

    await tester.enterText(find.byType(TextField), dir.path);
    await tester.pump();
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(picked, dir.path);
  });
}
