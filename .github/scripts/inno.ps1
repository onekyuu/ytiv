$ErrorActionPreference = 'Stop'
# SHA256 from the JRSoftware.InnoSetup 6.7.3 winget manifest.
$url = 'https://github.com/jrsoftware/issrc/releases/download/is-6_7_3/innosetup-6.7.3.exe'
$file = Join-Path $env:RUNNER_TEMP 'innosetup-6.7.3.exe'
Invoke-WebRequest -Uri $url -OutFile $file
if ((Get-FileHash $file -Algorithm SHA256).Hash -ne '9c73c3bae7ed48d44112a0f48e66742c00090bdb5bef71d9d3c056c66e97b732') {
    throw 'Unexpected Inno Setup download'
}
$folder = Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6'
$process = Start-Process $file -Wait -PassThru -ArgumentList "/CURRENTUSER /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR=`"$folder`""
if ($process.ExitCode) { throw "Inno Setup failed: $($process.ExitCode)" }

# ISCC.exe reports FileVersion 0.0.0.0. Check the loaded compiler engine without writing a setup file.
@'
#if DecodeVer(Ver) != "6.7.3"
  #error Unexpected Inno Setup compiler version
#endif
[Setup]
AppName=Ytiv compiler check
AppVersion=1
DefaultDirName={localappdata}\Programs\Ytiv
PrivilegesRequired=lowest
'@ | & "$folder\ISCC.exe" /O- -
if ($LASTEXITCODE) { throw "Inno Setup compiler check failed: $LASTEXITCODE" }
