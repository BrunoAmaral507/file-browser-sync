// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get trayOpen => 'Open File Browser Sync';

  @override
  String get trayChecking => 'Checking…';

  @override
  String get trayPauseAll => 'Pause all syncing';

  @override
  String get trayResumeAll => 'Resume all syncing';

  @override
  String get trayQuit => 'Quit the app (syncing stops)';

  @override
  String trayTooltipStatus(Object headline) {
    return 'File Browser Sync — $headline';
  }

  @override
  String get closeAskTitle => 'Keep syncing?';

  @override
  String get closeAskBody =>
      'File Browser Sync can keep syncing without the window open. To see it again, open the app from the applications menu.';

  @override
  String get closeAskRemember => 'Don\'t ask again';

  @override
  String get closeAskRememberHint =>
      'You can change this in Account → Preferences.';

  @override
  String get notifBackgroundTitle => 'File Browser Sync keeps syncing';

  @override
  String get notifBackgroundBody =>
      'The window was closed, but your files keep syncing. To stop for good, use \"Quit the app\" in the Account tab (or on the tray icon).';

  @override
  String notifProblemTitle(Object headline) {
    return 'File Browser Sync: $headline';
  }

  @override
  String get notifProblemBody => 'Open the app to see what happened.';

  @override
  String get notifSyncErrorTitle => 'Sync error';

  @override
  String get notifSyncErrorFolder => 'Folder';

  @override
  String get notifSyncErrorSomeFolder => 'a folder';

  @override
  String notifSyncErrorMany(Object count, Object folder) {
    return '$count sync errors in $folder';
  }

  @override
  String get placeholderSignInTitle => 'Couldn\'t download';

  @override
  String get placeholderSignInBody =>
      'Sign in to File Browser Sync (open the app) to download files that are only on the server.';

  @override
  String placeholderDownloadingTitle(Object name) {
    return 'Downloading $name';
  }

  @override
  String placeholderDownloadingBody(Object size) {
    return '$size — opens on its own when done.';
  }

  @override
  String placeholderNotVirtualTitle(Object name) {
    return 'Couldn\'t open \"$name\"';
  }

  @override
  String get placeholderNotVirtualBody =>
      'It isn\'t in a folder with virtual files on this computer.';

  @override
  String placeholderFailedTitle(Object name) {
    return 'Couldn\'t download \"$name\"';
  }

  @override
  String placeholderFailedBody(Object error) {
    return 'Check the connection to the server and try again. $error';
  }

  @override
  String get onDemandFolderNotHere => 'the folder isn\'t on this computer';

  @override
  String onDemandGoneFromServer(Object name) {
    return '\"$name\" is no longer on the server';
  }

  @override
  String get onDemandTimeout => 'the download took too long';

  @override
  String get shareOneTitle => 'Shared with you';

  @override
  String shareOneBody(Object owner, Object name) {
    return '$owner shared “$name” with you. Sync it to have it on this computer.';
  }

  @override
  String get shareManyTitle => 'Shared with you';

  @override
  String shareManyBody(Object count) {
    return '$count new items were shared with you. Sync the ones you want on this computer.';
  }

  @override
  String get shareViewOnWeb => 'View on the web';

  @override
  String get shareSync => 'Sync';

  @override
  String get trashQuotaTitle => 'Quota almost full';

  @override
  String trashQuotaBody(int files, String size, String used, String total) {
    String _temp0 = intl.Intl.pluralLogic(
      files,
      locale: localeName,
      other: '$files files deleted on this computer ($size) went',
      one: '1 file deleted on this computer ($size) went',
    );
    return '$_temp0 to the Trash, which still takes up your quota (using $used of $total). Empty the Trash to free up space.';
  }

  @override
  String get trashQuotaOpen => 'Open Trash';

  @override
  String get updateNotifTitle => 'New version of File Browser Sync';

  @override
  String updateNotifBody(Object version) {
    return 'Version $version is available.';
  }

  @override
  String get updateNotifAction => 'Update';

  @override
  String get updateDebOpened =>
      'The system installer opened with the package (saved in ~/Downloads). After installing, close and reopen the app.';

  @override
  String updateDebCancelled(Object name) {
    return 'The installation was cancelled or didn\'t succeed. The package is in ~/Downloads/$name.';
  }

  @override
  String updateDownloadFailed(Object error) {
    return 'Couldn\'t download. $error';
  }

  @override
  String get eventOnThisDevice => 'on this computer';

  @override
  String get eventOnServer => 'on the server';

  @override
  String eventItemFailed(Object item, Object where, Object error) {
    return 'Failed to sync $item $where: $error';
  }

  @override
  String eventDeleted(Object where) {
    return 'Deleted $where';
  }

  @override
  String get eventReceivedHere => 'Received on this computer';

  @override
  String get eventUpdatedOnServer => 'Updated on the server';

  @override
  String get eventSyncDone => 'Sync completed';

  @override
  String eventFolderError(Object item, Object where, Object error) {
    return 'Error syncing $item $where: $error';
  }

  @override
  String transferSending(Object done, Object total) {
    return 'Sending $done of $total';
  }

  @override
  String transferReceiving(Object done, Object total) {
    return 'Receiving $done of $total';
  }

  @override
  String transferFilesLeft(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files left',
      one: '1 file left',
    );
    return '$_temp0';
  }

  @override
  String syncBinaryMissing(Object binary, Object script) {
    return 'the sync component (data/$binary) isn\'t next to the app — reinstall the app. In development: run $script or set FBSYNC_SYNCTHING_BINARY.';
  }

  @override
  String get syncServerNoDeviceId =>
      'the server didn\'t report its sync Device ID';

  @override
  String get appTitle => 'File Browser Sync';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonClose => 'Close';

  @override
  String get commonTryAgain => 'Try again';

  @override
  String get commonLoading => 'Loading…';

  @override
  String get prefsTitle => 'Preferences';

  @override
  String get prefsStartOnLogin => 'Start with the system';

  @override
  String get prefsNotifyOnSyncError => 'Notify when syncing fails';

  @override
  String get prefsCloseWindow => 'When closing the window';

  @override
  String get prefsCloseAsk => 'Ask';

  @override
  String get prefsCloseBackground => 'Keep running in the background';

  @override
  String get prefsCloseQuit => 'Quit the app';

  @override
  String get prefsTheme => 'Theme';

  @override
  String get prefsThemeSystem => 'Automatic';

  @override
  String get prefsThemeLight => 'Light';

  @override
  String get prefsThemeDark => 'Dark';

  @override
  String get prefsLanguage => 'Language';

  @override
  String get prefsLanguageSystem => 'Automatic';

  @override
  String get prefsLanguagePt => 'Português';

  @override
  String get prefsLanguageEn => 'English';

  @override
  String get historyCannotOpenFileManager => 'Couldn\'t open the file manager.';

  @override
  String get historyOpenFolder => 'Open the folder';

  @override
  String get historyShowInFolder => 'Show in folder';

  @override
  String get historyRefreshTooltip => 'Refresh (F5)';

  @override
  String get syncErrorsTitle => 'Sync errors';

  @override
  String syncErrorsLoadFailed(String reason) {
    return 'Couldn\'t load this folder\'s errors. $reason';
  }

  @override
  String get syncErrorsEmpty => 'No sync errors in this folder.';

  @override
  String get syncErrorsWholeFolder => 'The whole folder';

  @override
  String syncErrorsOnThisComputer(String reason) {
    return 'On this computer: $reason';
  }

  @override
  String syncErrorsOnServer(String reason) {
    return 'On the server: $reason';
  }

  @override
  String historyRestored(String name) {
    return '\"$name\" restored.';
  }

  @override
  String get historyRestore => 'Restore';

  @override
  String historySetByAdmin(String rule) {
    return '$rule Set by the administrator.';
  }

  @override
  String historyVersionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versions',
      one: '1 version',
    );
    return '$_temp0';
  }

  @override
  String get trashTitle => 'Trash';

  @override
  String get trashPurgeTitle => 'Delete permanently?';

  @override
  String trashPurgeMessage(String name) {
    return '\"$name\" and all of its saved versions will be deleted permanently. This can\'t be undone.';
  }

  @override
  String get trashPurge => 'Delete permanently';

  @override
  String trashPurged(String name) {
    return '\"$name\" deleted permanently.';
  }

  @override
  String get trashEmptyTitle => 'Empty the trash?';

  @override
  String trashEmptyMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The $count files in the trash will be deleted',
      one: 'The file in the trash will be deleted',
    );
    return '$_temp0 permanently. This can\'t be undone. Old versions of files that still exist are kept.';
  }

  @override
  String get trashEmpty => 'Empty trash';

  @override
  String get trashEmptied => 'Trash emptied.';

  @override
  String trashLoadFailed(String reason) {
    return 'Couldn\'t load the trash. $reason';
  }

  @override
  String get trashEmptyState =>
      'The trash is empty. What you delete, on this computer or on the web, shows up here and can be restored.';

  @override
  String trashDeletedAgo(String ago) {
    return 'deleted $ago';
  }

  @override
  String get versionsRestoreTitle => 'Restore this version?';

  @override
  String versionsRestoreMessage(String path, String date) {
    return '\"$path\" goes back to the version from $date. The current content is kept in \"Previous versions\".';
  }

  @override
  String get versionsTitle => 'Previous versions';

  @override
  String versionsLoadFailed(String reason) {
    return 'Couldn\'t load the previous versions. $reason';
  }

  @override
  String get versionsEmptyFolder => 'No old versions kept in this folder.';

  @override
  String get versionsEmptyFile =>
      'This file has no previous versions yet. When it changes, the version from before is kept here.';

  @override
  String get versionsSearchHint => 'Search for a file';

  @override
  String versionsRule(String rule, String usage) {
    return '$rule $usage Set by the administrator. Deleted files also show up in the Trash.';
  }

  @override
  String get versionsNoMatch => 'No file with that name has old versions.';

  @override
  String get versionsDeletedFromFolder => 'Deleted from the folder';

  @override
  String versionsLatest(String ago) {
    return 'latest $ago';
  }

  @override
  String get conflictsCannotOpenFile =>
      'Couldn\'t open this file on this computer. It may still be arriving; try again in a moment.';

  @override
  String get conflictsEditedHere => 'Edited on this computer';

  @override
  String get conflictsEditedElsewhere => 'Edited elsewhere';

  @override
  String get conflictsKeepCopyTitle => 'Keep the conflicting copy?';

  @override
  String get conflictsKeepCurrentTitle => 'Keep the current version?';

  @override
  String conflictsKeepCopyMessage(String name) {
    return 'The conflicting copy becomes the current version of \"$name\". Today\'s current version is kept in \"Previous versions\".';
  }

  @override
  String conflictsKeepCurrentMessage(String name) {
    return 'The conflicting copy of \"$name\" leaves the folder and is kept in \"Previous versions\". The current version stays as it is.';
  }

  @override
  String get conflictsKeepCopy => 'Keep the copy';

  @override
  String get conflictsKeepCurrent => 'Keep the current version';

  @override
  String conflictsResolved(String name) {
    return 'Conflict on \"$name\" resolved.';
  }

  @override
  String get conflictsTitle => 'Conflicts';

  @override
  String conflictsLoadFailed(String reason) {
    return 'Couldn\'t load the conflicts. $reason';
  }

  @override
  String get conflictsEmpty => 'No conflicts in this folder.';

  @override
  String get conflictsIntro =>
      'The same file was changed in two places before syncing, so both versions were kept. Compare them and choose which one to keep.';

  @override
  String get conflictsCurrentVersion => 'Current version';

  @override
  String get conflictsOriginalMissing => 'The original file no longer exists.';

  @override
  String get conflictsCopy => 'Conflicting copy';

  @override
  String get conflictsCopyUnreadable => 'Couldn\'t read the copy.';

  @override
  String get conflictsKeepConflictingCopy => 'Keep the conflicting copy';

  @override
  String conflictsNewerBy(String later) {
    return 'Newer · $later';
  }

  @override
  String conflictsModifiedAt(String date) {
    return 'Modified $date';
  }

  @override
  String get conflictsOpen => 'Open';

  @override
  String get conflictsEmptyFile => 'Empty file';

  @override
  String conflictsLinesOnlyHere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines only in this version (highlighted)',
      one: '1 line only in this version (highlighted)',
      zero: 'No lines differ from the other version',
    );
    return '$_temp0';
  }

  @override
  String get activityTitle => 'Recent activity';

  @override
  String get activityProblemsOnly => 'Problems only';

  @override
  String get activityAllDays => 'All days';

  @override
  String get activityAllFolders => 'All folders';

  @override
  String get activityUnavailable =>
      'Can\'t follow the activity right now. It comes back on its own once this computer\'s sync is ready.';

  @override
  String get activityNoProblems => 'No problems recorded here. All good.';

  @override
  String get activityNoMatch => 'No activity with these filters.';

  @override
  String get activityEmpty =>
      'No activity in the last 14 days.\nChanges in synced folders show up here in real time.';

  @override
  String get activityFolder => 'Folder';

  @override
  String activityTimes(String text, int count) {
    return '$text · $count times';
  }

  @override
  String activityFromTo(String folder, String from, String to) {
    return '$folder · from $from to $to';
  }

  @override
  String activityCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count activities',
      one: '1 activity',
    );
    return '$_temp0';
  }

  @override
  String activityProblemCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count problems',
      one: '1 problem',
    );
    return '$_temp0';
  }

  @override
  String get activityToday => 'Today';

  @override
  String get activityYesterday => 'Yesterday';

  @override
  String activityWeekday(String day) {
    String _temp0 = intl.Intl.selectLogic(day, {
      '1': 'Monday',
      '2': 'Tuesday',
      '3': 'Wednesday',
      '4': 'Thursday',
      '5': 'Friday',
      '6': 'Saturday',
      'other': 'Sunday',
    });
    return '$_temp0';
  }

  @override
  String activityMonth(String month) {
    String _temp0 = intl.Intl.selectLogic(month, {
      '1': 'January',
      '2': 'February',
      '3': 'March',
      '4': 'April',
      '5': 'May',
      '6': 'June',
      '7': 'July',
      '8': 'August',
      '9': 'September',
      '10': 'October',
      '11': 'November',
      'other': 'December',
    });
    return '$_temp0';
  }

  @override
  String activityDate(String weekday, String day, String month) {
    return '$weekday, $month $day';
  }

  @override
  String activityDateWithYear(
    String weekday,
    String day,
    String month,
    String year,
  ) {
    return '$weekday, $month $day, $year';
  }

  @override
  String get activityDefaultFolder => 'Synced folder';

  @override
  String get conflictsResolveAll => 'Resolve all';

  @override
  String get conflictsBulkNewest => 'Keep the newest of each';

  @override
  String get conflictsBulkHere => 'Keep the ones edited on this computer';

  @override
  String get conflictsBulkElsewhere =>
      'Keep the ones edited elsewhere (server or another device)';

  @override
  String conflictsBulkConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Resolve $count conflicts?',
      one: 'Resolve 1 conflict?',
    );
    return '$_temp0';
  }

  @override
  String get conflictsBulkConfirmMessage =>
      'In each one, the chosen version stays and the other is kept as an old version of the file — nothing is lost.';

  @override
  String conflictsBulkSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count conflicts are left for you to choose: there is no way to tell where each version came from.',
      one: '1 conflict is left for you to choose: there is no way to tell where each version came from.',
    );
    return '$_temp0';
  }

  @override
  String get conflictsBulkNone =>
      'No conflict can be resolved this way: there is no way to tell where each version came from.';

  @override
  String conflictsBulkDone(int done, int total) {
    return '$done of $total conflicts resolved.';
  }

  @override
  String get conflictsKeepDeleted => 'Leave it deleted';

  @override
  String get conflictsKeepDeletedTitle => 'Leave it deleted?';

  @override
  String conflictsKeepDeletedMessage(String name) {
    return '\"$name\" stays deleted. The conflicting copy goes to the Trash, where it can still be restored.';
  }

  @override
  String get conflictsRestoreCopy => 'Restore the copy';

  @override
  String get conflictsRestoreCopyTitle => 'Restore the copy?';

  @override
  String conflictsRestoreCopyMessage(String name) {
    return 'The conflicting copy goes back into the folder as \"$name\".';
  }

  @override
  String trashEmptying(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Emptying the trash ($count files)… With many files it can take a few minutes.',
      one: 'Emptying the trash…',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersDownloadedAgain(String name) {
    return '\"$name\" will be downloaded to this computer again.';
  }

  @override
  String syncFoldersServerOnlyNothingHere(String name) {
    return '\"$name\" stays on the server only; it won\'t be downloaded here.';
  }

  @override
  String syncFoldersChangeFailed(String name, String error) {
    return 'Couldn\'t change \"$name\". $error';
  }

  @override
  String syncFoldersNotDownloadedTitle(String name) {
    return '\"$name\" won\'t be downloaded here anymore';
  }

  @override
  String syncFoldersCopyStaysNotOnServer(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count of its files exist only on this computer (they haven\'t reached the server yet), so the copy here stays.',
      one: '1 of its files exists only on this computer (it hasn\'t reached the server yet), so the copy here stays.',
    );
    return '$_temp0';
  }

  @override
  String get syncFoldersGotIt => 'Got it';

  @override
  String syncFoldersServerOnlyTitle(String name) {
    return '\"$name\" stays on the server only';
  }

  @override
  String syncFoldersFreeSpaceOffer(String size) {
    return 'It won\'t be downloaded to this computer anymore. The copy here ($size) is all on the server already — it can be deleted from this computer to free up space. Nothing changes on the server or on your other devices.';
  }

  @override
  String get syncFoldersKeepCopy => 'Keep the copy';

  @override
  String get syncFoldersDeleteLocalCopy => 'Delete the copy here';

  @override
  String syncFoldersFreed(String size, String name) {
    return '$size freed. \"$name\" is still on the server.';
  }

  @override
  String syncFoldersDeleteLocalCopyFailed(String name) {
    return 'Couldn\'t delete the copy of \"$name\" — a file may be open in another program. Close it and try again.';
  }

  @override
  String get syncFoldersUseLocalTitle => 'Use local files in this folder?';

  @override
  String get syncFoldersUseVirtualTitle => 'Use virtual files in this folder?';

  @override
  String syncFoldersUseLocalBody(String name) {
    return 'Every file in \"$name\" will be downloaded to this computer. The \".fbsync\" placeholders go away.';
  }

  @override
  String get syncFoldersUseVirtualBody =>
      'What\'s already on this computer stays here. Files that aren\'t appear as \"name.fbsync\", taking no space, and are downloaded when you open them. To free up space, use \"Free up space\" on a file or subfolder in the list.';

  @override
  String get syncFoldersDownloadAll => 'Download all';

  @override
  String get syncFoldersUseVirtual => 'Use virtual files';

  @override
  String syncFoldersDownloading(String name) {
    return 'Downloading \"$name\"…';
  }

  @override
  String syncFoldersPinned(String name) {
    return '\"$name\" always stays on this computer; downloading what\'s missing.';
  }

  @override
  String syncFoldersUnpinned(String name) {
    return 'What\'s already here stays; new files in \"$name\" will only be downloaded when you open them.';
  }

  @override
  String syncFoldersNothingHere(String name) {
    return 'Nothing from \"$name\" was on this computer.';
  }

  @override
  String get syncFoldersWentToServerTrash => 'Moved to the server\'s Trash.';

  @override
  String get syncFoldersFilesBack => 'The files are back here.';

  @override
  String syncFoldersOneStayed(String name) {
    return '\"$name\" stayed: the copy here hasn\'t reached the server yet.';
  }

  @override
  String syncFoldersManyStayed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count files stayed: the copy here hasn\'t reached the server yet.',
      one: '1 file stayed: the copy here hasn\'t reached the server yet.',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersOpenFailed(String path) {
    return 'Couldn\'t open the folder. It\'s at $path.';
  }

  @override
  String syncFoldersTrashTitle(String name) {
    return 'Move \"$name\" to the Trash?';
  }

  @override
  String get syncFoldersTrashBody =>
      'It leaves this computer and your other devices. You can restore it from the Trash whenever you want.';

  @override
  String get syncFoldersMoveToTrash => 'Move to Trash';

  @override
  String syncFoldersDeleteFolderFailed(String error) {
    return 'Couldn\'t delete the folder. $error';
  }

  @override
  String syncFoldersDeleteFileFailed(String error) {
    return 'Couldn\'t delete the file. $error';
  }

  @override
  String syncFoldersWentToTrash(String name) {
    return '\"$name\" was moved to the Trash.';
  }

  @override
  String get syncFoldersOpenTrash => 'Open Trash';

  @override
  String get syncFoldersRemoveTitle => 'Remove the folder from syncing?';

  @override
  String syncFoldersRemoveSharedBody(String path, String owner) {
    return 'The folder \"$path\", from $owner, stops syncing on this computer. No file is deleted: it stays in your files on the server, as $owner\'s folder.';
  }

  @override
  String syncFoldersRemoveBody(String name) {
    return '\"$name\" leaves your account\'s syncing — and with it every device of yours, not just this computer. No file is deleted: the copy here and the one on the server stay where they are, they just stop updating each other. For this computer alone, use \"Stop syncing on this computer\".';
  }

  @override
  String syncFoldersRemoveOnDemandBody(String name) {
    return '\"$name\" leaves your account\'s syncing — and with it every device of yours, not just this computer. No file is deleted: the copy here and the one on the server stay where they are, they just stop updating each other. For this computer alone, use \"Stop syncing on this computer\". The \".fbsync\" placeholders leave this computer; what was already downloaded stays.';
  }

  @override
  String get syncFoldersRemoveSync => 'Remove the folder from syncing';

  @override
  String syncFoldersSyncsAgain(String name) {
    return '\"$name\" syncs again.';
  }

  @override
  String syncFoldersNowIgnored(String name) {
    return '\"$name\" is now ignored.';
  }

  @override
  String get syncFoldersUndo => 'Undo';

  @override
  String syncFoldersIgnoreNotSaved(String error) {
    return 'Folder created, but the list of ignored items wasn\'t saved. $error';
  }

  @override
  String syncFoldersLocalInUse(String path) {
    return 'This computer folder already syncs, or is inside or around one that does ($path). Choose another one.';
  }

  @override
  String syncFoldersCreateFailed(String error) {
    return 'Couldn\'t create the folder. $error';
  }

  @override
  String get syncFoldersAdd => 'Sync folder';

  @override
  String get syncFoldersAddTooltip => 'Sync folder (Ctrl+N)';

  @override
  String get syncFoldersPrepareFailed =>
      'Syncing on this computer couldn\'t start. Try again; if it keeps happening, close and reopen the app.';

  @override
  String syncFoldersLoadFailed(String error) {
    return 'Couldn\'t load the folders. $error';
  }

  @override
  String get syncFoldersEmpty =>
      'No folder synced on this computer yet.\nPick a folder here and where it lives on the server; from then on the two stay the same on their own. What your account already has, on another device, is under \"Other devices\".';

  @override
  String get syncFoldersEmptyAction => 'Pick a folder to sync';

  @override
  String get syncFoldersQuotaFull =>
      'Quota full: what you add or change on this computer waits until there\'s space. Deleting still works — it goes to the Trash; empty it (Trash tab) to free up space.';

  @override
  String syncFoldersPendingDeletes(String count) {
    return 'You deleted $count files that are only on the server. Delete them on the server too (they go to the Trash)?';
  }

  @override
  String get syncFoldersRestore => 'Restore';

  @override
  String get syncFoldersDeleteOnServer => 'Delete on server';

  @override
  String get syncFoldersChecking => 'Checking…';

  @override
  String get syncFoldersResumeAll => 'Resume all syncing';

  @override
  String get syncFoldersPauseAll => 'Pause all syncing';

  @override
  String get syncFoldersRefreshTooltip => 'Refresh (F5)';

  @override
  String get syncFoldersOpenLocal => 'Open the folder on this computer';

  @override
  String get syncFoldersMenuConflicts => 'Conflicts';

  @override
  String get syncFoldersNone => 'none';

  @override
  String get syncFoldersMenuErrors => 'Sync errors';

  @override
  String get syncFoldersHasErrors => 'errors';

  @override
  String get syncFoldersMenuVersions => 'Previous versions';

  @override
  String get syncFoldersIgnoredItems => 'Ignored items';

  @override
  String get syncFoldersUseLocal => 'Use local files (download all)';

  @override
  String get syncFoldersResume => 'Resume';

  @override
  String get syncFoldersPause => 'Pause';

  @override
  String get syncFoldersStopHere => 'Stop syncing on this computer';

  @override
  String get syncFoldersOnThisComputer => 'On this computer';

  @override
  String get syncFoldersOnServer => 'On the server';

  @override
  String get syncFoldersCanEditHint => 'You can change the files';

  @override
  String get syncFoldersReadOnlyHint =>
      'Changes made on this computer don\'t go to the server';

  @override
  String syncFoldersCanEditFrom(String owner) {
    return 'Can edit · from $owner';
  }

  @override
  String syncFoldersReadOnlyFrom(String owner) {
    return 'Read-only · from $owner';
  }

  @override
  String get syncFoldersMode => 'Mode';

  @override
  String get syncFoldersVirtualHint => 'Only what you open is downloaded';

  @override
  String get syncFoldersVirtualFiles => 'Virtual files';

  @override
  String get syncFoldersNotDownloadedHere => 'Not downloaded to this computer';

  @override
  String syncFoldersSubfoldersServerOnly(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count subfolders on the server only',
      one: '1 subfolder on the server only',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersIgnoreRules(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rules in Ignored items',
      one: '1 rule in Ignored items',
    );
    return '$_temp0';
  }

  @override
  String get syncFoldersSomeNotSynced => 'Some items don\'t sync';

  @override
  String get syncFoldersSeeErrorDetails => 'See error details';

  @override
  String get syncFoldersResolveConflicts => 'Resolve conflicts';

  @override
  String get syncFoldersProgress => 'Sync progress';

  @override
  String get syncFoldersMoreOptions => 'More options';

  @override
  String syncFoldersTreeFailed(String error) {
    return 'Couldn\'t list the files in this folder. $error';
  }

  @override
  String get syncFoldersNoFiles => 'No files here.';

  @override
  String syncFoldersAllIgnored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'All $count files are ignored',
      one: 'The only file is ignored',
    );
    return '$_temp0';
  }

  @override
  String syncFoldersSomeIgnored(String ignored, String files) {
    return '$ignored of $files files ignored';
  }

  @override
  String get syncFoldersManage => 'Manage';

  @override
  String get syncFoldersRevealFailed => 'Couldn\'t open the file manager.';

  @override
  String syncFoldersNodeOptionsIgnored(String name) {
    return 'Options for $name (ignored)';
  }

  @override
  String syncFoldersNodeOptions(String name) {
    return 'Options for $name';
  }

  @override
  String get syncFoldersDownloadHere => 'Download to this computer';

  @override
  String get syncFoldersUnpin => 'Stop always keeping here';

  @override
  String get syncFoldersPin => 'Always keep on this computer';

  @override
  String get syncFoldersPinnedByParent =>
      'The folder above already always stays here';

  @override
  String get syncFoldersUnpinHint => 'Only what you open is downloaded again';

  @override
  String get syncFoldersPinHint => 'Downloads everything and works offline';

  @override
  String get syncFoldersFreeSpace => 'Free up space';

  @override
  String get syncFoldersFreeSpaceFolderHint =>
      'The files become virtual; they open with a double click';

  @override
  String get syncFoldersFreeSpaceFileHint =>
      'Becomes a virtual file; opens with a double click';

  @override
  String get syncFoldersDontDownloadHere => 'Don\'t download to this computer';

  @override
  String get syncFoldersExcludedByParent =>
      'The folder above is already on the server only';

  @override
  String get syncFoldersDownloadHereHint => 'Comes back to this computer';

  @override
  String get syncFoldersDontDownloadHereHint =>
      'Stays on the server and your other devices';

  @override
  String get syncFoldersReveal => 'Show in folder';

  @override
  String get syncFoldersOnAllDevices => 'On all devices';

  @override
  String get syncFoldersUnignore => 'Sync again';

  @override
  String get syncFoldersIgnore => 'Ignore';

  @override
  String get syncFoldersUnignoreHint => 'Syncs again on all devices';

  @override
  String get syncFoldersIgnoreHint => 'Doesn\'t sync on any device';

  @override
  String get syncFoldersAlwaysHere => 'Always on this computer';

  @override
  String get syncFoldersServerOnly => 'Server only';

  @override
  String get syncFoldersIgnored => 'Ignored';

  @override
  String get syncFoldersIgnoreHelp =>
      'One item per line. Examples: *.tmp ignores every .tmp file; node_modules leaves that folder out wherever it is.';

  @override
  String get syncFoldersSave => 'Save';

  @override
  String get syncFoldersStopHereTitle => 'Stop syncing on this computer?';

  @override
  String syncFoldersStopHereBody(String name) {
    return '\"$name\" stops syncing on this computer and goes back to the list of folders on your other devices. No file is deleted — not the ones already here, not the server\'s, not those on your other devices.';
  }

  @override
  String syncFoldersStopHereOnDemandBody(String name) {
    return '\"$name\" stops syncing on this computer and goes back to the list of folders on your other devices. No file is deleted — not the ones already here, not the server\'s, not those on your other devices. The \".fbsync\" placeholders leave this computer; what was already downloaded stays.';
  }

  @override
  String get syncFoldersStopHereConfirm => 'Stop here';

  @override
  String syncFoldersStopHereDone(String name) {
    return '\"$name\" no longer syncs on this computer.';
  }

  @override
  String get syncFoldersNoneHereYet => 'No folder synced on this computer yet.';

  @override
  String syncFoldersStoppedHere(String reason) {
    return 'Stopped on this computer: $reason';
  }

  @override
  String get stateIdle => 'Up to date';

  @override
  String get stateScanning => 'Checking for changes';

  @override
  String get stateScanWaiting => 'Waiting to check';

  @override
  String get stateSyncPreparing => 'Preparing to sync';

  @override
  String get stateSyncWaiting => 'Waiting to sync';

  @override
  String get stateSyncing => 'Syncing';

  @override
  String get stateError => 'Error';

  @override
  String get stateDiskMissing => 'Disk missing';

  @override
  String get stateQuotaFull => 'Quota full';

  @override
  String get statePaused => 'Paused';

  @override
  String stateFileErrors(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files with errors',
      one: '1 file with an error',
    );
    return '$_temp0';
  }

  @override
  String stateConflicts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count conflicts',
      one: '1 conflict',
    );
    return '$_temp0';
  }

  @override
  String get stateChecking => 'Checking status…';

  @override
  String get stateUnavailable => 'Status unavailable';

  @override
  String get stateServerUnreachable => 'Not connected to the server';

  @override
  String get panelShowDetails => 'Show details';

  @override
  String get panelHideDetails => 'Hide details';

  @override
  String get updateBannerLater => 'Later';

  @override
  String updateBannerDownloading(String version) {
    return 'Downloading version $version…';
  }

  @override
  String updateBannerDownloadingPct(String version, int percent) {
    return 'Downloading version $version… $percent%';
  }

  @override
  String updateBannerInstalling(String version) {
    return 'Installing version $version. The app will close and reopen on the new version by itself.';
  }

  @override
  String updateBannerInstalled(String version) {
    return 'Version $version installed. Restart the app to use it.';
  }

  @override
  String get updateBannerRestartNow => 'Restart now';

  @override
  String updateBannerAvailable(String version) {
    return 'New version $version available.';
  }

  @override
  String get updateBannerUpdate => 'Update';

  @override
  String get shellSyncFolder => 'Sync folder';

  @override
  String get shellSyncFolderTooltip => 'Sync folder (Ctrl+N)';

  @override
  String get shellTabSync => 'Sync';

  @override
  String get shellTabActivity => 'Activity';

  @override
  String get shellTabTrash => 'Trash';

  @override
  String get shellTabAccount => 'Account';

  @override
  String get loginWrongCredentials => 'Wrong username or password.';

  @override
  String get loginCannotConnect =>
      'Could not connect. Check the address you typed and your connection.';

  @override
  String get loginNotThisServer =>
      'There is no File Browser Sync at this address. Check that it is right.';

  @override
  String get loginSubtitle => 'Access and sync your files';

  @override
  String get loginServer => 'Server address';

  @override
  String get loginServerHint => 'https://cloud.myhome.com';

  @override
  String get loginUser => 'Username';

  @override
  String get loginPassword => 'Password';

  @override
  String get loginShowPassword => 'Show password';

  @override
  String get loginHidePassword => 'Hide password';

  @override
  String get loginRequired => 'Required';

  @override
  String get loginRemember => 'Stay signed in';

  @override
  String get loginSubmit => 'Sign in';

  @override
  String get loginOpeningSession => 'Opening your session…';

  @override
  String loginOpeningAt(String server) {
    return 'at $server';
  }

  @override
  String get loginServerSlow => 'The server is taking a while to respond.';

  @override
  String loginRestoreUnreachable(String server) {
    return 'Could not connect to $server. Your session is still saved.';
  }

  @override
  String get accountLogoutTitle => 'Sign out?';

  @override
  String get accountLogoutBody =>
      'This computer stops syncing until you sign in again. No files are deleted, here or on the server.';

  @override
  String get accountLogout => 'Sign out';

  @override
  String get accountQuitTitle => 'Quit File Browser Sync?';

  @override
  String get accountQuitBody =>
      'This computer stops syncing until you open the app again. To just hide the window and keep syncing, close the window with the ×.';

  @override
  String accountAutostartFailed(String error) {
    return 'Could not change \"Start with the system\". $error';
  }

  @override
  String get accountEngineTitle => 'Sync on this computer';

  @override
  String get accountEngineStatus => 'Status';

  @override
  String get accountEngineNotStarted => 'Not started';

  @override
  String get accountEngineActive => 'Active';

  @override
  String get accountEngineStarting => 'Starting…';

  @override
  String get accountEngineFailedHelp =>
      'Sync on this computer could not start. Close and reopen the app; if it keeps happening, the technical details below help diagnose it.';

  @override
  String get accountDevicesLoadFailed => 'Could not load the devices';

  @override
  String get accountDevicesEmpty => 'No paired devices yet.';

  @override
  String accountThisComputer(String name) {
    return '$name (this computer)';
  }

  @override
  String accountDevicePairedOn(String date) {
    return 'Paired on $date';
  }

  @override
  String get accountDevicesTitle => 'Paired devices';

  @override
  String get accountDevicesAndroidNote =>
      'The Android app uploads and downloads files straight through the server, so it doesn\'t show up in this list.';

  @override
  String get accountSpaceTitle => 'Storage';

  @override
  String get accountQuotaFullHelp =>
      'With the quota full, whatever you add or change in the folders waits until there is room; deleting still works. To free space, delete what you don\'t need and empty the Trash (Trash tab).';

  @override
  String get accountRetentionTitle => 'Old versions and trash';

  @override
  String accountRetentionUsage(String usage, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deleted files',
      one: '1 deleted file',
    );
    return '$usage $_temp0 in the trash. Set by the administrator.';
  }

  @override
  String get accountTechnicalDetails => 'Technical details';

  @override
  String get accountDeviceId => 'This computer\'s ID';

  @override
  String get accountStartError => 'Startup error';

  @override
  String get newFolderPickLocalTitle => 'Choose the folder on this computer';

  @override
  String newFolderServerSize(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return 'The server folder has $size in $_temp0.';
  }

  @override
  String newFolderServerSizePartial(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return 'The server folder has more than $size (more than $_temp0).';
  }

  @override
  String get newFolderHintEmpty =>
      'Type the folder name: if it already exists there, it is used; otherwise it is created.';

  @override
  String get newFolderHintChecking => 'Checking on the server…';

  @override
  String get newFolderHintExists =>
      'Existing folder on the server: the contents of both sides will be merged.';

  @override
  String get newFolderHintWillCreate => 'It will be created on the server.';

  @override
  String get newFolderHintIsFile =>
      'A file with that name already exists on the server.';

  @override
  String get newFolderHintHoldsSynced =>
      'A synced folder already sits inside this one. Choose another name.';

  @override
  String get newFolderHintSynced =>
      'That folder (or a folder inside it) is already synced.';

  @override
  String get newFolderIntro =>
      'The folder on this computer and the one on the server will have the same contents, and every change goes to the other side on its own.';

  @override
  String get newFolderOnThisComputer => 'On this computer';

  @override
  String get newFolderChooseLocal => 'Choose folder…';

  @override
  String get newFolderChangeLocal => 'Change…';

  @override
  String get newFolderNoLocal => 'No folder chosen';

  @override
  String get newFolderOnServer => 'On the server';

  @override
  String get newFolderServerFolder => 'Folder name on the server';

  @override
  String get newFolderServerFolderHint => 'e.g. Projects';

  @override
  String get newFolderServerLocation => 'Location on the server';

  @override
  String newFolderServerIn(String place) {
    return 'Location: $place';
  }

  @override
  String get newFolderServerRoot => 'your files (top level)';

  @override
  String get newFolderBrowse => 'Choose location…';

  @override
  String get newFolderMode => 'Mode';

  @override
  String get newFolderThisDevice => 'computer';

  @override
  String get newFolderFilesHere => 'Files on this computer';

  @override
  String get newFolderLocalFiles => 'Local files';

  @override
  String get newFolderVirtualFiles => 'Virtual files';

  @override
  String get newFolderVirtualHelp =>
      'Files show up here without taking space (as \"name.fbsync\") and are downloaded when you double-click one. Whatever you create or open here syncs normally.';

  @override
  String get newFolderLocalHelp =>
      'Every file in the folder is downloaded to this computer and works offline.';

  @override
  String get newFolderAdvanced => 'Advanced options';

  @override
  String get newFolderLabel => 'Name in the list';

  @override
  String get newFolderLabelHelp =>
      'How the folder shows up in the app\'s list. By default, the same name as the server folder.';

  @override
  String get newFolderIgnored => 'Ignored items (optional)';

  @override
  String get newFolderIgnoredHelp =>
      'One item per line. Examples: *.tmp ignores every .tmp file; node_modules leaves that folder out wherever it is. You can change this later from the folder\'s ⋮ menu.';

  @override
  String get newFolderMissingLocal => 'Choose the folder on this computer.';

  @override
  String get newFolderMissingServer => 'Choose the folder on the server.';

  @override
  String get newFolderSubmit => 'Sync';

  @override
  String get newFolderNameEmpty => 'Type a name for the folder.';

  @override
  String get newFolderNameSlash => 'The name can\'t contain \"/\".';

  @override
  String get pickerHome => 'Home';

  @override
  String get pickerEmpty => 'No folders in here.';

  @override
  String pickerSharedCanEdit(String owner) {
    return 'Shared by $owner · Can edit';
  }

  @override
  String pickerSharedCanView(String owner) {
    return 'Shared by $owner · Can view';
  }

  @override
  String get pickerAlreadySynced => 'Already synced';

  @override
  String get pickerNewFolderName => 'New folder name';

  @override
  String get pickerCreate => 'Create';

  @override
  String get pickerNewFolderHere => 'New folder here';

  @override
  String get pickerThisSynced =>
      'This folder is already synced: another sync cannot go inside it.';

  @override
  String get pickerUseThis => 'Use this folder';

  @override
  String pickerUse(String name) {
    return 'Use \"$name\"';
  }

  @override
  String get otherDevicesTitle => 'In your account, on other devices';

  @override
  String otherDevicesLoadFailed(String error) {
    return 'Your account\'s folders could not be listed. $error';
  }

  @override
  String otherDevicesPickFolder(String name) {
    return 'Choose where to keep \"$name\" on this computer.';
  }

  @override
  String otherDevicesDone(String name) {
    return '\"$name\" now syncs on this computer.';
  }

  @override
  String otherDevicesFailed(String name, String error) {
    return '\"$name\" could not be synced on this computer. $error';
  }

  @override
  String otherDevicesAdoptTitle(String name) {
    return 'Sync \"$name\" on this computer';
  }

  @override
  String get otherDevicesAdoptLocalHint =>
      'Path of the folder on this computer';

  @override
  String get otherDevicesAdoptLocalMissing =>
      'That folder doesn\'t exist on this computer.';

  @override
  String get otherDevicesAdoptSubmit => 'Sync here';

  @override
  String get accountAppVersion => 'App version';

  @override
  String get loginPlainHttpWarning =>
      'Not encrypted: the password would cross the open internet. Use https://.';

  @override
  String get pickFolderUnavailable =>
      'This system\'s folder picker did not open. Type the folder\'s path:';

  @override
  String get pickFolderUse => 'Use this folder';
}
