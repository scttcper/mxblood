#Requires -Version 7.0
[CmdletBinding()]
param([switch]$Test, [switch]$SkipGpu)

$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    . "$PSScriptRoot/scripts/setup.ps1"
    if ($Test) {
        $flags = @('--frozen', '--release', '--guard')
        if ($SkipGpu) { $flags += @('--skip-tag', 'gpu') }
        blood test @flags
        if ($LASTEXITCODE -ne 0) { throw 'Blood tests failed.' }
        blood lint --frozen
        if ($LASTEXITCODE -ne 0) { throw 'Blood lint failed.' }
    }
    $out = Join-Path $PSScriptRoot 'build/windows/MXBlood'
    New-Item -ItemType Directory -Force "$out/artwork" | Out-Null
    blood build mapper.main --frozen --opt s -o "$out/mxagent.exe"
    if ($LASTEXITCODE -ne 0) { throw 'Could not build MXBlood Shortcuts.' }
    blood build editor.main --frozen --opt z -o "$out/MXBlood.exe"
    if ($LASTEXITCODE -ne 0) { throw 'Could not build the editor.' }
    $art = Get-ChildItem mac/artwork/*.png
    Copy-Item -LiteralPath $art.FullName -Destination "$out/artwork" -Force
    $assets = $art | ForEach-Object { "MXBlood/artwork/$($_.Name)" }
    if ($Test) {
        & "$PSScriptRoot/scripts/replay.ps1"
        & "$PSScriptRoot/scripts/test-windows.ps1" -Folder $out -SkipGpu:$SkipGpu
    }
    $zip = Join-Path $PSScriptRoot 'build/MXBlood-windows-x64.zip'
    tar.exe -a -cf $zip -C (Split-Path $out) MXBlood/MXBlood.exe MXBlood/mxagent.exe @assets
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the portable archive.' }
    Write-Host "Built $out\MXBlood.exe and $zip"
} finally { Pop-Location }
