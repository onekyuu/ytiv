param([Parameter(Mandatory)][string]$Stage)

# Run like an Explorer launch, independently of the SDK shell used to publish.
$ErrorActionPreference = 'Stop'
function Test-EntryPoint([string]$File, [string]$Arguments) {
    $info = [Diagnostics.ProcessStartInfo]::new((Get-Item -LiteralPath (Join-Path $Stage $File)).FullName, $Arguments)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    foreach ($key in @($info.Environment.Keys)) {
        if ($key -like 'DOTNET_ROOT*') { [void]$info.Environment.Remove($key) }
    }
    $info.Environment['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot"
    $info.Environment['DOTNET_DISABLE_GUI_ERRORS'] = '1'
    $process = [Diagnostics.Process]::Start($info)
    $process.StandardInput.Close()
    $output = $process.StandardOutput.ReadToEndAsync()
    $errors = $process.StandardError.ReadToEndAsync()
    if (!$process.WaitForExit(30000)) { throw "$File startup timed out" }
    if ($process.ExitCode -ne 0 -or $output.Result.Length) {
        Write-Error "$File $Arguments exit=$($process.ExitCode) $($errors.Result)" -ErrorAction Continue
        $script:failed = $true
    } else { Write-Output "OK $File $Arguments" }
    $process.Dispose()
}

$failed = $false
Test-EntryPoint 'RuntimeSetup/Ytiv.RuntimeSetup.exe' '--silent'
Test-EntryPoint 'RuntimeSetup/Ytiv.RuntimeSetup.exe' '--uninstall --silent'
Test-EntryPoint 'Ytiv.Desktop/Ytiv.Desktop.exe' '--verify-ui'
Test-EntryPoint 'Ytiv.Host/Ytiv.Host.exe' 'chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/'
# Binding must never replace a real directory, even if it is empty.
$collision = New-Item -ItemType Directory -Path (Join-Path $Stage ([guid]::NewGuid().ToString('N')))
$real = New-Item -ItemType Directory -Path (Join-Path $collision.FullName '.ytiv-runtime')
try {
    $helper = Join-Path $Stage 'RuntimeSetup/Ytiv.RuntimeSetup.exe'
    $check = Start-Process -FilePath $helper -WorkingDirectory $collision.FullName -WindowStyle Hidden `
        -ArgumentList '--bind --silent' -PassThru -Wait
    if ($check.ExitCode -eq 0 -or !(Test-Path -LiteralPath $real.FullName)) { throw 'Unsafe runtime binding' }
} finally {
    [IO.Directory]::Delete($real.FullName)
    [IO.Directory]::Delete($collision.FullName)
}
if ($failed) { throw 'Runtime detection or direct startup failed' }
