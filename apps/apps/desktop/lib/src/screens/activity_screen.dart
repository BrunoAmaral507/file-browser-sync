import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../activity/activity_days.dart';
import '../activity/activity_log.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import '../widgets/app_shell.dart';
import '../widgets/content_panel.dart';

/// Real-time feed of sync events for the user's own folders — the desktop
/// counterpart to ownCloud Desktop's "Atividade" tab. Only renders: the
/// entries are collected by activityLogProvider for the whole session, so
/// what synced while another tab was showing is still here.
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  /// One folder's entries only; null = every folder.
  String? _folder;

  /// Only what went wrong.
  bool _problemsOnly = false;

  /// One day's entries only (midnight, local); null = every day.
  DateTime? _day;

  /// Folded runs ("Sincronização concluída · 9 vezes") opened to show
  /// each time.
  final Set<DateTime> _opened = {};

  Widget _dropdown<T>({
    required T? value,
    required String all,
    required List<(T, String)> options,
    required ValueChanged<T?> onChanged,
  }) => SizedBox(
    height: AppTheme.controlHeight,
    child: DropdownButton<T?>(
      value: value,
      underline: const SizedBox.shrink(),
      // Room inside the hover/focus highlight: without it the highlight's
      // edge touched the first letter.
      padding: const EdgeInsets.symmetric(horizontal: 12),
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      // The chip's size, not the dropdown's larger default.
      style: Theme.of(context).textTheme.bodyMedium,
      hint: Text(all),
      items: [
        DropdownMenuItem<T?>(value: null, child: Text(all)),
        for (final (v, label) in options)
          DropdownMenuItem<T?>(value: v, child: Text(label)),
      ],
      onChanged: onChanged,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(activityLogProvider);
    final folders = {
      for (final e in log.entries)
        if (e.folderLabel != null) e.folderLabel!,
    }.toList()..sort();
    final days = {for (final e in log.entries) dayOf(e.time)}.toList()
      ..sort((a, b) => b.compareTo(a));
    final now = DateTime.now();
    return AppShell(
      currentIndex: 2,
      child: ContentPanel(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.history,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      context.l10n.activityTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  // A long feed is searched by folder or for problems —
                  // it used to be one undifferentiated list.
                  FilterChip(
                    label: Text(context.l10n.activityProblemsOnly),
                    selected: _problemsOnly,
                    onSelected: (v) => setState(() => _problemsOnly = v),
                    // 34 px by default; this is AppTheme.controlHeight.
                    visualDensity: const VisualDensity(vertical: 1),
                  ),
                  if (days.length > 1) ...[
                    const SizedBox(width: 8),
                    _dropdown<DateTime>(
                      value: days.contains(_day) ? _day : null,
                      all: context.l10n.activityAllDays,
                      options: [for (final d in days) (d, dayLabel(d, now))],
                      onChanged: (v) => setState(() => _day = v),
                    ),
                  ],
                  if (folders.length > 1) ...[
                    const SizedBox(width: 8),
                    _dropdown<String>(
                      value: folders.contains(_folder) ? _folder : null,
                      all: context.l10n.activityAllFolders,
                      options: [for (final f in folders) (f, f)],
                      onChanged: (v) => setState(() => _folder = v),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(child: _buildBody(context, log)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ActivityLogState log) {
    final filtering = _problemsOnly || _folder != null || _day != null;
    final entries = [
      for (final e in log.entries)
        if ((!_problemsOnly || e.isError) &&
            (_folder == null || e.folderLabel == _folder) &&
            (_day == null || dayOf(e.time) == _day))
          e,
    ];
    if (log.error != null && entries.isEmpty) {
      return PanelMessage(
        icon: Icons.cloud_off_outlined,
        message: context.l10n.activityUnavailable,
        details: log.error,
      );
    }
    if (entries.isEmpty && filtering) {
      return PanelMessage(
        icon: Icons.filter_alt_off_outlined,
        message: _problemsOnly
            ? context.l10n.activityNoProblems
            : context.l10n.activityNoMatch,
      );
    }
    if (entries.isEmpty) {
      return PanelMessage(
        icon: Icons.history_toggle_off,
        message: context.l10n.activityEmpty,
      );
    }
    final now = DateTime.now();
    final items = <Widget>[];
    for (final day in groupByDay(entries)) {
      items.add(_DayHeader(day: day, label: dayLabel(day.day, now)));
      for (final row in day.rows) {
        items.add(_rowTile(context, row));
        if (row.count > 1 && _opened.contains(row.newest.time)) {
          for (final e in row.entries) {
            items.add(_entryTile(context, e, indent: true));
          }
        }
      }
    }
    return ListView(padding: const EdgeInsets.only(bottom: 8), children: items);
  }

  Widget _entryTile(
    BuildContext context,
    ActivityEntry entry, {
    bool indent = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = entry.isError ? colorScheme.error : colorScheme.primary;
    return ListTile(
      dense: indent,
      contentPadding: EdgeInsets.only(left: indent ? 56 : 16, right: 16),
      leading: indent ? null : Icon(entry.icon, color: color),
      title: Text(entry.text),
      subtitle: Text(
        '${entry.folderLabel ?? context.l10n.activityFolder} · '
        '${clockTime(entry.time)}',
      ),
    );
  }

  /// A single entry, or a folded run that opens to show each time.
  Widget _rowTile(BuildContext context, ActivityRow row) {
    if (row.count == 1) return _entryTile(context, row.newest);
    final colorScheme = Theme.of(context).colorScheme;
    final open = _opened.contains(row.newest.time);
    return ListTile(
      leading: Icon(row.newest.icon, color: colorScheme.primary),
      title: Text(context.l10n.activityTimes(row.newest.text, row.count)),
      subtitle: Text(
        context.l10n.activityFromTo(
          row.newest.folderLabel ?? context.l10n.activityFolder,
          clockTime(row.oldest.time),
          clockTime(row.newest.time),
        ),
      ),
      trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
      onTap: () => setState(() {
        if (!_opened.remove(row.newest.time)) _opened.add(row.newest.time);
      }),
    );
  }
}

/// "Hoje · 24 atividades · 1 problema" atop each day.
class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.day, required this.label});

  final ActivityDay day;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final count = context.l10n.activityCount(day.total);
    return Container(
      color: colorScheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Text(
            label,
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Text(
            count,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (day.problems > 0) ...[
            Text(
              ' · ',
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            Text(
              context.l10n.activityProblemCount(day.problems),
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
