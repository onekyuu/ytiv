[Setup]
AppId=local.ytiv.windows
AppName=Ytiv
AppVersion={#ProductVersion}
VersionInfoVersion={#GetVersionNumbersString(SourceRoot + "\Ytiv.Desktop\Ytiv.Desktop.exe")}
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
Compression=zip/1
UninstallDisplayIcon={app}\Ytiv.Desktop.exe

[Files]
Source: "{#SourceRoot}\Ytiv.Desktop\Ytiv.Desktop.exe"; DestDir: "{tmp}\payload"; Flags: deleteafterinstall
Source: "{#SourceRoot}\Ytiv.Host\Ytiv.Host.exe"; DestDir: "{tmp}\payload"; Flags: deleteafterinstall
Source: "{#SourceRoot}\Chrome\*"; DestDir: "{tmp}\payload\Chrome"; Flags: deleteafterinstall
Source: "{#SourceRoot}\Chrome\manifest.json"; DestDir: "{tmp}"; DestName: "ytiv-ready.json"; Flags: deleteafterinstall; AfterInstall: ActivateRelease

[Icons]
Name: "{userprograms}\Ytiv"; Filename: "{app}\Ytiv.Desktop.exe"

[UninstallDelete]
Type: files; Name: "{app}\Ytiv.Desktop.exe"
Type: files; Name: "{app}\Ytiv.Host.exe"
#include SourceRoot + "\assets.iss"
Type: dirifempty; Name: "{app}\Chrome"

[Code]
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
