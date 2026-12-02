# Builds the Wild Cards of Azeroth download for friends:
#
#   release\<version>\WildCards-<version>.zip
#     WildCardsLauncher.exe     the launcher (installs, updates and plays on the Wild Cards server)
#     WildCards-files\          the release files it installs from (manifest.json + packages)
#     README.txt                what a friend does with it
#     LICENSE, THIRD-PARTY-NOTICES.md, SOURCE.txt
#
# Since 0.6.0 the download only plays: everyone plays on the one Wild Cards
# server (-Server), so no server, database or world goes in. Uses the client
# and addon already built in this tree, so build and test first. No Blizzard
# files go in: the card icons are made on each friend's PC from their own
# World of Warcraft 1.12.1.
#
#   tools\make-friend-package.ps1 [-Version 0.6.0] [-Repository owner/repo] [-Server play.example.com]
#
# -Repository makes the launcher look for updates on that GitHub repository's
# releases (and the package URLs point there); without it, the launcher only
# installs from the WildCards-files folder next to it.
param(
    [string]$Version = '',
    [string]$Repository = '',
    [string]$Server = 'play.cutieruby.xyz',   # the server the launcher plays on
    [string]$Notes = ''   # what's new, shown in the launcher
)
. "$PSScriptRoot\common.ps1"

if (-not $Version) { $Version = (Get-Content (Join-Path $RepoRoot 'VERSION') -Raw).Trim() }

$release = Join-Path $RepoRoot "release\$Version"
$stage = Join-Path $release 'stage'
$files = Join-Path $release 'WildCards-files'
if (Test-Path $release) { Remove-Item $release -Recurse -Force }
New-Item -ItemType Directory -Force $stage, $files | Out-Null

$client = Join-Path $RepoRoot 'client\target\release\WildCardsOfAzeroth.exe'
if (-not (Test-Path $client)) { throw "$client is missing: build the client (tools\build-client.ps1) first." }

function Get-Sha256([string]$Path) { (Get-FileHash $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

# ---- Stage each package as the folder tree it unpacks to (game folder root) --

function New-Package([string]$Name) {
    $dir = Join-Path $stage $Name
    New-Item -ItemType Directory -Force $dir | Out-Null
    return $dir
}

function Copy-Into([string]$PackageDir, [string]$Source, [string]$Relative) {
    $target = Join-Path $PackageDir $Relative
    New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
    Copy-Item $Source $target -Force
}

Write-Host '=== Launcher'
$launcherOut = Join-Path $stage 'launcher-build'
# Built outside tools\launcher\bin, so a launcher running from there (the
# server's tray icon) doesn't block the release.
$launcherBin = (Join-Path $release 'launcher-bin') + '\'
& dotnet publish (Join-Path $RepoRoot 'tools\launcher\WildCardsLauncher.csproj') -c Release -r win-x64 -nologo -v q "-p:Repository=$Repository" "-p:OutputPath=$launcherBin" -o $launcherOut
if ($LASTEXITCODE -ne 0) { throw 'The launcher build failed.' }
Remove-Item $launcherBin -Recurse -Force -ErrorAction SilentlyContinue
$launcherExe = Join-Path $launcherOut 'WildCardsLauncher.exe'
$pkg = New-Package 'launcher'
Copy-Into $pkg $launcherExe 'WildCardsLauncher.exe'

Write-Host '=== Client'
$pkg = New-Package 'client'
Copy-Into $pkg $client 'WildCardsOfAzeroth.exe'
Copy-Into $pkg (Join-Path $RepoRoot 'client\LICENSE-MIT') 'licenses\benilla-LICENSE-MIT'
Copy-Into $pkg (Join-Path $RepoRoot 'client\LICENSE-APACHE') 'licenses\benilla-LICENSE-APACHE'

Write-Host '=== Addon'
$pkg = New-Package 'addon'
$addonRoot = Join-Path $RepoRoot 'Interface\AddOns\WildCards'
Get-ChildItem $addonRoot -File -Recurse | Where-Object { $_.Name -ne 'WCIcons.lua' } | ForEach-Object {
    Copy-Into $pkg $_.FullName ("Interface\AddOns\WildCards\" + $_.FullName.Substring($addonRoot.Length + 1))
}
# The installed version (the launcher writes it to VERSION once the update is in).
Set-Content -Path (Join-Path $pkg 'VERSION') -Value $Version -Encoding ascii -NoNewline

# ---- None of the server goes in ------------------------------------------------

$serverFiles = Get-ChildItem $stage -Recurse -File | Where-Object {
    $_.FullName -notlike '*\launcher-build\*' -and $_.Name -match '^(mangosd|realmd|mariadbd?|mysqld|MapExtractor|VMapExtractor|MoveMapGenerator)\.exe$|^world\.sql$|\.(sql|conf|ini)$'
}
if ($serverFiles) { throw "These server files would ship to players: $($serverFiles.FullName -join ', ')" }

# ---- Nothing we ship may name this PC's user folder ---------------------------
# (compilers embed source paths; tools\build-client.ps1 maps them away)

$userDir = $env:USERPROFILE
$latin1 = [Text.Encoding]::GetEncoding(28591)
$leaks = foreach ($f in Get-ChildItem $stage -Recurse -File -Include *.exe, *.dll | Where-Object { $_.FullName -notlike '*\launcher-build\*' }) {
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $texts = @($latin1.GetString($bytes), [Text.Encoding]::Unicode.GetString($bytes))
    if ($bytes.Length -gt 1) { $texts += [Text.Encoding]::Unicode.GetString($bytes, 1, $bytes.Length - 1) }
    if ($texts | Where-Object { $_.IndexOf($userDir, [StringComparison]::OrdinalIgnoreCase) -ge 0 }) { $f.FullName }
}
if ($leaks) { throw "These files name your user folder ($userDir); rebuild them (the client with tools\build-client.ps1): $($leaks -join ', ')" }

# ---- Zip the packages and write the manifest ----------------------------------

$tag = "v$Version"
$packages = @()
foreach ($dir in Get-ChildItem $stage -Directory | Where-Object { $_.Name -ne 'launcher-build' }) {
    $name = $dir.Name
    $zipName = "$name-$Version.zip"
    $zip = Join-Path $files $zipName
    Write-Host "=== Packing $zipName"
    $entries = Get-ChildItem $dir.FullName -Recurse -File | Sort-Object FullName | ForEach-Object {
        [ordered]@{
            path = $_.FullName.Substring($dir.FullName.Length + 1).Replace('\', '/')
            size = $_.Length
            sha256 = Get-Sha256 $_.FullName
        }
    }
    Compress-Archive -Path (Join-Path $dir.FullName '*') -DestinationPath $zip -CompressionLevel Optimal
    $contentHash = (Get-FileHash -InputStream ([IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes((($entries | ForEach-Object { "$($_.path):$($_.sha256)" }) -join "`n")))) -Algorithm SHA256).Hash.ToLowerInvariant()
    $url = if ($Repository) { "https://github.com/$Repository/releases/download/$tag/$zipName" } else { "https://localhost/wildcards/$zipName" }
    $packages += [ordered]@{
        name = $name
        url = $url
        sha256 = Get-Sha256 $zip
        size = (Get-Item $zip).Length
        contentHash = $contentHash
        release = $tag
        files = @($entries)
    }
}

$notes = if ($Notes) { $Notes } else { "Wild Cards of Azeroth: card picks every level, stat cards every 5 levels, a second realm where you play a class with brand-new spells, all on the Wild Cards server at $Server." }
$manifest = [ordered]@{
    version = $Version
    productName = 'Wild Cards of Azeroth'
    realmName = 'Wild Cards'
    server = $Server
    releaseNotes = @([ordered]@{ version = $Version; notes = $notes })
    packages = $packages
}
$manifest | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $files 'manifest.json') -Encoding utf8

# ---- The friend download ---------------------------------------------------------

Copy-Item $launcherExe (Join-Path $release 'WildCardsLauncher.exe')
Copy-Item (Join-Path $RepoRoot 'LICENSE') (Join-Path $release 'LICENSE')
Copy-Item (Join-Path $RepoRoot 'THIRD-PARTY-NOTICES.md') (Join-Path $release 'THIRD-PARTY-NOTICES.md')
@"
Wild Cards of Azeroth $Version
==============================

You need your own World of Warcraft 1.12.1 (build 5875, English) game folder.
Wild Cards only reads it and never changes it, so you don't need a copy of it.

Everyone plays together on the Wild Cards server, $Server.

1. Sign up at https://$Server/signup : pick an account name and a password.
   You can play once the host lets you in; https://$Server/account shows
   whether you're in.
2. Unzip this download anywhere you like, for example D:\Games\Wild Cards.
   The game installs into this folder, so keep it.
3. Double-click WildCardsLauncher.exe. It finds your World of Warcraft 1.12.1
   folder by itself. If it can't, click Choose folder and pick the folder with WoW.exe.
4. Click Install, then Play.
5. Log in on the game's login screen with the account name and password you
   signed up with.

Already have Wild Cards? The launcher updates itself and keeps your settings.
Updating from 0.5 removes the world that ran on your own PC; its characters and
accounts are backed up first, in the WildCards\backups folder.

Wild Cards only reads your World of Warcraft folder and never changes it.
Nothing to set up on your router: the game connects to the server by itself.

Wild Cards of Azeroth is free software (GPL), built on Hordes of Azeroth, VMaNGOS and benilla.
It is not made or supported by Blizzard Entertainment and contains no Blizzard files.
"@ | Set-Content (Join-Path $release 'README.txt') -Encoding utf8
function Get-SubmoduleUrl([string]$Name) {
    (& git -C $RepoRoot config -f .gitmodules --get "submodule.$Name.url").Trim() -replace '\.git$', ''
}
$sourceNote = if ($Repository) {
    $commit = (& git -C $RepoRoot rev-parse --short HEAD).Trim()
    $clientCommit = (& git -C (Join-Path $RepoRoot 'client') rev-parse --short HEAD).Trim()
    @"
The source code of this version:

  launcher, addon and tools  https://github.com/$Repository  (commit $commit, tag $("v$Version"))
  client                     $(Get-SubmoduleUrl 'client')  (commit $clientCommit)

The server it plays on is built from $(Get-SubmoduleUrl 'server/core') (not in this download).
"@
} else {
    @"
You can ask the person who gave you this download for the exact source code of
this version, as the GPL lets you; they will publish it with each release.
"@
}
@"
Wild Cards of Azeroth is free software. The programs in this download are built from:

  - the Wild Cards launcher, addon and tools (GPL-3.0; a fork of Hordes of Azeroth by jonhaldors)
  - the Wild Cards client (MIT or Apache-2.0; a fork of benilla, https://github.com/samwhosung/benilla)

$sourceNote
"@ | Set-Content (Join-Path $release 'SOURCE.txt') -Encoding utf8

$friendZip = Join-Path $release "WildCards-$Version.zip"
Compress-Archive -Path (Join-Path $release 'WildCardsLauncher.exe'), $files, (Join-Path $release 'README.txt'), (Join-Path $release 'LICENSE'), (Join-Path $release 'THIRD-PARTY-NOTICES.md'), (Join-Path $release 'SOURCE.txt') -DestinationPath $friendZip -CompressionLevel Optimal
Remove-Item $stage -Recurse -Force

$size = '{0:N0} MB' -f ((Get-Item $friendZip).Length / 1MB)
Write-Host "=== Done: $friendZip ($size)"
