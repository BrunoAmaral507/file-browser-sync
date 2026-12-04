import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/widgets/sync_status_icon.dart';

// Same priority order as the web's syncVisual (frontend/src/utils/
// syncStatus.ts): disk missing > paused > error > conflicts > live state.
void main() {
  final cs = ColorScheme.fromSeed(seedColor: Colors.blue);

  String label({
    bool paused = false,
    String? state,
    bool diskMissing = false,
    int conflicts = 0,
    bool unavailable = false,
  }) => SyncStatusVisual.forFolder(
    colorScheme: cs,
    paused: paused,
    liveState: state,
    diskMissing: diskMissing,
    conflicts: conflicts,
    unavailable: unavailable,
  ).label;

  test('disk missing wins over paused (the monitor pauses the folder)', () {
    expect(label(paused: true, diskMissing: true), 'Disco ausente');
  });

  test('error wins over conflicts, conflicts over a live state', () {
    expect(label(state: 'error', conflicts: 2), 'Erro');
    expect(label(state: 'idle', conflicts: 1), '1 conflito');
    expect(label(state: 'idle', conflicts: 3), '3 conflitos');
  });

  test('uses the web vocabulary for live states', () {
    expect(label(state: 'scanning'), 'Verificando alterações');
    expect(label(state: 'idle'), 'Em dia');
  });

  test('unknown yet spins; failed or unknown-to-this-build is honest', () {
    final pending = SyncStatusVisual.forFolder(
      colorScheme: cs,
      paused: false,
      liveState: null,
    );
    expect(pending.loading, isTrue);
    expect(label(unavailable: true), 'Estado indisponível');
    expect(label(state: 'some-new-state'), 'Estado indisponível');
  });
}
