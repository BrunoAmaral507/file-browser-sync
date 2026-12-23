// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get bgFailureTitle => 'Syncing is not happening';

  @override
  String bgFailureBody(int count) {
    return 'The last $count attempts failed. Open the app to sign in again or check the server.';
  }

  @override
  String bgFailureBodyWithReason(int count, String reason) {
    return 'The last $count attempts failed. Last error: $reason';
  }

  @override
  String get bgChannelName => 'Syncing problems';

  @override
  String get bgChannelDescription =>
      'Warns when background syncing fails repeatedly.';

  @override
  String get engineFolderMissing => 'Local folder not found.';

  @override
  String engineServerReadFailed(String error) {
    return 'Could not read the folder on the server: $error';
  }

  @override
  String engineCaseClash(String names) {
    return 'Names that differ only in upper and lower case cannot sit together on the phone: $names. Rename one of them.';
  }

  @override
  String get engineStorageChanged =>
      'The phone folder is not the one that was syncing here: it may be another SD card, or it was deleted and made again. Nothing was changed. If it is the right folder, tap ⋮, Stop syncing on this phone, and choose the folder again in Other devices.';

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonRetry => 'Try again';

  @override
  String get commonBack => 'Back';

  @override
  String get commonOptions => 'Options';

  @override
  String get commonNotNow => 'Not now';

  @override
  String get commonContinue => 'Continue';

  @override
  String get commonOpen => 'Open';

  @override
  String get commonRefresh => 'Refresh';

  @override
  String get commonAllow => 'Allow';

  @override
  String get drawerOpen => 'Open menu';

  @override
  String get navFiles => 'Files';

  @override
  String get navServerFiles => 'Server files';

  @override
  String get navTrash => 'Trash';

  @override
  String get navSync => 'Other devices';

  @override
  String get navAccount => 'My account';

  @override
  String get accountTitle => 'My account';

  @override
  String get accountLogout => 'Sign out';

  @override
  String get accountLogoutTitle => 'Sign out?';

  @override
  String accountLogoutMessage(String username) {
    return 'You will sign out of \"$username\" on this phone. The photo backup and the synced folders stop until you sign in again.';
  }

  @override
  String get accountLogoutConfirm => 'Sign out';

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
  String get filesRoot => 'Server files';

  @override
  String filesOpening(String name) {
    return 'Opening $name';
  }

  @override
  String filesNoAppToOpen(String name) {
    return 'No app on this phone opens \"$name\".';
  }

  @override
  String filesCannotOpen(String name) {
    return 'Could not open \"$name\".';
  }

  @override
  String filesCannotDownload(String name, String error) {
    return 'Could not download \"$name\". $error';
  }

  @override
  String filesLoadFailed(String error) {
    return 'Could not open this folder. $error';
  }

  @override
  String get filesEmpty => 'This folder is empty.';

  @override
  String filesSharedBy(String owner) {
    return 'Shared by $owner';
  }

  @override
  String filesChangedHere(String name) {
    return 'You changed \"$name\" on this phone.';
  }

  @override
  String get filesChangedHereHint =>
      'The copy opened here is temporary. Without sending it, the change doesn\'t reach the server or your other devices.';

  @override
  String get filesSendBack => 'Send to the server';

  @override
  String filesSendBackDone(String name) {
    return '\"$name\" was updated on the server.';
  }

  @override
  String filesSendBackFailed(String name, String error) {
    return '\"$name\" could not be sent. $error';
  }

  @override
  String shareOneBody(String owner, String name) {
    return '$owner shared “$name” with you.';
  }

  @override
  String shareManyBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new items were shared with you.',
      one: '1 new item was shared with you.',
    );
    return '$_temp0';
  }

  @override
  String get shareOpen => 'View';

  @override
  String get ignoredTitle => 'Ignored items';

  @override
  String get ignoredAdvanced => 'Advanced options';

  @override
  String get ignoredHelp =>
      'One item per line. Examples: *.tmp ignores every .tmp file; node_modules leaves that folder out wherever it is. It applies to the folder on every device. Nothing is deleted: what is ignored just stops syncing.';

  @override
  String get ignoredLabel => 'Ignored items';

  @override
  String ignoredBadLine(String line) {
    return 'The phone does not understand this line: $line';
  }

  @override
  String get ignoredSave => 'Save';

  @override
  String ignoreUnsupported(String line) {
    return 'The Ignored items line \"$line\" does not work on the phone, so this folder does not sync here until it is changed. Nothing was sent or deleted.';
  }

  @override
  String get conflictsTitle => 'Conflicts';

  @override
  String get conflictsIntro =>
      'The same file was changed in two places before syncing, so both versions were kept. Choose which one stays.';

  @override
  String get conflictsEmpty => 'No conflicts in this folder.';

  @override
  String get conflictsCurrent => 'Current version';

  @override
  String get conflictsCopy => 'Conflicting copy';

  @override
  String get conflictsMissing => 'The original file no longer exists.';

  @override
  String get conflictsUnreadable => 'The copy could not be read.';

  @override
  String conflictsSide(String date, String size) {
    return 'Changed $date · $size';
  }

  @override
  String get conflictsKeepCurrent => 'Keep the current one';

  @override
  String get conflictsKeepCopy => 'Keep the copy';

  @override
  String get conflictsKeepCurrentTitle => 'Keep the current version?';

  @override
  String get conflictsKeepCopyTitle => 'Keep the conflicting copy?';

  @override
  String conflictsKeepCurrentMessage(String name) {
    return 'The conflicting copy of \"$name\" leaves the folder and is kept in Old versions. The current version stays as it is.';
  }

  @override
  String conflictsKeepCopyMessage(String name) {
    return 'The conflicting copy becomes the current version of \"$name\". What is current now is kept in Old versions.';
  }

  @override
  String conflictsResolved(String name) {
    return 'Conflict in \"$name\" resolved.';
  }

  @override
  String get versionsTitle => 'Old versions';

  @override
  String get versionsEmpty =>
      'No old versions in this folder. They appear when a file is changed or deleted.';

  @override
  String get versionsSearch => 'Search by name';

  @override
  String get versionsNoMatch => 'No file with that name.';

  @override
  String versionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versions',
      one: '1 version',
    );
    return '$_temp0';
  }

  @override
  String get versionsDeleted => 'deleted from the folder';

  @override
  String get versionsRestoreTitle => 'Restore this version?';

  @override
  String versionsRestoreMessage(String name, String date) {
    return '\"$name\" goes back to how it was on $date. What is there now is kept as an old version.';
  }

  @override
  String versionsRestored(String name) {
    return '\"$name\" restored.';
  }

  @override
  String get loginSubtitle => 'Sign in with your server account.';

  @override
  String get loginServerLabel => 'Server address';

  @override
  String get loginServerRequired => 'Enter the server address.';

  @override
  String get loginUserLabel => 'Username';

  @override
  String get loginUserRequired => 'Enter the username.';

  @override
  String get loginPasswordLabel => 'Password';

  @override
  String get loginShowPassword => 'Show password';

  @override
  String get loginHidePassword => 'Hide password';

  @override
  String get loginPasswordRequired => 'Enter the password.';

  @override
  String get loginSubmit => 'Sign in';

  @override
  String get loginBadCredentials => 'Wrong username or password.';

  @override
  String get loginCannotConnect =>
      'Could not connect. Check the address you typed and your connection.';

  @override
  String get loginNotThisServer =>
      'There is no File Browser Sync at this address. Check that it is right.';

  @override
  String get loginOpening => 'Opening your session…';

  @override
  String loginOpeningAt(String server) {
    return 'at $server';
  }

  @override
  String get loginSlowServer => 'The server is taking a while to answer.';

  @override
  String get loginReopenHint =>
      'Check your network. Meanwhile, the background backup keeps trying on its own.';

  @override
  String get loginOtherAccount => 'Sign in with another account';

  @override
  String sessionReopenFailed(String server) {
    return 'Could not connect to $server. Your session is still saved.';
  }

  @override
  String get loginPlainHttpWarning =>
      'Not encrypted: the password would cross the open internet. Use https://.';

  @override
  String get phoneTitle => 'Files';

  @override
  String get phoneEmpty =>
      'No folder synced on this phone yet.\n\nWhat you sync here stays available with no internet. The folders in your account that aren\'t here are under Other devices.';

  @override
  String get phoneFolderEmpty => 'No file in this folder, on this phone.';

  @override
  String phoneFolderLoadFailed(String error) {
    return 'This phone folder could not be read. $error';
  }

  @override
  String get phoneNeedsAccess =>
      'To show this folder\'s files, the app needs access to all files on the phone.';

  @override
  String phoneOpenFolder(String name) {
    return 'Open \"$name\" on this phone';
  }

  @override
  String get phoneStopHere => 'Stop syncing on this phone';

  @override
  String get phoneStopHereTitle => 'Stop syncing on this phone?';

  @override
  String phoneStopHereMessage(String name) {
    return '\"$name\" stops syncing on this phone and goes back to Other devices. No file is deleted — not the ones already here, not the server\'s, not those on your other devices.';
  }

  @override
  String get phoneStopHereConfirm => 'Stop here';

  @override
  String phoneStopHereDone(String name) {
    return '\"$name\" no longer syncs on this phone.';
  }

  @override
  String get phoneRemoveFromServer => 'Remove the folder from syncing';

  @override
  String phoneItemOptions(String name) {
    return 'Options for \"$name\"';
  }

  @override
  String get phoneRename => 'Rename';

  @override
  String get phoneNewName => 'New name';

  @override
  String get phoneRenameInvalid =>
      'Use a name without \"/\" that does not start with a dot.';

  @override
  String phoneRenameExists(String name) {
    return '\"$name\" already exists here.';
  }

  @override
  String get phoneDelete => 'Delete';

  @override
  String phoneDeleteTitle(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get phoneDeleteFileMessage =>
      'It leaves this phone and the server, where it stays in the Lixeira (Trash).';

  @override
  String get phoneDeleteFolderMessage =>
      'The folder leaves this phone with everything in it, and the server too, where the files stay in the Lixeira (Trash).';

  @override
  String phoneActionFailed(String name) {
    return 'Could not do it: $name';
  }

  @override
  String get phoneNestedTitle => 'This folder already syncs';

  @override
  String phoneNestedMessage(String name) {
    return 'It is inside \"$name\" (or holds it), which already syncs on this phone. Everything in it already reaches the server through \"$name\". Two syncs over the same folder would send every file to two places, and a deletion would come back through the other.';
  }

  @override
  String get phoneNestedOk => 'Got it';

  @override
  String get phoneAdd => 'Add';

  @override
  String get phoneNewFolder => 'New folder';

  @override
  String get phoneNewFile => 'New file';

  @override
  String get phoneNewFileDefault => 'New file.txt';

  @override
  String get phoneCreate => 'Create';

  @override
  String get phoneCopying => 'Copying into the folder…';

  @override
  String get phoneCopyFiles => 'Copy files here';

  @override
  String get phoneCopyFolder => 'Copy a folder here';

  @override
  String get phoneCopyHint =>
      'A copy — the original stays where it is. It goes to the server with the sync.';

  @override
  String phoneCopied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items copied',
      one: '1 item copied',
    );
    return '$_temp0. Syncing…';
  }

  @override
  String get phoneCopyIntoItself => 'A folder can\'t be copied into itself.';

  @override
  String get phoneName => 'Name';

  @override
  String get syncTitle => 'Other devices';

  @override
  String get syncAllNow => 'Sync everything now';

  @override
  String get syncNewFolder => 'New folder';

  @override
  String get syncNewFolderTooltip => 'Sync a folder from this phone';

  @override
  String syncLoadFailed(String error) {
    return 'Could not load the folders. $error';
  }

  @override
  String syncFolderResult(String name, String result) {
    return '$name: $result';
  }

  @override
  String syncFolderDenied(String name, String reason) {
    return '\"$name\": $reason';
  }

  @override
  String syncFolderFailed(String name, String error) {
    return 'Could not sync \"$name\". $error';
  }

  @override
  String syncAllFailed(String error) {
    return 'Could not sync. $error';
  }

  @override
  String get syncAllDoneNothing =>
      'Syncing finished. Everything was already up to date.';

  @override
  String syncAllDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Syncing finished: $count files.',
      one: 'Syncing finished: 1 file.',
    );
    return '$_temp0';
  }

  @override
  String get syncSummaryNothing => 'everything was already up to date.';

  @override
  String syncSummaryUploaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sent',
      one: '1 sent',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryDownloaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count received',
      one: '1 received',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryDeletedLocally(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count removed on the phone',
      one: '1 removed on the phone',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryDeletedRemotely(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count removed on the server',
      one: '1 removed on the server',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryConflicts(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count conflicts',
      one: '1 conflict',
    );
    return '$_temp0';
  }

  @override
  String syncSummaryFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count failures',
      one: '1 failure',
    );
    return '$_temp0';
  }

  @override
  String syncPauseFailed(String name, String error) {
    return 'Could not pause \"$name\". $error';
  }

  @override
  String syncResumeFailed(String name, String error) {
    return 'Could not resume \"$name\". $error';
  }

  @override
  String get syncStopTitle => 'Stop syncing?';

  @override
  String syncStopMessage(String name) {
    return '\"$name\" stops being synced. No file is deleted, neither on this phone nor on the server.';
  }

  @override
  String get syncStop => 'Stop syncing';

  @override
  String syncStopFailed(String name, String error) {
    return 'Could not stop syncing \"$name\". $error';
  }

  @override
  String get syncPickFolderTitle => 'Choose the phone folder to sync';

  @override
  String syncCreateFailed(String error) {
    return 'Could not create the folder. $error';
  }

  @override
  String get syncInternalStorage => 'Internal storage';

  @override
  String get syncInProgress => 'Syncing…';

  @override
  String syncSharedBy(String owner) {
    return 'Shared by $owner';
  }

  @override
  String syncNowTooltip(String name) {
    return 'Sync \"$name\" now';
  }

  @override
  String syncMoreOptionsFor(String name) {
    return 'More options for \"$name\"';
  }

  @override
  String get syncResume => 'Resume';

  @override
  String get syncPause => 'Pause';

  @override
  String get syncOpenTrash => 'Open Trash';

  @override
  String get syncNewFolderTitle => 'New synced folder';

  @override
  String get syncOnPhone => 'On the phone';

  @override
  String get syncNameLabel => 'Name';

  @override
  String get syncServerFolderLabel => 'Folder on the server';

  @override
  String get syncServerFolderHint => 'Choose…';

  @override
  String get syncModeLabel => 'Mode';

  @override
  String get syncCreate => 'Create';

  @override
  String get syncDeviceWord => 'phone';

  @override
  String get statusDiskMissing => 'Disk missing';

  @override
  String get statusPaused => 'Paused';

  @override
  String get statusWaitingFirst => 'Waiting for the first sync';

  @override
  String get statusLastFailed => 'Error on the last sync';

  @override
  String get statusUpToDate => 'Up to date';

  @override
  String updateAvailable(String version) {
    return 'Version $version is available.';
  }

  @override
  String updateInstallerFailed(String message) {
    return 'The installer did not open: $message';
  }

  @override
  String updateDownloadFailed(String error) {
    return 'Could not download it. $error';
  }

  @override
  String get updateAction => 'Update';

  @override
  String get storageAccessTitle => 'Allow access to folders';

  @override
  String get storageAccessMessage =>
      'To sync a folder from the phone — the camera\'s included — Android asks for the \"All files access\" permission.\n\nOn the screen that opens, turn it on for File Browser Sync and come back to the app.';

  @override
  String get storageAccessOpenSettings => 'Open settings';

  @override
  String get storageAccessDenied =>
      'No permission to read the phone folder. Allow \"All files access\" for File Browser Sync in Android\'s settings.';

  @override
  String syncHereDone(String name) {
    return '\"$name\" now syncs on this phone.';
  }

  @override
  String syncHereFailed(String name, String error) {
    return '\"$name\" could not be synced on this phone. $error';
  }

  @override
  String syncHerePickFolder(String name) {
    return 'Choose where to keep \"$name\" on this phone.';
  }

  @override
  String get syncHereMeasuring => 'Checking the size on the server…';

  @override
  String syncHereServerSize(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return 'That is $size in $_temp0, and all of it will be downloaded to this phone.';
  }

  @override
  String syncHereServerSizePartial(String size, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return 'That is over $size (over $_temp0), and all of it will be downloaded to this phone.';
  }

  @override
  String syncResumeDone(String name, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files were',
      one: '1 file was',
    );
    return 'Syncing \"$name\" resumed: $_temp0 already up to date. Nothing was deleted.';
  }

  @override
  String syncResumeChecked(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files will be checked',
      one: '1 file will be checked',
    );
    return '$_temp0.';
  }

  @override
  String get syncScanning =>
      'Looking for folders that already synced on this phone…';

  @override
  String get syncResumeHere => 'Resume here';

  @override
  String syncFoundHere(String path) {
    return 'Already synced here: $path';
  }

  @override
  String get syncFolderInUseTitle => 'This phone folder is already in use';

  @override
  String syncFolderInUseMessage(String other) {
    return 'It already syncs with \"$other\". Two syncs over one folder can mix and duplicate files.';
  }

  @override
  String get syncFolderOtherName => 'another folder of your account';

  @override
  String get syncMarkedForOtherTitle => 'This folder belongs to another sync';

  @override
  String syncMarkedForOtherMessage(String other) {
    return 'It was already synced with \"$other\". Continuing will mix the two.';
  }

  @override
  String get syncOtherServerTitle => 'This folder came from another server';

  @override
  String syncOtherServerMessage(String server) {
    return 'It was synced with $server. Continuing starts from scratch, without reusing what is already here.';
  }

  @override
  String get syncLinkAnyway => 'Use it anyway';

  @override
  String get statusWaitingConnection => 'Waiting for connection';

  @override
  String get syncOffline =>
      'No connection to the server. Syncing continues when it is back.';

  @override
  String syncAllProblem(String folders, String reason) {
    return 'Not everything synced in: $folders. $reason';
  }

  @override
  String get activityQueued => 'Queued';

  @override
  String activityUploading(String file) {
    return 'Sending $file';
  }

  @override
  String activityDownloading(String file) {
    return 'Receiving $file';
  }

  @override
  String activityAmount(String done, String total) {
    return '$done of $total';
  }

  @override
  String get transferChannel => 'Sync in progress';

  @override
  String updateDownloading(String version) {
    return 'Downloading version $version…';
  }

  @override
  String updateDownloadingPct(String version, int percent) {
    return 'Downloading version $version… $percent%';
  }

  @override
  String get transferDoneTitle => 'Sync finished';

  @override
  String transferDoneSent(String name) {
    return 'Sent: $name';
  }

  @override
  String transferDoneReceived(String name) {
    return 'Received: $name';
  }

  @override
  String transferDoneMany(int count) {
    return '$count files synced';
  }

  @override
  String get syncServerFolderNew => 'It will be created on the server.';

  @override
  String get syncServerFolderExists =>
      'Already on the server: the contents of both sides will be merged.';

  @override
  String phoneOnServer(String path) {
    return 'On the server: $path';
  }

  @override
  String get pickTitle => 'Choose the folder on the server';

  @override
  String get pickEmpty => 'No folders in here.';

  @override
  String get pickAlreadySynced => 'Already synced';

  @override
  String get pickNewFolder => 'New folder here';

  @override
  String pickUse(String name) {
    return 'Use \"$name\"';
  }

  @override
  String get pickUseName => 'Use this name';

  @override
  String get pickInsideSynced =>
      'This folder is already synced. Choose another.';

  @override
  String get pickHoldsSynced =>
      'There is already a synced folder in here. You can create a new one next to it.';

  @override
  String get pickNameInvalid =>
      'The name cannot contain \"/\" or start with a dot.';

  @override
  String get pickNameTaken =>
      'Something here already has that name. To use a folder that already exists, go back and open it.';

  @override
  String get trashTitle => 'Trash';

  @override
  String get trashEmptyTooltip => 'Empty trash';

  @override
  String trashLoadFailed(String error) {
    return 'Could not load the trash. $error';
  }

  @override
  String get trashNothingHere =>
      'The trash is empty. When you delete a file — on this phone, on another device or on the web — it shows up here and can be restored.';

  @override
  String get trashRestore => 'Restore';

  @override
  String trashRestored(String name) {
    return '\"$name\" restored.';
  }

  @override
  String get trashPurge => 'Delete permanently';

  @override
  String get trashPurgeTitle => 'Delete permanently?';

  @override
  String trashPurgeMessage(String name) {
    return '\"$name\" and every saved version of it will be deleted permanently. This cannot be undone.';
  }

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
      other:
          'The $count files in the trash will be deleted permanently. This cannot be undone. Older versions of files that still exist stay saved.',
      one: 'The file in the trash will be deleted permanently. This cannot be undone. Older versions of files that still exist stay saved.',
    );
    return '$_temp0';
  }

  @override
  String get trashEmptyConfirm => 'Empty';

  @override
  String get trashEmptied => 'Trash emptied.';

  @override
  String trashDeletedAt(String when) {
    return 'deleted $when';
  }

  @override
  String trashQuotaWarning(String used, String total) {
    return 'Your quota is nearly full (using $used of $total). The Trash still takes up space: empty it, or permanently delete what you no longer need.';
  }

  @override
  String trashRuleByAdmin(String rule) {
    return '$rule Set by the administrator.';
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
}
