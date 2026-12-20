[Setup]
AppId=local.ytiv.windows
AppName=Ytiv
AppVersion={#ProductVersion}
VersionInfoVersion=0.3.0.0
DefaultDirName={localappdata}\Programs\Ytiv
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible and not arm64
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.22000
CloseApplications=no
RestartApplications=no
OutputBaseFilename=Ytiv-{#ProductVersion}-win-x64
Compression=lzma2/ultra64
SolidCompression=yes
UninstallDisplayIcon={app}\Ytiv.Desktop.exe

[Files]
Source: "{#SourceRoot}\Ytiv.Desktop\Ytiv.Desktop.exe"; DestDir: "{tmp}\payload"; Flags: deleteafterinstall
Source: "{#SourceRoot}\Ytiv.Host\Ytiv.Host.exe"; DestDir: "{tmp}\payload"; Flags: deleteafterinstall
Source: "{#SourceRoot}\Chrome\*"; DestDir: "{tmp}\payload\Chrome"; Flags: deleteafterinstall
Source: "{#SourceRoot}\Chrome\manifest.json"; DestDir: "{tmp}"; DestName: "ytiv-ready.json"; Flags: deleteafterinstall; AfterInstall: ActivateRelease

[Icons]
Name: "{userprograms}\Ytiv"; Filename: "{app}\Ytiv.Desktop.exe"; AppUserModelID: "Ytiv.Desktop"

[UninstallDelete]
Type: files; Name: "{app}\Ytiv.Desktop.exe"
Type: files; Name: "{app}\Ytiv.Host.exe"
#include SourceRoot + "\assets.iss"
Type: dirifempty; Name: "{app}\Chrome"

[Code]
function HasStableRuntime(const Lines: TArrayOfString; const Prefix: String): Boolean;
var
  I, Space: Integer;
  Suffix: String;
begin
  Result := False;
  for I := 0 to GetArrayLength(Lines) - 1 do
  begin
    if Pos(Prefix, Lines[I]) = 1 then
    begin
      { --list-runtimes prints "<framework> 10.0.<patch> [<path>]". Reject previews. }
      Suffix := Copy(Lines[I], Length(Prefix) + 1, Length(Lines[I]));
      Space := Pos(' ', Suffix);
      if (Space > 1) and (StrToIntDef(Copy(Suffix, 1, Space - 1), -1) >= 0) then
      begin
        Result := True;
        Exit;
      end;
    end;
  end;
end;

function HasDesktopRuntime: Boolean;
var
  Location, DotNet: String;
  Code: Integer;
  Captured: TExecOutput;
begin
  Result := False;
  { Use the registered x64 host, not an x86 dotnet.exe earlier on PATH. }
  if not RegQueryStringValue(HKLM32, 'SOFTWARE\dotnet\Setup\InstalledVersions\x64',
      'InstallLocation', Location) then
    Location := ExpandConstant('{commonpf64}\dotnet');
  DotNet := AddBackslash(Location) + 'dotnet.exe';
  if not FileExists(DotNet) then Exit;
  try
    if not ExecAndCaptureOutput(DotNet, '--list-runtimes', '', SW_HIDE,
        ewWaitUntilTerminated, Code, Captured) then Exit;
    if (Code <> 0) or Captured.Error then Exit;
    Result := HasStableRuntime(Captured.StdOut, 'Microsoft.WindowsDesktop.App 10.0.') and
              HasStableRuntime(Captured.StdOut, 'Microsoft.NETCore.App 10.0.');
  except
    Log('Could not check the x64 .NET desktop runtime.');
  end;
end;

function RequireDesktopRuntime: Boolean;
var
  Code: Integer;
begin
  Result := HasDesktopRuntime;
  if Result then Exit;
  if SuppressibleMsgBox('Ytiv 需要 Microsoft .NET 10 桌面运行时（Windows x64 正式版）。' +
      #13#10 + '请先安装或修复 .NET Desktop Runtime 10.0，再重新运行本程序。' +
      #13#10 + '是否打开微软官方下载页？', mbInformation, MB_YESNO, IDNO) = IDYES then
    ShellExec('open', 'https://dotnet.microsoft.com/zh-cn/download/dotnet/10.0',
      '', '', SW_SHOWNORMAL, ewNoWait, Code);
end;

function InitializeSetup: Boolean;
begin
  Result := RequireDesktopRuntime;
end;

function InitializeUninstall: Boolean;
begin
  { Cleanup runs the installed desktop EXE before removing credentials and files. }
  Result := RequireDesktopRuntime;
end;

procedure ActivateRelease;
var
  Code: Integer;
begin
  if not Exec(ExpandConstant('{tmp}\payload\Ytiv.Desktop.exe'),
    ExpandConstant('--deploy "{app}"'), '', SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0) then
    RaiseException('更新未完成。请关闭 Ytiv 和宿主，检查安装目录权限后重试。');
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Choice: String;
  Code: Integer;
begin
  if CurUninstallStep <> usUninstall then exit;
  Choice := 'keep';
  if not UninstallSilent then
    if MsgBox('保留个人专注模式和设置供重装使用？连接和凭据将移除。', mbConfirmation, MB_YESNO) = IDNO then
      Choice := 'delete';
  if not Exec(ExpandConstant('{app}\Ytiv.Desktop.exe'), '--cleanup ' + Choice, '', SW_HIDE,
    ewWaitUntilTerminated, Code) or (Code <> 0) then
    RaiseException('清理未完成。请退出 Ytiv，检查配置、凭据及 Chrome 注册后重试。');
  if not UninstallSilent then
    MsgBox('请在每个 Chrome 配置的扩展管理页手动移除 Ytiv。', mbInformation, MB_OK);
end;
