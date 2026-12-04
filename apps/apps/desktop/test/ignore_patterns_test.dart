import 'package:flutter_test/flutter_test.dart';
import 'package:fbsync_desktop/src/sync/ignore_patterns.dart';

void main() {
  group('toggleIgnorePattern', () {
    test('not ignored: appends a new rooted pattern for exactly this path', () {
      final result = toggleIgnorePattern(
        current: ['*.tmp'],
        path: '/photo.jpg',
        currentlyIgnored: false,
      );
      expect(result, ['*.tmp', '/photo.jpg']);
    });

    test('ignored by a pattern that IS this exact path: removes that line '
        '(undo)', () {
      final result = toggleIgnorePattern(
        current: ['*.tmp', '/photo.jpg'],
        path: '/photo.jpg',
        currentlyIgnored: true,
      );
      expect(result, ['*.tmp']);
    });

    // VULNERABLE regression this guards against: when a broader pattern
    // (not the exact node path) is what's actually catching a file — e.g.
    // "*.tmp" — naively searching for and removing an exact-path line that
    // was never there would silently do nothing, leaving the file ignored
    // with no way to un-ignore it from the tree's right-click menu.
    //
    // And the negation has to come FIRST: Syncthing returns on the first
    // pattern that matches, so "!/cache.tmp" written after "*.tmp" never
    // runs — the click would look like it worked and change nothing.
    test('ignored by a broader pattern (not an exact match): puts a '
        'negation above it instead of a no-op removal', () {
      final result = toggleIgnorePattern(
        current: ['*.tmp'],
        path: '/cache.tmp',
        currentlyIgnored: true,
      );
      expect(result, ['!/cache.tmp', '*.tmp']);
    });

    // The other half of the same toggle: re-ignoring a file we had
    // re-included drops our "!" line. Appending "/cache.tmp" below it
    // would be dead text, and the file would stay in sync.
    test('re-ignoring a file re-included by our own negation removes that '
        'line', () {
      final result = toggleIgnorePattern(
        current: ['!/cache.tmp', '*.tmp'],
        path: '/cache.tmp',
        currentlyIgnored: false,
      );
      expect(result, ['*.tmp']);
    });

    test('un-ignoring twice in a row re-ignores (toggle is symmetric)', () {
      var patterns = <String>[];
      patterns = toggleIgnorePattern(
        current: patterns,
        path: '/node_modules',
        currentlyIgnored: false,
      );
      expect(patterns, ['/node_modules']);

      patterns = toggleIgnorePattern(
        current: patterns,
        path: '/node_modules',
        currentlyIgnored: true,
      );
      expect(patterns, isEmpty);
    });
  });
}
