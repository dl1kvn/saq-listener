; Inno Setup script for SAQ Listener (Windows).
; Build with windows\installer\build_installer.ps1, which passes the version
; and the folders below; see there.

#ifndef AppVersion
  #error Pass /DAppVersion=x.y.z (build_installer.ps1 does that)
#endif
#ifndef BuildDir
  #define BuildDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef VcRedistDir
  #error Pass /DVcRedistDir=...\Microsoft.VC143.CRT (build_installer.ps1 does that)
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\installer"
#endif

[Setup]
; Never change the AppId: updates and uninstall depend on it.
AppId={{5AB2A3BF-6DA0-47C1-A1D7-56FF5224C2C0}
AppName=SAQ Listener
AppVersion={#AppVersion}
AppVerName=SAQ Listener {#AppVersion}
AppPublisher=DL1KVN
AppPublisherURL=https://github.com/dl1kvn/saq-listener
AppSupportURL=https://github.com/dl1kvn/saq-listener/issues
AppUpdatesURL=https://github.com/dl1kvn/saq-listener/releases
VersionInfoVersion={#AppVersion}
DefaultDirName={autopf}\SAQ Listener
DefaultGroupName=SAQ Listener
DisableProgramGroupPage=yes
LicenseFile=..\..\LICENSE
OutputDir={#OutputDir}
OutputBaseFilename=saq-listener-{#AppVersion}-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\saq_listener.exe
UninstallDisplayName=SAQ Listener
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Installs for the current user without admin rights; the dialog offers
; "for all users" as well.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=yes

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; The Flutter build: exe, engine, ONNX Runtime, data\ (Flutter assets, CW models, help pages)
Source: "{#BuildDir}\*"; DestDir: "{app}"; Excludes: "*.pdb,*.lib,*.exp"; Flags: ignoreversion recursesubdirs createallsubdirs
; Visual C++ runtime next to the exe, so no separate redistributable is needed
Source: "{#VcRedistDir}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#VcRedistDir}\msvcp140_1.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#VcRedistDir}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#VcRedistDir}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\SAQ Listener"; Filename: "{app}\saq_listener.exe"
Name: "{autodesktop}\SAQ Listener"; Filename: "{app}\saq_listener.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\saq_listener.exe"; Description: "{cm:LaunchProgram,SAQ Listener}"; Flags: nowait postinstall skipifsilent

[InstallDelete]
; on updates: no stale files of an older version in data\ (copied anew)
Type: filesandordirs; Name: "{app}\data"
