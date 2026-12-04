import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/widgets/content_panel.dart';

import 'support/l10n.dart';

void main() {
  testWidgets(
    'a ListTile inside ContentPanel keeps a working ink splash surface',
    (tester) async {
      // VULNERABLE regression this guards against: ContentPanel's own
      // Container has a background color, which sits between any
      // descendant ListTile/InkWell and the Scaffold's distant root
      // Material — Flutter throws "ListTile background color or ink
      // splashes may be invisible" for exactly this shape (every screen
      // that lists ListTiles inside ContentPanel: file browser, activity,
      // sync conflicts/versions).
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: testDelegates,
          supportedLocales: testLocales,
          locale: testLocalePt,
          home: Scaffold(
            body: ContentPanel(
              child: ListView(
                children: [ListTile(title: const Text('item'), onTap: () {})],
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
    },
  );
}
