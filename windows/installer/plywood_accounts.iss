; plywood_accounts.iss - same as installer.iss (round 103: installs over an older version, no need to remove it first).
; The GitHub workflow "Build Windows Application" runs:  ISCC.exe windows\installer\installer.iss
; after "flutter build windows --release". Output: build\windows\installer\plywood-accounts-windows-setup.exe
; All paths below are relative to this file, so it works from any working folder.
; vc_redist.x64.exe is optional: if it is in this folder it is packed and installed quietly
; (fixes the MSVCP140.dll crash on old PCs); if not, the setup is built without it.
; Keep this file in git: deleting it makes the Inno Setup step fail with "The system cannot find the file specified".

#define AppExe "plywood_accounts.exe"
#define ReleaseDir SourcePath + "..\..\build\windows\x64\runner\Release"
#if !FileExists(ReleaseDir + "\" + AppExe)
  #error "build\windows\x64\runner\Release\plywood_accounts.exe not found - run flutter build windows --release first"
#endif
#define HasRedist FileExists(SourcePath + "vc_redist.x64.exe")
; round 103: the version shown in Windows "Apps" (ISCC /DAppVer=1.0.106 … to set another)
#ifndef AppVer
  #define AppVer "1.0.106"
#endif

[Setup]
AppId={{6C1C7F3A-9B2E-4E7B-8C41-2A3F5D6E7B81}
AppName=Accounting
AppVersion={#AppVer}
VersionInfoVersion={#AppVer}
AppPublisher=Accounting
DefaultDirName={autopf}\Accounting
DefaultGroupName=Accounting
DisableProgramGroupPage=yes
OutputDir=..\..\build\windows\installer
OutputBaseFilename=plywood-accounts-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; round 103: a new setup installs over the old one (no need to remove the old version first): the running app is closed,
; the old version is uninstalled quietly (the shop's login and settings are kept – they are not in the app folder) and
; the new files are copied into the same folder
CloseApplications=force
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=no
UsePreviousAppDir=yes
UsePreviousTasks=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#if HasRedist
Source: "vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall
#endif

[InstallDelete]
; round 103: old app files that a new version does not have any more are not left behind
Type: filesandordirs; Name: "{app}\data"

[Icons]
Name: "{group}\Accounting"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\Accounting"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
#if HasRedist
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Microsoft Visual C++ runtime..."; Flags: waituntilterminated
#endif
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,Accounting}"; Flags: nowait postinstall skipifsilent

[Code]
// round 103: install over an older version without removing it by hand first
const
  UninstKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6C1C7F3A-9B2E-4E7B-8C41-2A3F5D6E7B81}_is1';

function OldUninstaller(): String;
var
  s: String;
begin
  Result := '';
  if RegQueryStringValue(HKLM64, UninstKey, 'UninstallString', s) then
    Result := s
  else if RegQueryStringValue(HKLM32, UninstKey, 'UninstallString', s) then
    Result := s
  else if RegQueryStringValue(HKCU, UninstKey, 'UninstallString', s) then
    Result := s;
  Result := RemoveQuotes(Result);
end;

// the app (and anything it started) is closed, so its files can be replaced
procedure StopApp();
var
  rc: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /T /IM {#AppExe}', '', SW_HIDE, ewWaitUntilTerminated, rc);
  Sleep(400);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  u: String;
  rc, i: Integer;
begin
  Result := '';
  StopApp();
  u := OldUninstaller();
  if (u <> '') and FileExists(u) then
  begin
    Log('Removing the old version quietly: ' + u);
    if Exec(u, '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART', '', SW_HIDE, ewWaitUntilTerminated, rc) then
    begin
      // the uninstaller finishes in a second step: wait until it has removed itself (at most 30 seconds)
      i := 0;
      while FileExists(u) and (i < 60) do
      begin
        Sleep(500);
        i := i + 1;
      end;
    end
    else
      Log('The old uninstaller could not be started: ' + SysErrorMessage(rc));
  end;
end;

function InitializeUninstall(): Boolean;
begin
  StopApp();
  Result := True;
end;
