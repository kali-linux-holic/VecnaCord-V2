; VecnaCord Windows installer (Inno Setup 6)
; Build from the Flutter release output:
;   flutter build windows --release
; Then run:
;   ISCC.exe installer\vecnacord.iss

#define MyAppName "VecnaCord"
#define MyAppVersion "2.0.2"
#define MyAppPublisher "VecnaCord"
#define MyAppURL "https://github.com/kali-linux-holic/VecnaCord-V2"
#define MyAppExeName "VecnaCord.exe"

[Setup]
AppId={{8F3B2C1A-7D4E-4A9B-9C2D-6E5F1A0B3C4D}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
DisableProgramGroupPage=yes
WizardStyle=modern
Compression=lzma2/ultra64
SolidCompression=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\..\..\..
OutputBaseFilename=VecnaCord-Setup
UninstallDisplayIcon={app}\{#MyAppExeName}
SourceDir=..\app\build\windows\x64\runner\Release

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; Main executable: keep the installed name friendly.
Source: "vecnacord.exe"; DestDir: "{app}"; DestName: "{#MyAppExeName}"; Flags: ignoreversion
; Everything else: DLLs, data/, ICU data, etc.
Source: "*"; DestDir: "{app}"; Excludes: "vecnacord.exe"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; WebView2 creates this cache next to the executable at runtime.
Type: filesandordirs; Name: "{app}\VecnaCord.exe.WebView2"
Type: filesandordirs; Name: "{app}\vecnacord.exe.WebView2"
