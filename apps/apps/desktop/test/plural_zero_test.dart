// Portuguese reads zero as singular, so a "=1" branch with the digit written
// out said "1 arquivo" for an empty folder unless "=0" is there too.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('nenhum plural em português diz "1" para zero', () {
    final arb =
        jsonDecode(File('lib/l10n/app_pt.arb').readAsStringSync())
            as Map<String, dynamic>;
    final wrong = [
      for (final e in arb.entries)
        if (e.value case final String text)
          if (RegExp(r'=1\{[^{}]*\b1\b').hasMatch(text) &&
              !text.contains('=0{'))
            e.key,
    ];
    expect(wrong, isEmpty);
  });
}
