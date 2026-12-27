; Build with package.ps1. Test installs use a separate app identity, shortcut,
; registry value and hidden window. The test helper never opens a device.
#ifdef TestId
  #define Product "MXBlood Test " + TestId
  #define WindowClass "MXBlood.Test.Shortcuts"
  #define AgentArgs "--idle-test"
#else
  #define Product "MXBlood"
  #define WindowClass "MXBlood.Shortcuts"
  #define AgentArgs ""
#endif
#define Payload "..\build\windows\MXBlood"
#define Website "https://github.com/scttcper/mxblood"

[Setup]
AppId={#Product}
AppName={#Product}
AppVersion={#Version}
AppPublisher=Scott Cooper
AppPublisherURL={#Website}
AppSupportURL={#Website}/issues
AppUpdatesURL={#Website}/releases
VersionInfoVersion={#Version}.0
VersionInfoDescription=MXBlood Setup
SetupIconFile=..\editor\MXBlood.ico
UninstallDisplayIcon={app}\MXBlood.exe
UninstallDisplayName={#Product}
DefaultDirName={localappdata}\Programs\{#Product}
PrivilegesRequired=lowest
SetupArchitecture=x64
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os
MinVersion=10.0
WizardStyle=modern dynamic
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=no
DisableWelcomePage=yes
UsePreviousAppDir=yes
CloseApplications=no
SetupMutex=Local\{#Product}.Setup
OutputDir=..\build
OutputBaseFilename=MXBlood-{#Version}-windows-x64-setup
Compression=lzma2
SolidCompression=yes
#ifdef Signed
SignTool=authenticode
SignedUninstaller=yes
#endif

[Files]
Source: "{#Payload}\MXBlood.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Payload}\mxagent.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\mac\artwork\*.png"; DestDir: "{app}\artwork"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\{#Product}"; Filename: "{app}\MXBlood.exe"; WorkingDir: "{app}"

[Run]
Filename: "{app}\MXBlood.exe"; Description: "Open MXBlood"; Flags: postinstall nowait skipifsilent

[Code]
const
#ifdef TestId
  LoginKey = 'Software\{#Product}';
#else
  LoginKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
#endif
  LoginValue = '{#Product} Shortcuts';
  UninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{#Product}_is1';

var
  ResumeHelper: Boolean;

function WindowPID(Wnd: HWND; var PID: DWORD): DWORD;
  external 'GetWindowThreadProcessId@user32.dll stdcall';
function OpenProcess(Access: DWORD; InheritHandle: BOOL; PID: DWORD): THandle;
  external 'OpenProcess@kernel32.dll stdcall';
function ImageName(Process: THandle; Flags: DWORD; Buffer: String; var Size: DWORD): BOOL;
  external 'QueryFullProcessImageNameW@kernel32.dll stdcall';
function WaitForExit(Process: THandle; Milliseconds: DWORD): DWORD;
  external 'WaitForSingleObject@kernel32.dll stdcall';
function CloseHandle(Handle: THandle): BOOL;
  external 'CloseHandle@kernel32.dll stdcall';

function InUse(Path: String): Boolean;
var
  Stream: TFileStream;
begin
  Result := False;
  if FileExists(Path) then begin
    try
      Stream := TFileStream.Create(Path, fmOpenReadWrite or fmShareExclusive);
      Stream.Free;
    except
      Result := True;
    end;
  end;
end;

// WM_CLOSE causes the normal Blood shutdown and HID restoration. Never
// terminate a process by name or close a helper from another directory.
function PrepareFiles: String;
var
  Wnd: HWND;
  PID, Size: DWORD;
  Process: THandle;
  Agent, Path: String;
begin
  Result := 'Close the MXBlood editor and try again.';
  if InUse(ExpandConstant('{app}\MXBlood.exe')) then exit;
  Agent := ExpandConstant('{app}\mxagent.exe');
  Result := 'Pause shortcuts in MXBlood settings and try again.';
  Wnd := FindWindowByClassName('{#WindowClass}');
  if Wnd <> 0 then begin
    if WindowPID(Wnd, PID) = 0 then exit;
    Process := OpenProcess($101000, False, PID);  // synchronize + query limited information
    if Process = 0 then exit;
    try
      Size := 32768;
      SetLength(Path, Size);
      if not ImageName(Process, 0, Path, Size) then exit;
      if CompareText(Copy(Path, 1, Size), Agent) = 0 then begin
        if not PostMessage(Wnd, $0010, 0, 0) then exit;
        if WaitForExit(Process, 8000) <> 0 then exit;
        ResumeHelper := True;
      end else if not IsUninstaller then begin
        Result := 'Another copy of MXBlood is running. Open its settings, turn off Start at login, ' +
          'then pause shortcuts and close the editor. Your profiles will carry over.';
        exit;
      end;
    finally
      CloseHandle(Process);
    end;
  end;
  if not InUse(Agent) then Result := '';
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Previous: String;
  Installed, PackageVersion: Int64;
begin
  if RegQueryStringValue(HKCU, UninstallKey, 'DisplayVersion', Previous) and
     StrToVersion(Previous, Installed) and StrToVersion('{#Version}', PackageVersion) and
     (ComparePackedVersion(Installed, PackageVersion) > 0) then begin
    Result := 'A newer version of MXBlood is already installed.';
    exit;
  end;
  Result := PrepareFiles;
end;

procedure RestartHelper;
var
  Code: Integer;
begin
  if not ResumeHelper then exit;
  ResumeHelper := False;
  if not ExecAsOriginalUser(ExpandConstant('{app}\mxagent.exe'), '{#AgentArgs}',
      ExpandConstant('{app}'), SW_HIDE, ewNoWait, Code) then
    SuppressibleMsgBox('Open MXBlood to resume shortcuts.', mbInformation, MB_OK, IDOK);
end;

procedure CurStepChanged(Step: TSetupStep);
begin
  if Step = ssPostInstall then RestartHelper;
end;

procedure DeinitializeSetup;
begin
  // Also resume the previous version after a cancelled or rolled-back update.
  RestartHelper;
end;

procedure CurUninstallStepChanged(Step: TUninstallStep);
var
  ErrorText, Command: String;
begin
  if Step = usUninstall then begin
    ErrorText := PrepareFiles;
    if ErrorText <> '' then begin
      SuppressibleMsgBox(ErrorText, mbError, MB_OK, IDOK);
      Abort;
    end;
  end;
  if Step = usPostUninstall then begin
    if RegQueryStringValue(HKCU, LoginKey, LoginValue, Command) and
       (CompareText(Command, ExpandConstant('"{app}\mxagent.exe"')) = 0) then
      RegDeleteValue(HKCU, LoginKey, LoginValue);
  end;
end;
