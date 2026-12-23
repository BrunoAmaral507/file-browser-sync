import 'package:fbsync_desktop/src/activity/activity_log.dart';
import 'package:fbsync_desktop/src/screens/activity_screen.dart';
import 'package:fbsync_desktop/src/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/l10n.dart';

class _Log extends ActivityLog {
  _Log() : super(null, null) {
    state = ActivityLogState(
      entries: [
        for (final (day, folder) in [(2, 'Docs'), (1, 'Fotos')])
          ActivityEntry(
            time: DateTime(2026, 12, day),
            icon: Icons.sync,
            isError: false,
            text: 'x',
            folderLabel: folder,
          ),
      ],
    );
  }
}

void main() {
  // Neither control follows the theme's height by itself: the chip is 34
  // and the dropdowns 48.
  testWidgets(
    'the chip and the dropdowns are as tall as every other control',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 761);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [activityLogProvider.overrideWith((ref) => _Log())],
          child: MaterialApp(
            localizationsDelegates: testDelegates,
            supportedLocales: testLocales,
            locale: testLocalePt,
            theme: AppTheme.light(),
            home: const ActivityScreen(),
          ),
        ),
      );
      // The painted box, not the chip's (larger) tap target.
      final chip = find.descendant(
        of: find.byType(FilterChip),
        matching: find.byType(Material),
      );
      expect(tester.getSize(chip).height, AppTheme.controlHeight);
      final dropdowns = find.byWidgetPredicate((w) => w is DropdownButton);
      expect(dropdowns, findsNWidgets(2));
      for (final e in dropdowns.evaluate()) {
        expect(e.size!.height, AppTheme.controlHeight);
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );
}
