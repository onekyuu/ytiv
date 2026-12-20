param([switch]$StageOnly)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$chrome = (Resolve-Path "$root\..\..\extensions\chrome").Path
$onWindows = $env:OS -eq 'Windows_NT'
if (!$StageOnly) {
    if (!$onWindows) { throw '请在 Windows 上编译安装器，或指定 -StageOnly 只生成发布文件。' }
    $compiler = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
        "$env:ProgramFiles\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (!$compiler) { throw '需要 Inno Setup 6' }
}
$version = ([xml](Get-Content "$root\Directory.Build.props" -Raw)).Project.PropertyGroup.Version
$out = Join-Path $root 'bin/installer'
$stage = Join-Path $out "payload-$([guid]::NewGuid().ToString('N'))"
$npm = if ($onWindows) { 'npm.cmd' } else { 'npm' }
& $npm --prefix $chrome test
if ($LASTEXITCODE) { throw '扩展测试失败' }
foreach ($name in 'Ytiv.Desktop', 'Ytiv.Host') {
    dotnet publish (Join-Path $root $name) -r win-x64 -c Release --self-contained false `
        -o (Join-Path $stage $name) -p:EnableWindowsTargeting=true -p:SatelliteResourceLanguages=zh-Hans `
        -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None
    if ($LASTEXITCODE) { throw "发布失败 $name" }
    if ($onWindows) {
        $exe = Get-Item -LiteralPath "$stage\$name\$name.exe"
        if (!$exe.VersionInfo.ProductVersion.StartsWith($version)) { throw '版本不符' }
        Write-Output "$name $version $((Get-AuthenticodeSignature $exe.FullName).Status)"
    }
}
dotnet build (Join-Path $PSScriptRoot 'RuntimeSetup') -c Release -o (Join-Path $stage 'RuntimeSetup') -p:DebugType=None
if ($LASTEXITCODE) { throw '运行时引导程序构建失败' }
& "$PSScriptRoot/verify-payload.ps1" -Stage $stage
$assets = @('manifest.json','popup.html','blocked.html','blocked.css','icon-32.png','icon-64.png','icon-128.png')
$assets += Get-ChildItem "$chrome\src\*.ts" | ForEach-Object { $_.BaseName + '.js' }
New-Item -ItemType Directory -Path "$stage\Chrome" | Out-Null
foreach ($file in $assets) {
    Copy-Item -LiteralPath "$chrome\dist\$file" -Destination "$stage\Chrome"
}
$assets | ForEach-Object { 'Type: files; Name: "{app}\Chrome\' + $_ + '"' } |
    Set-Content -LiteralPath "$stage\assets.iss" -Encoding ascii
if ($StageOnly) {
    Write-Output "Stage: $stage"
    return
}
& $compiler /Q "/DSourceRoot=$stage" "/DProductVersion=$version" "/O$out" "$PSScriptRoot\Ytiv.iss"
if ($LASTEXITCODE) { throw '安装器编译失败' }
$setup = Get-Item -LiteralPath "$out\Ytiv-$version-win-x64.exe"
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $setup.FullName).Hash
"$hash  $($setup.Name)" | Set-Content -Encoding ascii -LiteralPath "$($setup.FullName).sha256"
Write-Output "$($setup.FullName) $((Get-AuthenticodeSignature $setup.FullName).Status) SHA256 $hash"
