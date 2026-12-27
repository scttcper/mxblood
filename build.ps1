#Requires -Version 7.0
[CmdletBinding()]
param(
    [switch]$Test,
    [switch]$SkipGpu,
    [switch]$Installer,
    [ValidatePattern('^[0-9a-fA-F]{40}$')][string]$SigningThumbprint
)

$ErrorActionPreference = 'Stop'
if ($SigningThumbprint) {
    $signTool = (Get-Command signtool.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $signArgs = "sign /sha1 $SigningThumbprint /fd SHA256 /tr http://timestamp.digicert.com /td SHA256"
}
function Assert-Signed([string]$File) {
    $signature = Get-AuthenticodeSignature -LiteralPath $File
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Thumbprint -ne $SigningThumbprint -or
        !$signature.TimeStamperCertificate) { throw "Missing or incorrect signature on $File" }
}
function Write-Checksum([string]$File) {
    $hash = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $(Split-Path -Leaf $File)" | Set-Content -LiteralPath "$File.sha256" -Encoding ascii
}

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
    $appVersion = (Get-Item "$out/MXBlood.exe").VersionInfo.ProductVersion
    if ($appVersion -notmatch '^\d+\.\d+\.\d+$' -or (Get-Item "$out/mxagent.exe").VersionInfo.ProductVersion -ne $appVersion) {
        throw 'Use the same three-part version in editor/package.blood and mapper/package.blood.'
    }
    if ($env:GITHUB_REF_TYPE -eq 'tag' -and $env:GITHUB_REF_NAME -ne "v$appVersion") {
        throw "The selected tag must match v$appVersion."
    }
    if ($SigningThumbprint) {
        foreach ($file in "$out/MXBlood.exe", "$out/mxagent.exe") {
            & $signTool ($signArgs.Split(' ')) $file
            if ($LASTEXITCODE -ne 0) { throw "Failed to sign $file." }
            Assert-Signed $file
        }
    }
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
    Write-Checksum $zip
    Write-Host "Built $out\MXBlood.exe and $zip"

    if ($Installer) {
        $compiler = & "$PSScriptRoot/scripts/inno.ps1"
        $options = @('--quiet', '--no-ide-signtools', "--define=Version=$appVersion")
        if ($SigningThumbprint) {
            $options += '--define=Signed'
            $options += '--signtool=authenticode=$q' + $signTool + '$q ' + $signArgs + ' $f'
        }
        if ($Test) { & "$PSScriptRoot/scripts/test-installer.ps1" -Compiler $compiler -Version $appVersion }
        & $compiler @options "$PSScriptRoot/scripts/windows.iss"
        if ($LASTEXITCODE -ne 0) { throw 'Windows setup compilation failed.' }
        $setup = Join-Path $PSScriptRoot "build/MXBlood-$appVersion-windows-x64-setup.exe"
        if ($SigningThumbprint) { Assert-Signed $setup }
        Write-Checksum $setup
        Write-Host "Built $setup"
    }
} finally { Pop-Location }
