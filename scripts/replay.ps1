#Requires -Version 7.0
# No production flags or runtime hooks for simulation. Substitute the native
# transport only in a private build, with isolated working and settings paths.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$scratch = Join-Path $root "build/replay-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $scratch | Out-Null
Push-Location $scratch
try {
    Copy-Item "$root/core","$root/mapper" -Destination . -Recurse
    Rename-Item mapper/windows.c transport.h
    Copy-Item "$PSScriptRoot/windows-replay.c" mapper/windows.c
    'Workspace { members: ["core", "mapper"] }' | Set-Content workspace.blood
    blood build mapper.main --frozen -o replay.exe
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the Windows replay.' }

    # MXP1 with a named profile on the 3S only. Map the rear and front to
    # Copy and Middle click. The fake mouse triggers the reload mid-session.
    New-Item -ItemType Directory MXBlood | Out-Null
    $record = [byte[]]::new(64)
    $actions = [byte[]](1,2,0,0,3,3,4,5,6)
    $actions.CopyTo($record, 0)
    $actions.CopyTo($record, 9)
    $profile = $record.Clone()
    $profile[0] = 7
    $profile[1] = 16
    $profile[18] = 1
    $profile[19] = 65
    $data = [byte[]](@(77,88,80,49,4,0,0,3) + $record * 3 + $profile)
    [IO.File]::WriteAllBytes("$scratch/next", $data)
    $start = [Diagnostics.ProcessStartInfo]::new("$scratch/replay.exe")
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.WorkingDirectory = $scratch
    $start.Environment['LOCALAPPDATA'] = $scratch
    $proc = [Diagnostics.Process]::Start($start)
    if (!$proc.WaitForExit(10000)) {
        $proc.Kill()
        throw 'Windows replay timed out.'
    }
    if ($proc.ExitCode -ne 0 -or !(Test-Path MXBlood/profiles)) {
        throw "Replay failed. Check windows-replay.c line $($proc.ExitCode)."
    }
    Write-Host 'HID++ setup, gestures, keyboard and mouse input, profile reload and restore passed.'
} finally {
    Pop-Location
    if ((Split-Path -Parent (Resolve-Path $scratch).Path) -eq (Join-Path $root 'build')) {
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
