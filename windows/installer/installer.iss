; installer.iss - Windows setup for the Accounting app (Setup with Desktop Icon).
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

[Setup]
AppId={{6C1C7F3A-9B2E-4E7B-8C41-2A3F5D6E7B81}
AppName=Accounting
AppVersion=1.0.0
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
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#if HasRedist
Source: "vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall
#endif

[Icons]
Name: "{group}\Accounting"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\Accounting"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
#if HasRedist
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Microsoft Visual C++ runtime..."; Flags: waituntilterminated
#endif
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,Accounting}"; Flags: nowait postinstall skipifsilent
