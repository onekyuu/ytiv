$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$chrome = (Resolve-Path "$root\..\..\extensions\chrome").Path
$compiler = @("$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 6\ISCC.exe", "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe") |
    Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (!$compiler) { throw '需要 Inno Setup 6' }
$version = ([xml](Get-Content "$root\Directory.Build.props" -Raw)).Project.PropertyGroup.Version
$out = "$root\bin\installer"
$stage = "$out\payload-$([guid]::NewGuid().ToString('N'))"
npm.cmd --prefix $chrome test
if ($LASTEXITCODE) { throw '扩展测试失败' }
foreach ($name in 'Ytiv.Desktop', 'Ytiv.Host') {
    dotnet publish "$root\$name" -r win-x64 -c Release --self-contained true -o "$stage\$name" `
        -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=None
    if ($LASTEXITCODE) { throw "发布失败 $name" }
    $files = @(Get-ChildItem -LiteralPath "$stage\$name" -Force)
    if ($files.Count -ne 1 -or $files[0].Name -ne "$name.exe") { throw "发布包含非预期文件 $name" }
    $exe = $files[0]
    $reader = [IO.BinaryReader]::new($exe.OpenRead())
    try {
        $reader.BaseStream.Position = 60
        $reader.BaseStream.Position = $reader.ReadInt32() + 4
        if ($reader.ReadUInt16() -ne 0x8664) { throw '不是 x64 文件' }
    } finally { $reader.Dispose() }
    if (!$exe.VersionInfo.ProductVersion.StartsWith($version)) { throw '版本不符' }
    Write-Output "$name $version win-x64 $((Get-AuthenticodeSignature $exe.FullName).Status)"
}
$assets = @('manifest.json','popup.html','blocked.html','blocked.css','icon-32.png','icon-64.png','icon-128.png')
$assets += Get-ChildItem "$chrome\src\*.ts" | ForEach-Object { $_.BaseName + '.js' }
New-Item -ItemType Directory -Path "$stage\Chrome" | Out-Null
foreach ($file in $assets) {
    Copy-Item -LiteralPath "$chrome\dist\$file" -Destination "$stage\Chrome"
}
$assets | ForEach-Object { 'Type: files; Name: "{app}\Chrome\' + $_ + '"' } |
    Set-Content -LiteralPath "$stage\assets.iss" -Encoding ascii
& $compiler /Q "/DSourceRoot=$stage" "/DProductVersion=$version" "/O$out" "$PSScriptRoot\Ytiv.iss"
if ($LASTEXITCODE) { throw '安装器编译失败' }
$setup = Get-Item -LiteralPath "$out\Ytiv-$version-win-x64.exe"
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $setup.FullName).Hash
"$hash  $($setup.Name)" | Set-Content -Encoding ascii -LiteralPath "$($setup.FullName).sha256"
Write-Output "$($setup.FullName) $((Get-AuthenticodeSignature $setup.FullName).Status) SHA256 $hash"
