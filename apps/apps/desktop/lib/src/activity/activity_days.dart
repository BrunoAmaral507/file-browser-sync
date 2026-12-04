import '../l10n/l10n.dart';
import 'activity_log.dart';

/// Midnight of [t]'s day (local time) — the key entries are grouped by.
DateTime dayOf(DateTime t) {
  final local = t.toLocal();
  return DateTime(local.year, local.month, local.day);
}

/// "Hoje", "Ontem", "Sexta-feira, 24 de outubro" (the year only when it is
/// not this one) — in the app's language ([appStrings]).
String dayLabel(DateTime day, DateTime now) {
  final s = appStrings;
  final today = dayOf(now);
  final d = dayOf(day);
  if (d == today) return s.activityToday;
  if (d == today.subtract(const Duration(days: 1))) return s.activityYesterday;
  final weekday = s.activityWeekday('${d.weekday}');
  final capitalized = '${weekday[0].toUpperCase()}${weekday.substring(1)}';
  final month = s.activityMonth('${d.month}');
  return d.year == today.year
      ? s.activityDate(capitalized, '${d.day}', month)
      : s.activityDateWithYear(capitalized, '${d.day}', month, '${d.year}');
}

/// "08:05".
String clockTime(DateTime t) {
  final local = t.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

/// One line of the feed: an entry, or a folder's routine successes of a
/// day ("Sincronização concluída · 9 vezes") — a wall of identical lines
/// hid the ones that mattered.
class ActivityRow {
  ActivityRow(ActivityEntry entry) : entries = [entry];

  /// Newest first, like the feed.
  final List<ActivityEntry> entries;

  ActivityEntry get newest => entries.first;
  ActivityEntry get oldest => entries.last;
  int get count => entries.length;
}

/// Entries that only say a folder finished syncing — the ones folded
/// together. Anything that names a file or a problem stays on its own line.
bool isRoutine(ActivityEntry e) => !e.isError && isSyncDoneText(e.text);

/// A day of the feed: its rows and how many problems it had.
class ActivityDay {
  ActivityDay(this.day);

  final DateTime day;
  final List<ActivityRow> rows = [];
  int problems = 0;
  int total = 0;

  /// The folded row of each folder's routine entries this day.
  final Map<(String?, String), ActivityRow> _routine = {};
}

/// Groups [entries] (newest first) by day. A folder's routine entries of a
/// day become one row, where the newest of them was — two folders syncing
/// in turns interleave, so folding only neighbours folded nothing.
List<ActivityDay> groupByDay(List<ActivityEntry> entries) {
  final days = <ActivityDay>[];
  for (final e in entries) {
    final d = dayOf(e.time);
    if (days.isEmpty || days.last.day != d) days.add(ActivityDay(d));
    final day = days.last;
    day.total++;
    if (e.isError) day.problems++;
    if (!isRoutine(e)) {
      day.rows.add(ActivityRow(e));
      continue;
    }
    final folded = day._routine[(e.folderLabel, e.text)];
    if (folded != null) {
      folded.entries.add(e);
    } else {
      final row = ActivityRow(e);
      day._routine[(e.folderLabel, e.text)] = row;
      day.rows.add(row);
    }
  }
  return days;
}
