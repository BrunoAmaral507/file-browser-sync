import 'package:fbsync_desktop/src/desktop/background_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/update/app_update.dart';
import 'package:fbsync_desktop/src/widgets/update_banner.dart';
import 'package:lv_api_client/lv_api_client.dart';

import 'support/l10n.dart';

class _Fixed extends AppUpdateNotifier {
  _Fixed(super.ref, AppUpdateState initial) {
    state = initial;
  }
}

class _Counting extends AppUpdateNotifier {
  _Counting(super.ref);

  int checks = 0;

  @override
  Future<void> check() async => checks++;
}

Widget _app(AppUpdateState state) => ProviderScope(
  overrides: [appUpdateProvider.overrideWith((ref) => _Fixed(ref, state))],
  child: const MaterialApp(
    localizationsDelegates: testDelegates,
    supportedLocales: testLocales,
    locale: testLocalePt,
    home: Scaffold(body: UpdateBanner()),
  ),
);

const _deb = LvInstaller(
  name: 'file-browser-sync_0.3.0_amd64.deb',
  platform: 'linux',
  kind: 'deb',
  size: 1,
);

void main() {
  testWidgets('the window coming back looks for a new version', (tester) async {
    late _Counting updates;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appUpdateProvider.overrideWith((ref) => updates = _Counting(ref)),
        ],
        child: const BackgroundController(child: SizedBox()),
      ),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'fbsync/window',
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('windowShown'),
      ),
      (_) {},
    );
    expect(updates.checks, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing without a newer version', (tester) async {
    await tester.pumpWidget(_app(const AppUpdateState()));
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('offers the newer version', (tester) async {
    await tester.pumpWidget(
      _app(
        const AppUpdateState(phase: AppUpdatePhase.available, installer: _deb),
      ),
    );
    expect(find.text('Nova versão 0.3.0 disponível.'), findsOneWidget);
    expect(find.text('Atualizar'), findsOneWidget);
  });

  testWidgets('after installing, offers a restart', (tester) async {
    await tester.pumpWidget(
      _app(
        const AppUpdateState(phase: AppUpdatePhase.installed, installer: _deb),
      ),
    );
    expect(
      find.text('Versão 0.3.0 instalada. Reinicie o app para usar.'),
      findsOneWidget,
    );
    expect(find.text('Reiniciar agora'), findsOneWidget);
  });
}
