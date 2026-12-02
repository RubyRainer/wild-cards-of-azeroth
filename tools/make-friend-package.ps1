# Builds the Wild Cards of Azeroth download for friends:
#
#   release\<version>\WildCards-<version>.zip
#     WildCardsLauncher.exe     the launcher (installs, plays, hosts, joins)
#     WildCards-files\          the release files it installs from (manifest.json + packages)
#     README.txt                what a friend does with it
#     LICENSE, THIRD-PARTY-NOTICES.md, SOURCE.txt
#
# Uses what is already built in this tree (server\run, the client, the addon)
# and dumps the world database as it is now, so build and test first. No
# Blizzard files go in: maps, icons and the like are made on each friend's PC
# from their own World of Warcraft 1.12.1.
#
#   tools\make-friend-package.ps1 [-Version 0.1.0] [-Repository owner/repo]
#
# -Repository makes the launcher look for updates on that GitHub repository's
# releases (and the package URLs point there); without it, the launcher only
# installs from the WildCards-files folder next to it.
param(
    [string]$Version = '',
    [string]$Repository = '',
    [string]$Notes = ''   # what's new, shown in the launcher
)
. "$PSScriptRoot\common.ps1"

if (-not $Version) { $Version = (Get-Content (Join-Path $RepoRoot 'VERSION') -Raw).Trim() }
if (-not (Test-DbUp)) { throw 'MariaDB is not running (tools\start-server.ps1 -DatabaseOnly starts it); the world database is dumped from it.' }

$release = Join-Path $RepoRoot "release\$Version"
$stage = Join-Path $release 'stage'
$files = Join-Path $release 'WildCards-files'
if (Test-Path $release) { Remove-Item $release -Recurse -Force }
New-Item -ItemType Directory -Force $stage, $files | Out-Null

$client = Join-Path $RepoRoot 'client\target\release\WildCardsOfAzeroth.exe'
foreach ($needed in @((Join-Path $RunDir 'mangosd.exe'), (Join-Path $RunDir 'realmd.exe'), $client)) {
    if (-not (Test-Path $needed)) { throw "$needed is missing: build the server and the client (tools\build-client.ps1) first." }
}

function Get-Sha256([string]$Path) { (Get-FileHash $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

$runtimeDlls = 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll'
function Copy-Runtime([string]$Target) {
    foreach ($dll in $runtimeDlls) { Copy-Item (Join-Path $env:WINDIR "System32\$dll") (Join-Path $Target $dll) -Force }
}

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

Write-Host '=== Server'
$pkg = New-Package 'server'
foreach ($file in 'mangosd.exe', 'realmd.exe', 'libeay32.dll', 'libmySQL.dll', 'mangosd.conf.dist', 'realmd.conf.dist') {
    Copy-Into $pkg (Join-Path $RunDir $file) "server\run\$file"
}
Copy-Runtime (Join-Path $pkg 'server\run')

$pkg = New-Package 'extractors'
foreach ($file in 'MapExtractor.exe', 'VMapExtractor.exe', 'VMapAssembler.exe', 'MoveMapGenerator.exe', 'config.json', 'offmesh.txt') {
    Copy-Into $pkg (Join-Path $RunDir "Extractors\$file") "server\run\Extractors\$file"
}
Get-ChildItem (Join-Path $RunDir 'Extractors') -Filter *.dll -ErrorAction SilentlyContinue | ForEach-Object { Copy-Into $pkg $_.FullName "server\run\Extractors\$($_.Name)" }
Copy-Runtime (Join-Path $pkg 'server\run\Extractors')

Write-Host '=== Config'
$pkg = New-Package 'config'
foreach ($file in 'mangosd.overrides.conf', 'mangosd-classes.overrides.conf', 'realmd.overrides.conf', 'mariadb.ini', 'create-databases.sql', 'navtiles.json') {
    Copy-Into $pkg (Join-Path $ConfigDir $file) "config\$file"
}
Set-Content -Path (Join-Path $pkg 'VERSION') -Value $Version -Encoding ascii -NoNewline

Write-Host '=== Databases'
$dump = Join-Path $RepoRoot 'server\downloads\db\mysql-dump'
$pkg = New-Package 'base-db'
foreach ($file in 'logon.sql', 'characters.sql', 'logs.sql') { Copy-Into $pkg (Join-Path $dump $file) "server\sql\$file" }

$pkg = New-Package 'migrations'
Get-ChildItem (Join-Path $ServerDir 'core\sql\migrations') -Filter *.sql | Where-Object { $_.BaseName -match '_(characters|logon|logs)$' } | ForEach-Object {
    Copy-Into $pkg $_.FullName "server\sql\migrations\$($_.Name)"
}

$pkg = New-Package 'world-db'
$worldSql = Join-Path $pkg 'server\sql\world.sql'
New-Item -ItemType Directory -Force (Split-Path $worldSql) | Out-Null
& (Join-Path $MariaDir 'bin\mariadb-dump.exe') @DbRootArgs --skip-dump-date --order-by-primary --single-transaction --ignore-table-data=mangos.variables "--result-file=$worldSql" mangos
if ($LASTEXITCODE -ne 0) { throw 'Dumping the world database failed.' }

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

$navTiles = (Get-Content (Join-Path $ConfigDir 'navtiles.json') -Raw | ConvertFrom-Json).groups
$notes = if ($Notes) { $Notes } else { "Wild Cards of Azeroth: card picks every level, stat cards every 5 levels, rage/mana/energy for every class, friendly factions, hosting your world for friends with a lobby code, and the host's GM menu." }
$manifest = [ordered]@{
    version = $Version
    productName = 'Wild Cards of Azeroth'
    realmName = 'Wild Cards'
    releaseNotes = @([ordered]@{ version = $Version; notes = $notes })
    packages = $packages
    thirdParty = @(
        [ordered]@{
            name = 'MariaDB'
            url = 'https://archive.mariadb.org/mariadb-11.4.13/winx64-packages/mariadb-11.4.13-winx64.zip'
            sha256 = 'd62986d433eeebfde218560b276103831604a61e929e87f1a17f5aebd80257e2'
            size = 95024126
            install = [ordered]@{ unzipTo = 'server/mariadb'; stripTopFolder = $true }
        }
    )
    navTiles = @($navTiles)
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

1. Unzip this download anywhere you like, for example D:\Games\Wild Cards.
   The game installs into this folder, so keep it.
2. Double-click WildCardsLauncher.exe. It finds your World of Warcraft 1.12.1
   folder by itself. If it can't, click Choose folder and pick the folder with WoW.exe.
3. Click Install. It sets everything up from your own game files
   (the first install takes a while: it reads the maps).
4. Click Play.

Already playing with the launcher inside your WoW folder? Nothing changes: keep
starting it from there.

Playing with friends: in game press Esc > Wild Cards Lobby.
  - Host my world: gives you a code to send your friends. You get GM powers in your world.
  - Join: type a friend's code to play in their world, or a server's address
    (like play.example.com) and the account you signed up for on its website.
If your friends can't reach you over the internet, forward TCP port 3725 on your router
to your PC, or all use a VPN like Tailscale or ZeroTier and share the VPN code.

Wild Cards of Azeroth is free software (GPL), built on Hordes of Azeroth, VMaNGOS and benilla.
It is not made or supported by Blizzard Entertainment and contains no Blizzard files.
"@ | Set-Content (Join-Path $release 'README.txt') -Encoding utf8
function Get-SubmoduleUrl([string]$Name) {
    (& git -C $RepoRoot config -f .gitmodules --get "submodule.$Name.url").Trim() -replace '\.git$', ''
}
$sourceNote = if ($Repository) {
    $commit = (& git -C $RepoRoot rev-parse --short HEAD).Trim()
    $serverCommit = (& git -C (Join-Path $ServerDir 'core') rev-parse --short HEAD).Trim()
    $clientCommit = (& git -C (Join-Path $RepoRoot 'client') rev-parse --short HEAD).Trim()
    @"
The source code of this version:

  launcher, addon and tools  https://github.com/$Repository  (commit $commit, tag $("v$Version"))
  server                     $(Get-SubmoduleUrl 'server/core')  (commit $serverCommit)
  client                     $(Get-SubmoduleUrl 'client')  (commit $clientCommit)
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
  - the Wild Cards server (GPL-2.0; a fork of VMaNGOS, https://github.com/vmangos/core)
  - the Wild Cards client (MIT or Apache-2.0; a fork of benilla, https://github.com/samwhosung/benilla)

$sourceNote
"@ | Set-Content (Join-Path $release 'SOURCE.txt') -Encoding utf8

$friendZip = Join-Path $release "WildCards-$Version.zip"
Compress-Archive -Path (Join-Path $release 'WildCardsLauncher.exe'), $files, (Join-Path $release 'README.txt'), (Join-Path $release 'LICENSE'), (Join-Path $release 'THIRD-PARTY-NOTICES.md'), (Join-Path $release 'SOURCE.txt') -DestinationPath $friendZip -CompressionLevel Optimal
Remove-Item $stage -Recurse -Force

$size = '{0:N0} MB' -f ((Get-Item $friendZip).Length / 1MB)
Write-Host "=== Done: $friendZip ($size)"
