param([switch]$StageOnly)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$artifacts = Join-Path $root '../../.github/scripts/artifacts.mjs'
node $artifacts google windows
if ($LASTEXITCODE) { throw '请检查 Windows 的 Google 桌面客户端配置' }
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
$numeric = ($version -split '-')[0] + '.0'
if ($env:YTIV_RELEASE) {
    $version = $env:YTIV_RELEASE
    $numeric = $env:YTIV_NUMERIC
    if ($version -notmatch '^\d+\.\d+\.\d+(-beta\.\d+)?$' -or $numeric -notmatch '^\d+\.\d+\.\d+\.\d+$') {
        throw '版本参数无效'
    }
}
$versionArgs = @("-p:Version=$version", "-p:FileVersion=$numeric")
$out = Join-Path $root 'bin/installer'
$stage = Join-Path $out "payload-$([guid]::NewGuid().ToString('N'))"
$npm = if ($onWindows) { 'npm.cmd' } else { 'npm' }
$desktopSecret = $env:YTIV_GOOGLE_CLIENT_SECRET
try {
    $env:YTIV_GOOGLE_CLIENT_SECRET = $null
    & $npm --prefix $chrome test
    if ($LASTEXITCODE) { throw '扩展测试失败' }
    foreach ($name in 'Ytiv.Desktop', 'Ytiv.Host') {
        $clientArgs = @()
        if ($name -eq 'Ytiv.Desktop' -and $env:YTIV_GOOGLE_CLIENT_ID) {
            $clientArgs = @("-p:YtivGoogleClientId=$env:YTIV_GOOGLE_CLIENT_ID")
            $env:YTIV_GOOGLE_CLIENT_SECRET = $desktopSecret
        }
        dotnet publish (Join-Path $root $name) -r win-x64 -c Release --self-contained false `
            -o (Join-Path $stage $name) -p:EnableWindowsTargeting=true -p:SatelliteResourceLanguages=zh-Hans `
            @versionArgs @clientArgs -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None
        if ($LASTEXITCODE) { throw "发布失败 $name" }
        $env:YTIV_GOOGLE_CLIENT_SECRET = $null
    }
    dotnet build (Join-Path $PSScriptRoot 'RuntimeSetup') -c Release -o (Join-Path $stage 'RuntimeSetup') @versionArgs -p:DebugType=None
    if ($LASTEXITCODE) { throw '运行时引导程序构建失败' }
} finally {
    $env:YTIV_GOOGLE_CLIENT_SECRET = $desktopSecret
}
& "$PSScriptRoot/verify-payload.ps1" -Stage $stage
$assets = @('manifest.json','popup.html','blocked.html','blocked.css','icon-32.png','icon-64.png','icon-128.png')
$assets += Get-ChildItem "$chrome\src\*.ts" | ForEach-Object { $_.BaseName + '.js' }
New-Item -ItemType Directory -Path "$stage\Chrome" | Out-Null
foreach ($file in $assets) {
    Copy-Item -LiteralPath "$chrome\dist\$file" -Destination "$stage\Chrome"
}
$assets | ForEach-Object { 'Type: files; Name: "{app}\Chrome\' + $_ + '"' } |
    Set-Content -LiteralPath "$stage\assets.iss" -Encoding ascii
if ($env:YTIV_RELEASE) {
    node $artifacts extension (Join-Path $stage 'Chrome')
    if ($LASTEXITCODE) { throw '扩展身份或版本不符' }
}
if ($onWindows) {
    foreach ($program in 'Ytiv.Desktop/Ytiv.Desktop.exe','Ytiv.Host/Ytiv.Host.exe','RuntimeSetup/Ytiv.RuntimeSetup.exe') {
        $exe = Get-Item -LiteralPath (Join-Path $stage $program)
        if (($exe.VersionInfo.ProductVersion -split '\+')[0] -ne $version -or
            $exe.VersionInfo.FileVersion -ne $numeric) { throw "版本不符 $program" }
        $status = (Get-AuthenticodeSignature $exe.FullName).Status
        Write-Output "$program $version $status"
        if ($program -notlike 'RuntimeSetup/*') {
            $binding = Start-Process -FilePath "$stage\RuntimeSetup\Ytiv.RuntimeSetup.exe" -ArgumentList '--bind --silent' `
                -WorkingDirectory $exe.DirectoryName -WindowStyle Hidden -Wait -PassThru
            if ($binding.ExitCode) { throw "无法为 $program 配置本机运行时" }
        }
        if ($env:YTIV_RELEASE -and $status -ne 'NotSigned') {
            throw "请核对签名并更新发布说明 $program $status"
        }
    }
}
if ($StageOnly) {
    Write-Output "Stage: $stage"
    return
}
& $compiler /Q "/DSourceRoot=$stage" "/DProductVersion=$version" "/DNumericVersion=$numeric" "/O$out" "$PSScriptRoot\Ytiv.iss"
if ($LASTEXITCODE) { throw '安装器编译失败' }
$setup = Get-Item -LiteralPath "$out\Ytiv-$version-win-x64.exe"
if ($env:YTIV_RELEASE) {
    # Inno Setup writes the two strings into fixed-width, space-padded version resources.
    $productVersion = $setup.VersionInfo.ProductVersion.TrimEnd(' ')
    $fileVersion = $setup.VersionInfo.FileVersion.TrimEnd(' ')
    Write-Output "Installer ProductVersion=[$productVersion] FileVersion=[$fileVersion]"
    if ($productVersion -cne $version -or $fileVersion -cne $numeric) {
        throw "安装器版本与标签不符，预期 ProductVersion=[$version] FileVersion=[$numeric]"
    }
    if ((Get-AuthenticodeSignature $setup.FullName).Status -ne 'NotSigned') {
        throw '请核对安装器签名并更新发布说明'
    }
}
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $setup.FullName).Hash
"$hash  $($setup.Name)" | Set-Content -Encoding ascii -LiteralPath "$($setup.FullName).sha256"
Write-Output "$($setup.FullName) $((Get-AuthenticodeSignature $setup.FullName).Status) SHA256 $hash"
