; Windows installer for the desktop app. Produced by
; scripts/package-windows.ps1, which passes the version and the build folder:
;
;   iscc /DAppVersion=0.3.6 /DBundleDir=... /DSyncthingExe=... /DOutputDir=... file-browser-sync.iss
;
; A PER-USER install (PrivilegesRequired=lowest), and that is a decision
; rather than a detail: with no UAC prompt, the automatic update can run
; silently — the equivalent of the AppImage replacing its own file. It also
; matches the autostart entry and the .fbsync association, which the app
; writes under HKCU.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef BundleDir
  #define BundleDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\..\..\..\dist"
#endif
#ifndef IconFile
  #define IconFile "..\runner\resources\app_icon.ico"
#endif

#define AppName "File Browser Sync"
#define ExeName "fbsync_desktop.exe"
; The same identifier the runner sets through
; SetCurrentProcessExplicitAppUserModelID and the notification backend
; registers: without it, a toast does not match the app.
#define AppUserModelId "io.github.brunoamaral507.filebrowsersync"

[Setup]
; Never change this: AppId is how Windows recognises an update rather than a
; second, side-by-side installation.
AppId={{8A3C1E7D-2B46-4F59-9C0A-7E5D4B1F6A23}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppName}
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
UsePreviousAppDir=yes
UsePreviousTasks=yes
PrivilegesRequired=lowest
DisableProgramGroupPage=yes
DisableDirPage=auto
; Flutter on Windows requires Windows 10 or newer; stating it here produces a
; clear message instead of an app that opens and closes again.
MinVersion=10.0
; Two installers at once would be replacing the same files.
SetupMutex=FileBrowserSyncSetup
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\{#ExeName}
OutputDir={#OutputDir}
OutputBaseFilename=File-Browser-Sync-{#AppVersion}-setup
; The app's own single-instance mutex (windows/runner/single_instance.h): this
; is how the installer knows it is running.
AppMutex=Local\io.github.brunoamaral507.filebrowsersync.single-instance
; Closes whatever is holding the files to be replaced, and does not reopen
; anything by itself: the [Run] entry below does that.
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
; First install only: after that the app owns the choice (Account -> "Start
; with the system"), and re-ticking this box during an update would switch
; back on something the person may have turned off there.
Name: "startwithwindows"; Description: "Iniciar o {#AppName} quando eu entrar no Windows"; GroupDescription: "Sincronização:"; Check: not IsUpgrade
Name: "desktopicon"; Description: "Criar um atalho na área de trabalho"; GroupDescription: "Atalhos:"; Flags: unchecked

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; The sync engine goes to data\ next to the executable, which is where
; lib/src/sync/syncthing_binary.dart looks for it.
#ifdef SyncthingExe
Source: "{#SyncthingExe}"; DestDir: "{app}\data"; DestName: "syncthing.exe"; Flags: ignoreversion
#endif

[InstallDelete]
; The executable was renamed (levia_desktop.exe -> fbsync_desktop.exe).
; Without this, an upgrade would leave the old one behind in {app}.
Type: files; Name: "{app}\levia_desktop.exe"

[Icons]
; AppUserModelID on the shortcut: ties notifications and taskbar grouping to
; this app rather than to the .exe path.
Name: "{group}\{#AppName}"; Filename: "{app}\{#ExeName}"; AppUserModelID: "{#AppUserModelId}"
; The equivalent of the .desktop actions on Linux: a way to stop everything
; without relying on the tray icon.
Name: "{group}\Sair do {#AppName} (parar a sincronização)"; Filename: "{app}\{#ExeName}"; Parameters: "--quit"; AppUserModelID: "{#AppUserModelId}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#ExeName}"; Tasks: desktopicon; AppUserModelID: "{#AppUserModelId}"

[Registry]
; The answer to the "start when I sign in to Windows" box. The app is what
; applies it, at the first sign-in
; (lib/src/preferences/preferences_provider.dart): before that there is no
; session, and starting at logon without one would sync nothing. Written in
; both cases, because "no thanks" is an answer too — without it the app would
; enable autostart on its own and undo the choice.
Root: HKCU; Subkey: "Software\{#AppName}"; ValueType: dword; ValueName: "StartWithWindows"; ValueData: 1; Tasks: startwithwindows; Check: not IsUpgrade; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\{#AppName}"; ValueType: dword; ValueName: "StartWithWindows"; ValueData: 0; Tasks: not startwithwindows; Check: not IsUpgrade; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\{#AppName}"; Flags: uninsdeletekeyifempty
; The app writes these itself under HKCU (autostart and the .fbsync
; association); here they are only removed on uninstall, so no "start with the
; system" entry is left pointing at an app that no longer exists. Note the
; absence of `deletevalue`: with it, every update would delete the autostart
; entry of anyone who had it on — and the app would not put it back, because
; the choice is already settled.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "FileBrowserSync"; ValueType: none; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\FileBrowserSync.Placeholder"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\.fbsync"; Flags: uninsdeletekey

[Run]
; Interactive install: opens the app at the end, if the user wants it.
Filename: "{app}\{#ExeName}"; Description: "Abrir o {#AppName} agora"; Flags: nowait postinstall skipifsilent
; Silent update (the app closed itself so the installer could replace the
; files — see lib/src/update/app_update.dart): reopens on its own, as the user
; who was running the app.
Filename: "{app}\{#ExeName}"; Flags: nowait runasoriginaluser; Check: WizardSilent

[UninstallRun]
; Stops the app and, with it, the local Syncthing — before files are removed.
Filename: "{app}\{#ExeName}"; Parameters: "--quit"; Flags: runhidden waituntilterminated; RunOnceId: "QuitApp"

[Code]
const
  // The same mutex as AppMutex above and windows/runner/single_instance.h.
  AppMutexName = 'Local\io.github.brunoamaral507.filebrowsersync.single-instance';
  // Must match the AppId in [Setup] (where it carries "{{" as an escape).
  UninstallKey =
    'Software\Microsoft\Windows\CurrentVersion\Uninstall\{8A3C1E7D-2B46-4F59-9C0A-7E5D4B1F6A23}_is1';

// Installing while the app is open: ask it to shut down cleanly (--quit stops
// the local Syncthing before exiting) instead of stopping at a "please close
// the application" warning — which under /SILENT would be an invisible dialog
// blocking the update. Leaving it to the Restart Manager (CloseApplications)
// does not work either: that sends WM_CLOSE, which this app intercepts on
// purpose (the X hides the window and syncing continues), and after its
// timeout it would kill the process outright, orphaning Syncthing.
//
// The app's automatic update already exits before invoking the installer (see
// lib/src/update/app_update.dart), so there is usually nothing to close here.
function PreviousInstallPath(): String;
begin
  if not RegQueryStringValue(HKCU, UninstallKey, 'InstallLocation', Result) then
    Result := '';
end;

// Used by [Tasks] and [Registry]: during an update the "start with Windows"
// choice already belongs to the app (Account -> Preferences), and the
// installer should not weigh in again.
function IsUpgrade(): Boolean;
begin
  Result := PreviousInstallPath() <> '';
end;

function InitializeSetup(): Boolean;
var
  InstallPath: String;
  ResultCode, Waited: Integer;
begin
  Result := True;
  if not CheckForMutexes(AppMutexName) then
    exit;
  InstallPath := PreviousInstallPath();
  if InstallPath = '' then
    exit;  // no known previous install: AppMutex warns as it did before

  // In a silent install (the app's automatic update) there is nobody to
  // answer, so it closes straight away. Interactively it asks, rather than
  // sending the person off to close the app and run the installer again.
  if not WizardSilent then
  begin
    if MsgBox('O {#AppName} está aberto.' + #13#10 + #13#10
        + 'Fechar agora para continuar a instalação? A sincronização deste'
        + ' computador para enquanto isso e volta quando o app abrir de novo.',
        mbConfirmation, MB_YESNO) <> IDYES then
    begin
      Result := False;  // choice respected: it simply does not install
      exit;
    end;
  end;

  if not Exec(AddBackslash(InstallPath) + '{#ExeName}', '--quit', '',
              SW_HIDE, ewNoWait, ResultCode) then
  begin
    Result := False;
    exit;
  end;

  // Stopping Syncthing can take a few seconds; the mutex disappearing is the
  // signal that the app really exited.
  Waited := 0;
  while CheckForMutexes(AppMutexName) and (Waited < 30000) do
  begin
    Sleep(500);
    Waited := Waited + 500;
  end;

  // It did not close: say what to do, and do not go on replacing files in use.
  if CheckForMutexes(AppMutexName) then
  begin
    if not WizardSilent then
      MsgBox('Não foi possível fechar o {#AppName}.' + #13#10 + #13#10
          + 'Feche-o pelo ícone na área de notificação (ou pelo atalho "Sair"'
          + ' no menu Iniciar) e rode o instalador de novo.',
          mbError, MB_OK);
    Result := False;
  end;
end;

// The executable was renamed in 2026-10-27 (levia_desktop.exe ->
// fbsync_desktop.exe) and [InstallDelete] above removes the old one. The
// autostart value under Run belongs to the app, which writes it once and
// never again after the choice is settled — so upgrading a pre-rename
// install left that value pointing at a file this very installer had just
// deleted, and nothing started at the next sign-in. No error anywhere: the
// app simply stopped syncing. Seen for real on 2026-11-06, upgrading 0.3.6.
//
// Only the old name is touched. A value pointing somewhere else is somebody
// else's choice.
procedure RepointRenamedAutostart();
var
  RunKey, Current: String;
begin
  RunKey := 'Software\Microsoft\Windows\CurrentVersion\Run';
  if not RegQueryStringValue(HKCU, RunKey, 'FileBrowserSync', Current) then
    exit;
  if Pos('levia_desktop.exe', LowerCase(Current)) = 0 then
    exit;
  // The same string the app itself writes
  // (lib/src/autostart/windows_autostart.dart commandFor).
  RegWriteStringValue(HKCU, RunKey, 'FileBrowserSync',
    '"' + ExpandConstant('{app}\{#ExeName}') + '" --background');
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    RepointRenamedAutostart();
end;

// Uninstalling: what stays behind is this computer's configuration and, with
// it, its sync identity (the keys under
// %APPDATA%\File Browser Sync\...\syncthing-*). Deleting that is what makes
// the computer lose its pairing, so the default answer is **no** — someone
// who only wants to reinstall loses nothing.
procedure CurUninstallStepChanged(CurStep: TUninstallStep);
var
  DataDir: String;
begin
  if CurStep <> usPostUninstall then
    exit;
  if UninstallSilent then
    exit;
  DataDir := ExpandConstant('{userappdata}\{#AppName}');
  if not DirExists(DataDir) then
    exit;
  if MsgBox('Apagar também as configurações deste computador e a identidade de'
      + ' sincronização dele?' + #13#10 + #13#10
      + 'Seus arquivos não são apagados — nem aqui, nem no servidor. Mas este'
      + ' computador perde o pareamento e precisaria ser pareado de novo.',
      mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
    DelTree(DataDir, True, True, True);
end;
