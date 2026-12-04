/// A folder's "Itens ignorados", read the way Syncthing reads them
/// (third_party/syncthing/lib/ignore/ignore.go) — for the phone, which has no
/// Syncthing to do it. Checked against Syncthing itself: see
/// test/ignore_rules_test.dart.
class IgnoreRules {
  IgnoreRules._(this._rules);

  static final none = IgnoreRules._(const []);

  final List<({bool ignore, RegExp match})> _rules;

  bool get isEmpty => _rules.isEmpty;

  /// Throws [FormatException] on a line this cannot read: guessing would
  /// send what the person asked to keep out, so the caller must not sync.
  factory IgnoreRules.parse(List<String> lines) {
    final rules = <({bool ignore, RegExp match})>[];
    final seen = <String>{};
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('//') || !seen.add(line)) continue;
      // Both change how OTHER lines are read, or read another file.
      if (line.startsWith('#include') || line.startsWith('#escape')) {
        throw FormatException('unsupported ignore line', line);
      }
      if (line.endsWith('/**')) {
        _add(rules, line);
      } else if (line.endsWith('/')) {
        _add(rules, '$line**');
      } else {
        // A pattern also covers everything inside what it matches.
        _add(rules, line);
        _add(rules, '$line/**');
      }
    }
    return IgnoreRules._(rules);
  }

  static void _add(List<({bool ignore, RegExp match})> rules, String line) {
    var rest = line;
    var ignore = true, fold = false;
    // Prefixes in any order, each once.
    final prefixes = {'!', '(?i)', '(?d)'};
    while (true) {
      final p = prefixes.where(rest.startsWith).firstOrNull;
      if (p == null) break;
      prefixes.remove(p);
      rest = rest.substring(p.length);
      if (p == '!') ignore = false;
      if (p == '(?i)') fold = true;
    }
    if (rest.isEmpty) throw FormatException('missing pattern', line);
    if (fold) rest = rest.toLowerCase();

    void compile(String glob) => rules.add((
      ignore: ignore,
      match: RegExp(
        '^(?:${_toRegExp(glob)})\$',
        dotAll: true,
        unicode: true,
        caseSensitive: !fold,
      ),
    ));

    if (rest.startsWith('/')) {
      compile(rest.substring(1)); // rooted
    } else if (rest.startsWith('**/')) {
      compile(rest);
      if (rest.length > 3) compile(rest.substring(3));
    } else {
      compile(rest);
      compile('**/$rest'); // at any depth
    }
  }

  /// gobwas/glob with "/" as the separator: "*" and "?" stop at it, "**"
  /// does not.
  static String _toRegExp(String glob) {
    final out = StringBuffer();
    final runes = glob.runes.map(String.fromCharCode).toList();
    var depth = 0;
    Never bad(String why) => throw FormatException(why, glob);
    for (var i = 0; i < runes.length; i++) {
      final c = runes[i];
      switch (c) {
        case r'\':
          if (++i >= runes.length) bad('dangling escape');
          out.write(_escape(runes[i]));
        case '*':
          if (i + 1 < runes.length && runes[i + 1] == '*') {
            while (i + 1 < runes.length && runes[i + 1] == '*') {
              i++;
            }
            out.write('.*');
          } else {
            out.write('[^/]*');
          }
        case '?':
          out.write('[^/]');
        case '[':
          var j = i + 1;
          final negate = j < runes.length && runes[j] == '!';
          if (negate) j++;
          final items = <String>[];
          while (j < runes.length && runes[j] != ']') {
            if (runes[j] == r'\') j++;
            if (j >= runes.length) bad('unclosed [');
            items.add(runes[j]);
            j++;
          }
          if (j >= runes.length || items.isEmpty) bad('unclosed [');
          if (items.length == 2 && items[1] == '-') bad('bad range');
          final body = items.length == 3 && items[1] == '-'
              ? '${_inClass(items[0])}-${_inClass(items[2])}'
              : items.map(_inClass).join();
          if (items.length == 3 &&
              items[1] == '-' &&
              items[0].runes.first > items[2].runes.first) {
            bad('bad range');
          }
          out.write('[${negate ? '^' : ''}$body]');
          i = j;
        case '{':
          depth++;
          out.write('(?:');
        case '}' when depth > 0:
          depth--;
          out.write(')');
        case ',' when depth > 0:
          out.write('|');
        default:
          out.write(_escape(c));
      }
    }
    if (depth > 0) bad('unclosed {');
    return out.toString();
  }

  static String _escape(String c) =>
      r'\^$.|?*+()[]{}/'.contains(c) ? '\\$c' : c;

  static String _inClass(String c) => r'\]^-['.contains(c) ? '\\$c' : c;

  /// Whether [path] (relative to the folder, "/"-separated, no leading or
  /// trailing slash) is kept out of sync. The FIRST rule that matches
  /// decides.
  bool ignores(String path) {
    for (final rule in _rules) {
      if (rule.match.hasMatch(path)) return rule.ignore;
    }
    return false;
  }
}
