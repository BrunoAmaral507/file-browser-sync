import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reproduces the exact shape used (before the fix) by every "load a
/// Future into a state field" screen in this app (sync_errors_screen.dart,
/// sync_conflicts_screen.dart, sync_versions_screen.dart):
/// `setState(() => field = someFuture())`.
class _ArrowBodyReload extends StatefulWidget {
  const _ArrowBodyReload();

  @override
  State<_ArrowBodyReload> createState() => _ArrowBodyReloadState();
}

class _ArrowBodyReloadState extends State<_ArrowBodyReload> {
  Future<int>? _future;

  void _reload() {
    // VULNERABLE: an assignment expression evaluates to the assigned
    // value (the real Future here) — an arrow-body closure returns that
    // value when called, regardless of its static VoidCallback typing.
    setState(() => _future = Future.value(1));
  }

  @override
  Widget build(BuildContext context) => ElevatedButton(
    onPressed: _reload,
    child: Text(_future == null ? 'reload' : 'reloaded'),
  );
}

/// The fix: a block body has no implicit return, so the closure genuinely
/// returns nothing when called.
class _BlockBodyReload extends StatefulWidget {
  const _BlockBodyReload();

  @override
  State<_BlockBodyReload> createState() => _BlockBodyReloadState();
}

class _BlockBodyReloadState extends State<_BlockBodyReload> {
  Future<int>? _future;

  void _reload() {
    setState(() {
      _future = Future.value(1);
    });
  }

  @override
  Widget build(BuildContext context) => ElevatedButton(
    onPressed: _reload,
    child: Text(_future == null ? 'reload' : 'reloaded'),
  );
}

void main() {
  testWidgets(
    'setState(() => field = someFuture()) throws "returned a Future"',
    (tester) async {
      // VULNERABLE regression this guards against: this exact shape was
      // shipped in sync_errors_screen.dart (and 3 sibling screens),
      // crashing with a red error screen the first time a real user
      // opened one of them — never caught by flutter analyze/flutter test
      // because nothing had exercised the actual runtime call before.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: _ArrowBodyReload())),
      );

      await tester.tap(find.byType(ElevatedButton));
      await tester.pump();

      final error = tester.takeException();
      expect(error, isA<FlutterError>());
      expect(error.toString(), contains('returned a Future'));
    },
  );

  testWidgets('setState(() { field = someFuture(); }) does not throw', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: _BlockBodyReload())),
    );

    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
