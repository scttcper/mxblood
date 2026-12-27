#Requires -Version 7.0
# Keep the verified portable compiler in the ignored tool cache.
$ErrorActionPreference = 'Stop'
$tools = Join-Path (Split-Path -Parent $PSScriptRoot) '.tools'
$version = '7.1.1'
$sha256 = '8a5a6711c3766a6e5fb74f280ba0e3551e719ce94538d901fdbd1f8f9920b3f0'
$folder = Join-Path $tools "inno-$version"
$compiler = Join-Path $folder 'ISCC.exe'
if (!(Test-Path -LiteralPath $compiler)) {
    $asset = "innosetup-$version-x64.exe"
    $tag = 'is-' + $version.Replace('.', '_')
    $tmp = Join-Path $tools ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $exe = Join-Path $tmp $asset
        Invoke-WebRequest "https://github.com/jrsoftware/issrc/releases/download/$tag/$asset" -OutFile $exe
        if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -ne $sha256) {
            throw 'Inno Setup checksum mismatch.'
        }
        $argsList = '/PORTABLE=1 /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /DIR="' + $tmp + '\compiler"'
        $proc = Start-Process -FilePath $exe -ArgumentList $argsList -WindowStyle Hidden -Wait -PassThru
        if ($proc.ExitCode -ne 0 -or !(Test-Path "$tmp/compiler/ISCC.exe")) {
            throw "Inno Setup extraction failed ($($proc.ExitCode))."
        }
        if (Test-Path -LiteralPath $folder) { throw "Incomplete compiler at $folder" }
        Move-Item -LiteralPath "$tmp/compiler" -Destination $folder
    } finally {
        if ((Split-Path -Parent (Resolve-Path $tmp).Path) -eq $tools) {
            Remove-Item -LiteralPath $tmp -Recurse -Force
        }
    }
}
$compiler
