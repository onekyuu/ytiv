param([Parameter(Mandatory)][string]$Stage)

$ErrorActionPreference = 'Stop'
# Keep enough room for app growth but catch a bundled runtime in either program.
$limits = @{ 'Ytiv.Desktop' = 40MB; 'Ytiv.Host' = 2MB }
$oversized = @()
foreach ($name in $limits.Keys) {
    $files = @(Get-ChildItem -LiteralPath (Join-Path $Stage $name) -Force | Where-Object {
        !($_.Name -eq '.ytiv-runtime' -and $_.LinkType -eq 'Junction')
    })
    if ($files.Count -ne 1 -or $files[0].Name -ne "$name.exe") {
        throw "Expected only $name.exe in the publish directory"
    }
    $exe = $files[0]
    $reader = [IO.BinaryReader]::new($exe.OpenRead())
    try {
        $reader.BaseStream.Position = 60
        $reader.BaseStream.Position = $reader.ReadInt32()
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Expected win-x64 PE: $name"
        }
    } finally { $reader.Dispose() }
    Write-Output "$name win-x64 $($exe.Length) bytes"
    if ($exe.Length -gt $limits[$name]) { $oversized += $name }
}
if ($oversized.Count) {
    throw "Check for a bundled runtime or unexpected dependencies: $($oversized -join ', ')"
}
if ($env:YTIV_RELEASE -or $env:YTIV_GOOGLE_CLIENT_ID -or $env:YTIV_GOOGLE_CLIENT_SECRET) {
    node (Join-Path $PSScriptRoot '../../../.github/scripts/artifacts.mjs') google windows (Join-Path $Stage 'Ytiv.Desktop/Ytiv.Desktop.exe')
    if ($LASTEXITCODE) { throw 'Windows Google desktop client verification failed' }
}
