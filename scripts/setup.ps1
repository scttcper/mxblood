#Requires -Version 7.0
# Dot-source from build.ps1 or an interactive prompt. All environment
# changes are confined to this PowerShell process.
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'X64') {
    throw 'Use x64 PowerShell on Windows 10 or 11.'
}
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $root '.tools'
$env:BLOOD_TOOLCHAIN = 'local'
if (!$env:BLOOD_CPU) { $env:BLOOD_CPU = 'x86-64' }
$version = [regex]::Match((Get-Content "$root/workspace.blood" -Raw), 'toolchain:\s*"(\d+\.\d+\.\d+)"').Groups[1].Value
$hash, $asset = (Get-Content "$PSScriptRoot/blood-windows.sha256" -Raw).Trim() -split '\s+'
if (!$version -or $hash -notmatch '^[0-9a-f]{64}$' -or $asset -cne "blood-$version-windows-x86_64.zip") {
    throw 'Update the Windows checksum and workspace compiler pin together.'
}

# Support a portable LLVM, VC tools and Windows SDK in this checkout as
# well as a standard LLVM + Visual Studio C++ installation.
$native = Join-Path $tools 'native'
if (Test-Path "$native/LLVM/bin/clang.exe") {
    $env:PATH = "$native\LLVM\bin;$env:PATH"
}
if (Test-Path "$native/Contents/VC/Tools/MSVC") {
    $vc = (Get-ChildItem "$native/Contents/VC/Tools/MSVC" -Directory | Sort-Object Name -Descending | Select-Object -First 1).FullName
    $inc = (Get-ChildItem "$native/c/Include" -Directory | Sort-Object Name -Descending | Select-Object -First 1).FullName
    $env:INCLUDE = "$vc\include;$inc\ucrt;$inc\shared;$inc\um;$inc\winrt"
    $env:LIB = "$vc\lib\x64;$native\c\ucrt\x64;$native\c\um\x64"
}

$bin = Join-Path $tools 'bin'
if (!(Test-Path "$bin/blood.exe")) {
    New-Item -ItemType Directory -Force $tools | Out-Null
    $temp = Join-Path $tools ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory $temp | Out-Null
    try {
        Write-Host "Downloading Blood $version for Windows"
        Invoke-WebRequest "https://github.com/anomalyco/blood/releases/download/v$version/$asset" -OutFile "$temp/$asset"
        if ((Get-FileHash "$temp/$asset" -Algorithm SHA256).Hash -ne $hash) {
            throw 'Blood download failed SHA-256 verification.'
        }
        tar.exe -xf "$temp/$asset" -C $temp bin share LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt
        if ($LASTEXITCODE -ne 0) { throw 'Could not extract Blood.' }
        foreach ($name in 'share','bin','LICENSE','THIRD-PARTY-NOTICES.md','UNICODE-LICENSE.txt') {
            if (Test-Path "$tools/$name") { throw "Move the existing $tools/$name aside before setup." }
        }
        foreach ($name in 'share','LICENSE','THIRD-PARTY-NOTICES.md','UNICODE-LICENSE.txt','bin') {
            Move-Item -LiteralPath "$temp/$name" -Destination $tools
        }
    } finally {
        if ((Split-Path -Parent (Resolve-Path $temp).Path) -eq $tools) {
            Remove-Item -LiteralPath $temp -Force -Recurse
        }
    }
}
$env:PATH = "$bin;$env:PATH"
if ((blood --version) -notlike "blood $version *") {
    throw "Expected Blood $version. Move the previous .tools folder aside before updating."
}
Push-Location $root
try {
    # A fresh runner needs package receipts before frozen checks can run.
    $lockHash = (Get-FileHash -LiteralPath package.lock).Hash
    blood pkg fetch
    if ($LASTEXITCODE -ne 0) { throw 'Could not verify locked Blood dependencies.' }
    if ((Get-FileHash -LiteralPath package.lock).Hash -ne $lockHash) {
        throw 'Blood changed package.lock during setup. Review the dependency pins.'
    }
    blood check --frozen
    if ($LASTEXITCODE -ne 0) { throw 'Blood check failed.' }
} finally { Pop-Location }
