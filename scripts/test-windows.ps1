#Requires -Version 7.0
param([Parameter(Mandatory)][string]$Folder, [switch]$SkipGpu)

$ErrorActionPreference = 'Stop'
$agent = Join-Path $Folder 'mxagent.exe'
function Invoke-AgentCheck([string]$Argument) {
    $process = Start-Process -WindowStyle Hidden -FilePath $agent -ArgumentList $Argument -PassThru
    if (!$process.WaitForExit(5000)) {
        $process.Kill()
        throw "Test helper timed out for $Argument"
    }
    return $process.ExitCode
}

# Idle mode uses isolated kernel objects. No HID handles, key injection,
# startup changes, real settings, or signals to a running live helper.
if ((Invoke-AgentCheck '--status-test') -eq 0) { throw 'Another idle test is running.' }
$first = Start-Process -WindowStyle Hidden -FilePath $agent -ArgumentList '--idle-test' -PassThru
try {
    for ($attempt = 0; $attempt -lt 40; ++$attempt) {
        if ((Invoke-AgentCheck '--status-test') -eq 0) { break }
        Start-Sleep -Milliseconds 100
    }
    if ($attempt -eq 40 -or $first.HasExited) { throw 'The test helper failed to start.' }
    if ((Invoke-AgentCheck '--idle-test') -ne 0 -or $first.HasExited) {
        throw 'Duplicate helper was not rejected cleanly.'
    }
} finally {
    if (!$first.HasExited) {
        $null = Invoke-AgentCheck '--stop-test'
        if (!$first.WaitForExit(5000)) {
            $first.Kill()
            throw 'The test helper did not stop.'
        }
    }
}
if ($first.ExitCode -ne 0 -or (Invoke-AgentCheck '--status-test') -eq 0) {
    throw 'The test helper failed to release the session.'
}
Write-Host 'Helper exclusivity and shutdown passed.'
if ($SkipGpu) { return }

$preview = Join-Path (Split-Path $Folder) 'previews'
New-Item -ItemType Directory -Force $preview | Out-Null
$pages = @{
    devices = '--list'; grid = '--all'; setup = '--setup'; actions = '--setup --picker'
    anywhere = '--setup --model=7'; vertical = '--setup --model=10'; ergo = '--setup --model=12'
    guide = '--guide --fresh --empty'; preferences = '--settings'
}
foreach ($page in $pages.Keys) {
    $image = Join-Path $preview "$page.png"
    $params = '--headless-render "' + $image + '" --frames 4 --compact ' + $pages[$page]
    $start = [DateTime]::UtcNow.AddSeconds(-1)
    $proc = Start-Process -FilePath "$Folder/MXBlood.exe" -ArgumentList $params -WindowStyle Hidden -PassThru
    if (!$proc.WaitForExit(30000)) {
        $proc.Kill()
        throw "Editor timed out rendering $page."
    }
    if ($proc.ExitCode -ne 0 -or !(Test-Path $image) -or (Get-Item $image).LastWriteTimeUtc -lt $start -or
        (Get-Item $image).Length -lt 4096) { throw "Failed to render $page." }
}
Write-Host 'Direct3D editor previews passed.'
