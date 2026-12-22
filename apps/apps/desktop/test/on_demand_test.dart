import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/on_demand.dart';
import 'package:lv_sync_engine/lv_sync_engine.dart';

GlobalFile _g(int size) =>
    GlobalFile(size: size, modified: DateTime(2026, 10, 1));

void main() {
  test('rules: placeholders never sync, kept and pinned do, nothing else', () {
    final rules = onDemandIgnorePatterns(
      OnDemandState(kept: {'Docs/a [1].pdf', 'b.txt'}, pinned: {'Fotos'}),
      escapeChar: r'\',
    );
    expect(rules, [
      onDemandRulesHeader,
      '*.fbsync',
      '!/Fotos',
      r'!/Docs/a \[1\].pdf',
      '!/b.txt',
      '*',
    ]);
    expect(isOnDemandRules(rules), isTrue);
    expect(isOnDemandRules(const ['/Filmes']), isFalse);
  });

  // Syncthing uses "|" as the escape character where the path separator is a
  // backslash, so the rules this app writes have to follow it: with the wrong
  // escape, a name with "[" in it turns into a pattern and simply stops being
  // downloaded.
  test('rules escape with "|" on Windows', () {
    expect(
      onDemandIgnorePatterns(
        OnDemandState(kept: {'Docs/a [1].pdf'}),
        escapeChar: '|',
      ),
      [onDemandRulesHeader, '*.fbsync', '!/Docs/a |[1|].pdf', '*'],
    );
    // The escape character itself is escaped; a literal backslash is not
    // touched there (it cannot be part of a Windows file name).
    expect(escapeIgnorePath(r'a|b*c', escapeChar: '|'), r'a||b|*c');
    expect(escapeIgnorePath(r'a\b', escapeChar: '|'), r'a\b');
    // And the other way round on Linux.
    expect(escapeIgnorePath(r'a\b*c', escapeChar: r'\'), r'a\\b\*c');
    expect(escapeIgnorePath('a|b', escapeChar: r'\'), 'a|b');
    expect(
      ignoreEscapeChar,
      Platform.isWindows ? '|' : r'\',
      reason: 'o escape padrão acompanha o sistema',
    );
  });

  test('placeholder content round-trips the server path', () {
    final content = placeholderContent('Docs/relatório "x".pdf', _g(5));
    expect(placeholderPath(content), 'Docs/relatório "x".pdf');
    expect(placeholderPath('outro arquivo qualquer'), isNull);
  });

  group('planReconcile', () {
    test('server-only files get placeholders; nothing without .stfolder', () {
      final global = {'Docs/a.pdf': _g(1), 'b.txt': _g(2)};
      final plan = planReconcile(
        state: OnDemandState(),
        global: global,
        scan: LocalScan(hasMarker: true),
      );
      expect(plan.createPlaceholders, {'Docs/a.pdf', 'b.txt'});

      final noDisk = planReconcile(
        state: OnDemandState(placeholders: {'Docs/a.pdf', 'b.txt'}),
        global: global,
        scan: LocalScan(hasMarker: false),
      );
      expect(noDisk.isEmpty, isTrue);
    });

    test('a downloaded file replaces its placeholder; a new local file '
        'goes into the rules', () {
      final plan = planReconcile(
        state: OnDemandState(kept: {'a.pdf'}, placeholders: {'a.pdf'}),
        global: {'a.pdf': _g(1)},
        scan: LocalScan(
          hasMarker: true,
          realFiles: {'a.pdf', 'novo.txt'},
          placeholders: {'a.pdf': 'a.pdf'},
        ),
      );
      expect(plan.removePlaceholders, {'a.pdf'});
      expect(plan.keep, {'novo.txt'});
      expect(plan.deleteOnServer, isEmpty);
    });

    test('while downloading, the placeholder stays', () {
      final plan = planReconcile(
        state: OnDemandState(kept: {'a.pdf'}, placeholders: {'a.pdf'}),
        global: {'a.pdf': _g(1)},
        scan: LocalScan(hasMarker: true, placeholders: {'a.pdf': 'a.pdf'}),
      );
      expect(plan.isEmpty, isTrue);
    });

    test('a deleted placeholder deletes on the server; a moved one moves', () {
      final plan = planReconcile(
        state: OnDemandState(placeholders: {'a.pdf', 'b.pdf'}),
        global: {'a.pdf': _g(1), 'b.pdf': _g(1)},
        scan: LocalScan(
          hasMarker: true,
          placeholders: {'Arquivo/b.pdf': 'b.pdf'},
        ),
      );
      expect(plan.deleteOnServer, {'a.pdf'});
      expect(plan.moveOnServer, {'b.pdf': 'Arquivo/b.pdf'});
      expect(plan.createPlaceholders, isEmpty);
    });

    test('many deleted at once wait for a confirmation', () {
      final names = {for (var i = 0; i < 11; i++) 'f$i.txt'};
      final plan = planReconcile(
        state: OnDemandState(placeholders: names),
        global: {for (final n in names) n: _g(1)},
        scan: LocalScan(hasMarker: true),
      );
      expect(plan.deleteOnServer, isEmpty);
      expect(plan.askToDelete, names);
    });

    test('what left the server leaves here; just deleted or moved by us '
        'is left alone', () {
      final plan = planReconcile(
        state: OnDemandState(kept: {'k.txt'}, placeholders: {'x.pdf'}),
        global: {'y.pdf': _g(1)},
        scan: LocalScan(
          hasMarker: true,
          placeholders: {'x.pdf': 'x.pdf', 'm/y.pdf': 'y.pdf'},
        ),
        recentlyGone: {'y.pdf'},
        arriving: {'m/y.pdf'},
      );
      expect(plan.removePlaceholders, {'x.pdf'});
      expect(plan.forget, {'k.txt'});
      expect(plan.createPlaceholders, isEmpty);
      expect(plan.deleteOnServer, isEmpty);
    });

    test('a folder that cannot be listed: what is in it is unknown, not '
        'deleted', () {
      final plan = planReconcile(
        state: OnDemandState(
          kept: {'Docs/k.txt'},
          placeholders: {'Docs/a.pdf', 'b.pdf'},
        ),
        global: {'Docs/a.pdf': _g(1), 'b.pdf': _g(1)},
        scan: LocalScan(
          hasMarker: true,
          placeholders: {'b.pdf': 'b.pdf'},
          unreadable: {'Docs/'},
        ),
      );
      expect(plan.isEmpty, isTrue);
    });

    test('a placeholder moved over another one deletes neither file', () {
      final plan = planReconcile(
        state: OnDemandState(placeholders: {'A/x.pdf', 'B/x.pdf'}),
        global: {'A/x.pdf': _g(1), 'B/x.pdf': _g(2)},
        scan: LocalScan(hasMarker: true, placeholders: {'B/x.pdf': 'A/x.pdf'}),
      );
      expect(plan.deleteOnServer, isEmpty);
      expect(plan.askToDelete, isEmpty);
      expect(plan.moveOnServer, isEmpty);
      expect(plan.createPlaceholders, {'A/x.pdf', 'B/x.pdf'});
    });

    test('a file under a pinned folder never gets a placeholder', () {
      final plan = planReconcile(
        state: OnDemandState(pinned: {'Fotos'}),
        global: {'Fotos/2024/c.jpg': _g(1), 'Fotosx/d.jpg': _g(1)},
        scan: LocalScan(hasMarker: true),
      );
      expect(plan.createPlaceholders, {'Fotosx/d.jpg'});
    });
  });

  test('scanLocal separates real files, placeholders and Syncthing files', () {
    final dir = Directory.systemTemp.createTempSync('on_demand_');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory('${dir.path}/.stfolder').createSync();
    Directory('${dir.path}/.stversions').createSync();
    File('${dir.path}/.stversions/old.txt').writeAsStringSync('x');
    File('${dir.path}/.stignore').writeAsStringSync('*');
    File('${dir.path}/Docs/a.pdf')
      ..createSync(recursive: true)
      ..writeAsStringSync('real');
    File('${dir.path}/Docs/b.pdf.fbsync')
        .writeAsStringSync(placeholderContent('Docs/b.pdf', _g(3)));
    File('${dir.path}/Docs/.syncthing.c.pdf.tmp').writeAsStringSync('t');

    final scan = scanLocal(dir);
    expect(scan.hasMarker, isTrue);
    expect(scan.realFiles, {'Docs/a.pdf'});
    expect(scan.placeholders, {'Docs/b.pdf': 'Docs/b.pdf'});
  });

  test('names Windows cannot hold are known before writing', () {
    expect(canExistHere('Docs/a:b.txt', windows: true), isFalse);
    expect(canExistHere('por quê?.txt', windows: true), isFalse);
    expect(canExistHere('Docs/a.txt', windows: true), isTrue);
    expect(canExistHere('Docs/a:b.txt', windows: false), isTrue);
  });
}
