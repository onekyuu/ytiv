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
$version = (Get-Item "$folder\ISCC.exe").VersionInfo.FileVersion
if ($version -notmatch '^6\.7\.3(\.|$)') { throw "Unexpected ISCC version $version" }
Write-Output "Inno Setup $version"
