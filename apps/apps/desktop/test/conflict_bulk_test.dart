import 'package:fbsync_desktop/src/sync/conflict_bulk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final older = DateTime(2026, 12, 7), newer = DateTime(2026, 12, 8);

  bool? keep(
    ConflictBulk m, {
    DateTime? current,
    DateTime? copy,
    String? winner = 'AGIDRJU',
    String? me = 'AGIDRJU',
  }) => conflictBulkKeepsCopy(
    m,
    currentModified: current,
    copyModified: copy,
    currentEditedBy: winner,
    myShortId: me,
  );

  test('newest keeps whichever side changed last, current on a tie', () {
    expect(keep(ConflictBulk.newest, current: older, copy: newer), isTrue);
    expect(keep(ConflictBulk.newest, current: newer, copy: older), isFalse);
    expect(keep(ConflictBulk.newest, current: newer, copy: newer), isFalse);
    expect(keep(ConflictBulk.newest, current: newer, copy: null), isNull);
  });

  test('newest leaves a deleted original deleted', () {
    expect(keep(ConflictBulk.newest, current: null, copy: newer), isFalse);
  });

  test('here/elsewhere when the current version was edited here', () {
    expect(keep(ConflictBulk.here), isFalse);
    expect(keep(ConflictBulk.elsewhere), isTrue);
  });

  test('when edited elsewhere, the copy is never assumed to be from here', () {
    expect(keep(ConflictBulk.here, winner: 'V2F77X7'), isNull);
    expect(keep(ConflictBulk.elsewhere, winner: 'V2F77X7'), isFalse);
  });

  test('unknown origin is left for the person', () {
    expect(keep(ConflictBulk.here, me: null), isNull);
    expect(keep(ConflictBulk.elsewhere, winner: null), isNull);
  });
}
