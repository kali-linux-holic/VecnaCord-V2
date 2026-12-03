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
DefaultDirName={localappdata}\VecnaCord
DefaultGroupName={#MyAppName}
AllowNoIcons=yes
DisableProgramGroupPage=yes
UsePreviousAppDir=yes
DirExistsWarning=no
CloseApplications=yes
RestartApplications=no
WizardStyle=modern
Compression=lzma2/ultra64
SolidCompression=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\..\..\..\..
OutputBaseFilename=VecnaCord-Setup
SetupIconFile=..\..\..\..\..\..\deploy\windows\app_icon.ico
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

[Code]
const
  UninstallKey =
    'Software\Microsoft\Windows\CurrentVersion\Uninstall\{8F3B2C1A-7D4E-4A9B-9C2D-6E5F1A0B3C4D}_is1';

function GetUninstallString(): String;
var
  S: String;
begin
  S := '';
  if not RegQueryStringValue(HKCU, UninstallKey, 'UninstallString', S) then
  begin
    if not RegQueryStringValue(HKLM, UninstallKey, 'UninstallString', S) then
      S := '';
  end;
  Result := S;
end;

function CommandToExe(const Command: String): String;
var
  S: String;
  P: Integer;
begin
  S := Command;
  if (Length(S) > 0) and (S[1] = '"') then
  begin
    Delete(S, 1, 1);
    P := Pos('"', S);
    if P > 0 then
      S := Copy(S, 1, P - 1);
  end
  else
  begin
    P := Pos(' ', S);
    if P > 0 then
      S := Copy(S, 1, P - 1);
  end;
  Result := S;
end;

procedure RemoveOldAppFiles(const Dir: String);
begin
  // Only clean leftover runtime files when the folder actually holds a prior
  // VecnaCord binary so unrelated user directories are never touched.
  if not FileExists(Dir + '\VecnaCord.exe') and not FileExists(Dir + '\vecnacord.exe') then
    Exit;
  DeleteFile(Dir + '\VecnaCord.exe');
  DeleteFile(Dir + '\vecnacord.exe');
  DeleteFile(Dir + '\flutter_windows.dll');
  DeleteFile(Dir + '\flutter_inappwebview_windows_plugin.dll');
  DeleteFile(Dir + '\flutter_secure_storage_windows_plugin.dll');
  DeleteFile(Dir + '\permission_handler_windows_plugin.dll');
  DeleteFile(Dir + '\WebView2Loader.dll');
  DelTree(Dir + '\data', True, True, True);
  DelTree(Dir + '\VecnaCord.exe.WebView2', True, True, True);
  DelTree(Dir + '\vecnacord.exe.WebView2', True, True, True);
end;

function InitializeSetup(): Boolean;
var
  UninstallString, UninstallExe: String;
  ResultCode: Integer;
begin
  Result := True;

  // Close a running VecnaCord so the old files are not locked.
  Exec(ExpandConstant('{sys}\taskkill.exe'),
    '/F /IM VecnaCord.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(ExpandConstant('{sys}\taskkill.exe'),
    '/F /IM vecnacord.exe', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);

  // If VecnaCord is already installed, remove the old version first.
  UninstallString := GetUninstallString();
  if UninstallString <> '' then
  begin
    UninstallExe := CommandToExe(UninstallString);
    if FileExists(UninstallExe) then
      Exec(UninstallExe, '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART',
        '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
  begin
    RemoveOldAppFiles(WizardDirValue());
  end;
end;
