[Setup]
AppId=local.ytiv.windows
AppName=Ytiv
AppVersion={#ProductVersion}
VersionInfoVersion={#NumericVersion}
VersionInfoTextVersion={#NumericVersion}
VersionInfoProductVersion={#NumericVersion}
VersionInfoProductTextVersion={#ProductVersion}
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
Source: "{#SourceRoot}\RuntimeSetup\Ytiv.RuntimeSetup.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceRoot}\RuntimeSetup\Ytiv.RuntimeSetup.exe.config"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{userprograms}\Ytiv"; Filename: "{app}\Ytiv.Desktop.exe"; AppUserModelID: "Ytiv.Desktop"

[UninstallDelete]
Type: files; Name: "{app}\Ytiv.Desktop.exe"
Type: files; Name: "{app}\Ytiv.Host.exe"
#include SourceRoot + "\assets.iss"
Type: dirifempty; Name: "{app}\Chrome"

[Code]
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Helper, Args: String;
  Code: Integer;
begin
  Result := '需要 .NET 10 Desktop Runtime x64，请安装或修复后重试。';
  Helper := ExpandConstant('{tmp}\Ytiv.RuntimeSetup.exe');
  if not FileExists(Helper + '.config') then ExtractTemporaryFile('Ytiv.RuntimeSetup.exe.config');
  if not FileExists(Helper) then ExtractTemporaryFile('Ytiv.RuntimeSetup.exe');
  Args := '';
  if WizardSilent then Args := '--silent';
  if not Exec(Helper, Args, '', SW_SHOWNORMAL, ewWaitUntilTerminated, Code) then Exit;
  if Code = 0 then Result := ''
  else if Code = 3010 then
    Result := '请先重启系统，再重新运行 Ytiv 安装器。';
end;

function InitializeUninstall: Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{app}\Ytiv.RuntimeSetup.exe'), '--uninstall --silent',
    '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
  if not Result and not UninstallSilent then
    MsgBox('清理前请先手动修复 .NET 10 桌面运行时 x64 和 Ytiv 安装。', mbError, MB_OK);
end;

procedure ActivateRelease;
var
  Code: Integer;
begin
  if not Exec(ExpandConstant('{tmp}\Ytiv.RuntimeSetup.exe'),
    '--deploy --silent', ExpandConstant('{app}'), SW_HIDE, ewWaitUntilTerminated, Code) or (Code <> 0) then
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
  if not Exec(ExpandConstant('{app}\Ytiv.RuntimeSetup.exe'), '--cleanup ' + Choice + ' --silent', '', SW_HIDE,
    ewWaitUntilTerminated, Code) or (Code <> 0) then
    RaiseException('清理未完成。请退出 Ytiv，检查配置、凭据及浏览器注册后重试。');
  if not UninstallSilent then
    MsgBox('请在Chrome 和 Edge 的每个配置的扩展管理页手动移除 Ytiv。', mbInformation, MB_OK);
end;
