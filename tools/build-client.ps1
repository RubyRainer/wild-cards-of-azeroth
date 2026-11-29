# Builds the Wild Cards client (client\target\release\WildCardsOfAzeroth.exe).
#
#   tools\build-client.ps1
#
# Always build through this script: it maps the build machine's own folders
# (your Windows user folder, where Cargo keeps the libraries' source, and this
# checkout) to neutral names, so the .exe you hand to friends doesn't carry
# your user name in its error-message file paths. Building the same way every
# time also keeps Cargo's cache valid between builds.
. "$PSScriptRoot\common.ps1"

$client = Join-Path $RepoRoot 'client'
$cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
# rustc applies the last matching remap, so the most specific folders come last.
$flags = @(
    "--remap-path-prefix=$($env:USERPROFILE)=~",
    "--remap-path-prefix=$cargoHome=/cargo",
    "--remap-path-prefix=$client=/wildcards-client"
)
$env:CARGO_ENCODED_RUSTFLAGS = $flags -join [char]0x1f
Remove-Item Env:RUSTFLAGS -ErrorAction SilentlyContinue

Push-Location $client
try {
    & cargo build --release -p wildcards
    if ($LASTEXITCODE -ne 0) { throw 'The client build failed.' }
} finally {
    Pop-Location
}

$exe = Join-Path $client 'target\release\WildCardsOfAzeroth.exe'
$text = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($exe))
$leaks = [regex]::Matches($text, [regex]::Escape($env:USERPROFILE), 'IgnoreCase').Count
if ($leaks) { Write-Warning "$exe still names $($env:USERPROFILE) $leaks time(s)." }
Write-Host "=== Built $exe"
