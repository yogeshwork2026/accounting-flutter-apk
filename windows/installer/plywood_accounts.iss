; Round 82: installer for the Windows app -> build/windows/installer/plywood-accounts-windows-setup.exe
; Built by GitHub Actions (build.yml). To build on your own PC: run "flutter build windows --release", put
; vc_redist.x64.exe (https://aka.ms/vs/17/release/vc_redist.x64.exe) in this folder, then compile this file in Inno Setup 6.
; If you already have your own .iss, you only need the two vc_redist lines ([Files] and [Run]) from here.

[Setup]
AppId={{6C1C7F3A-9B2E-4E7B-8C41-2A3F5D6E7B81}
AppName=Plywood Accounts
AppVersion=1.0.0
AppPublisher=Plywood Accounts
DefaultDirName={autopf}\Plywood Accounts
DefaultGroupName=Plywood Accounts
DisableProgramGroupPage=yes
OutputDir=..\..\build\windows\installer
OutputBaseFilename=plywood-accounts-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\plywood_accounts.exe
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{group}\Plywood Accounts"; Filename: "{app}\plywood_accounts.exe"
Name: "{autodesktop}\Plywood Accounts"; Filename: "{app}\plywood_accounts.exe"; Tasks: desktopicon

[Run]
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Installing Microsoft Visual C++ runtime..."; Flags: waituntilterminated
Filename: "{app}\plywood_accounts.exe"; Description: "{cm:LaunchProgram,Plywood Accounts}"; Flags: nowait postinstall skipifsilent
