#Requires -Version 7.0
param([Parameter(Mandatory)][string]$Compiler, [Parameter(Mandatory)][version]$Version)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$id = [guid]::NewGuid().ToString('N').Substring(0, 12)
$product = "MXBlood Test $id"
$app = Join-Path $env:LOCALAPPDATA "Programs\$product"
$agent = Join-Path $app 'mxagent.exe'
$uninstall = Join-Path $app 'unins000.exe'
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) "$product.lnk"
$entry = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$($product)_is1"
# Never exercise the real Windows startup key or MXBlood settings in a test.
$key = "HKCU:\Software\$product"
$value = "$product Shortcuts"
$temp = Join-Path $root "build/installer-$id"
$source = Join-Path $root 'build/windows/MXBlood'

function New-TestSetup([string]$Number) {
    $flags = @('--quiet', '--no-ide-signtools', "--define=TestId=$id", "--define=Version=$Number",
        "--output-dir=$temp", "--output-filename=setup-$Number")
    & $Compiler @flags "$PSScriptRoot/windows.iss" | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'Test setup compilation failed.' }
    return "$temp\setup-$Number.exe"
}

function Invoke-Setup([string]$File, [string]$Phase, [switch]$ExpectFailure) {
    $options = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG="' + $temp + '\' + $Phase + '.log"'
    $proc = Start-Process -FilePath $File -ArgumentList $options -WindowStyle Hidden -PassThru
    if (!$proc.WaitForExit(45000)) { throw "Setup timed out during $Phase." }
    # The uninstaller delegates its own deletion to a temporary process.
    if ($File -eq $uninstall -and $proc.ExitCode -eq 0) {
        for ($i = 0; $i -lt 100 -and (Test-Path $app); ++$i) { Start-Sleep -Milliseconds 100 }
    }
    if (($proc.ExitCode -eq 0) -eq $ExpectFailure.IsPresent) {
        throw "Unexpected exit $($proc.ExitCode) during $Phase. See $temp\$Phase.log"
    }
}

function Get-InstalledAgent {
    Get-Process -Name mxagent -ErrorAction SilentlyContinue | Where-Object Path -EQ $agent
}

function Wait-InstalledAgent {
    for ($i = 0; $i -lt 50; ++$i) {
        $current = Get-InstalledAgent
        if ($current -and !$current.HasExited) { return $current }
        Start-Sleep -Milliseconds 100
    }
    throw "Test helper did not resume. See $temp"
}

function Assert-Install([string]$Number) {
    if ((Get-ItemPropertyValue $entry DisplayVersion) -ne $Number) { throw 'Wrong installed version.' }
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    if ($link.TargetPath -ne "$app\MXBlood.exe") { throw 'Incorrect Start menu entry.' }
    $files = @('MXBlood.exe', 'mxagent.exe') + @(Get-ChildItem "$root/mac/artwork/*.png" | ForEach-Object { "artwork\$($_.Name)" })
    foreach ($file in $files) {
        if ((Get-FileHash "$app\$file").Hash -ne (Get-FileHash "$source\$file").Hash) {
            throw "Installed payload mismatch for $file."
        }
    }
}

if ((Test-Path $app) -or (Test-Path $key) -or (Test-Path $entry) -or (Test-Path $shortcut)) {
    throw 'Unexpected test identity collision.'
}
New-Item -ItemType Directory -Path $temp | Out-Null
New-Item -Path $key | Out-Null
try {
    $old = New-TestSetup '0.0.1'
    $current = New-TestSetup $Version
    Invoke-Setup $old 'install'
    Assert-Install '0.0.1'
    if (Get-InstalledAgent) { throw 'Fresh setup enabled shortcuts.' }
    Set-ItemProperty $key $value ('"' + $agent + '"')
    $first = Start-Process -WindowStyle Hidden -FilePath $agent -ArgumentList '--idle-test' -PassThru
    if ($first.WaitForExit(400)) { throw 'Could not start the installed test helper.' }
    $lock = [IO.File]::OpenRead("$app\MXBlood.exe")
    try {
        Invoke-Setup $current 'locked-editor' -ExpectFailure
        if ($first.HasExited) { throw 'Locked editor interrupted the helper.' }
    } finally { $lock.Dispose() }
    Invoke-Setup $current 'upgrade'
    Assert-Install $Version
    $second = Wait-InstalledAgent
    if (!$first.HasExited -or $first.ExitCode -ne 0 -or $second.Id -eq $first.Id -or
        (Get-ItemPropertyValue $key $value) -ne ('"' + $agent + '"')) {
        throw 'Upgrade failed to preserve the running state and startup choice.'
    }
    # Keep the process handle open so the exit code survives uninstallation.
    $null = $second.Handle
    Invoke-Setup $old 'downgrade' -ExpectFailure
    if ($second.HasExited) { throw 'Rejected downgrade interrupted the helper.' }
    Assert-Install $Version
    Invoke-Setup $uninstall 'remove'
    if (!$second.WaitForExit(3000) -or $second.ExitCode -ne 0 -or (Test-Path $entry) -or
        (Test-Path $app) -or (Test-Path $shortcut) -or (Get-Item $key).Property -contains $value) {
        throw "Uninstall failed. Exit $($second.ExitCode), registration $(Test-Path $entry), files $(Test-Path $app), shortcut $(Test-Path $shortcut), startup $((Get-Item $key).Property -contains $value)"
    }

    Set-ItemProperty $key $value '"D:\Portable\mxagent.exe"'
    Invoke-Setup $current 'reinstall'
    Invoke-Setup $current 'repair'
    if (Get-InstalledAgent) { throw 'Repair enabled a paused helper.' }
    Invoke-Setup $uninstall 'remove-again'
    if ((Get-ItemPropertyValue $key $value) -ne '"D:\Portable\mxagent.exe"') {
        throw 'Uninstall changed the startup setting for another copy.'
    }
    Write-Host 'Per-user install, upgrade, restart, downgrade protection, repair and uninstall passed.'
} finally {
    if ((Test-Path $entry) -and (Test-Path -LiteralPath $uninstall)) {
        Invoke-Setup $uninstall 'cleanup'
    }
    Remove-Item -LiteralPath $key -Force
}
if ((Split-Path -Parent (Resolve-Path $temp).Path) -eq (Join-Path $root 'build')) {
    Remove-Item -LiteralPath $temp -Recurse -Force
}
