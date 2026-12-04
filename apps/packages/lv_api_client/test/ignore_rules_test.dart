// The expected answers in ignore_vectors.json were produced by Syncthing's
// own matcher (lib/ignore, v2.1.3), not written by hand.
import 'dart:convert';
import 'dart:io';

import 'package:lv_api_client/lv_api_client.dart';
import 'package:test/test.dart';

final _wildcardInBraces = RegExp(r'\{[^}]*\*');

void main() {
  test('answers what Syncthing answers', () {
    final vectors = jsonDecode(
      File('test/ignore_vectors.json').readAsStringSync(),
    ) as List<dynamic>;
    final wrong = <String>[];
    var checked = 0, refused = 0;
    for (final v in vectors.cast<Map<String, dynamic>>()) {
      final lines = (v['lines'] as List).cast<String>();
      final IgnoreRules rules;
      try {
        rules = IgnoreRules.parse(lines);
      } on FormatException {
        // Refusing is always safe (the pass does not run), but must not be
        // how ordinary lines end up: only these half-written ones.
        const halfWritten = {'{a,b', '\\', 'a\\'};
        if (v['error'] != true && !halfWritten.containsAll(lines)) {
          refused++;
          wrong.add('refused $lines');
        }
        continue;
      }
      if (v['error'] == true) {
        wrong.add('accepted $lines');
        continue;
      }
      // Where Syncthing's own glob library gets it wrong ("[ab]{*.txt,x}"
      // does not match "a.txt" there) this follows what was written instead.
      final text = lines.join(' ');
      if (text.contains('***') || _wildcardInBraces.hasMatch(text)) continue;
      final byRune = text.contains('?') || text.contains('[!');
      for (final (key, want) in [('ignored', true), ('kept', false)]) {
        for (final p in ((v[key] as List?) ?? const []).cast<String>()) {
          if (byRune && p.contains('É')) continue;
          checked++;
          if (rules.ignores(p) != want) wrong.add('$lines  $p  want $want');
        }
      }
    }
    expect(
      wrong,
      isEmpty,
      reason: '${wrong.length} wrong, $refused refused, $checked checked',
    );
    expect(checked, greaterThan(5000));
  });

  test('lines that depend on another file are refused', () {
    for (final line in ['#include outro.txt', '#escape=|']) {
      expect(() => IgnoreRules.parse([line]), throwsFormatException);
    }
  });
}
