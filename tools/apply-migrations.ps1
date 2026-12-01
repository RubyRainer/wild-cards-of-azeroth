. "$PSScriptRoot\common.ps1"

if (-not (Test-DbUp)) { throw 'MariaDB is not running. Start it with tools\start-server.ps1 -DatabaseOnly.' }

$mariadb   = Join-Path $MariaDir 'bin\mariadb.exe'
# A characters migration goes to both realms' characters databases (characters2:
# Wild Cards: Classes, the class realm).
$databases = @{ world = @('mangos'); characters = @('characters', 'characters2'); logon = @('realmd') }
$applied   = 0

# Read each database's applied migrations once (one client per file took
# minutes with ~1200 files).
$known = @{}
foreach ($db in ($databases.Values | ForEach-Object { $_ })) {
    $ids = & $mariadb @DbRootArgs -N -B $db -e "SELECT ``id`` FROM ``migrations``"
    if ($LASTEXITCODE -ne 0) { throw "Could not read the migrations table of $db." }
    $known[$db] = [System.Collections.Generic.HashSet[string]]::new([string[]]@($ids | ForEach-Object { "$_".Trim() }))
}

foreach ($file in Get-ChildItem (Join-Path $ServerDir 'core\sql\migrations') -Filter '*.sql' | Sort-Object Name) {
    if ($file.BaseName -notmatch '^(\d{14})_(world|characters|logon)$') { continue }
    $id = $Matches[1]
    foreach ($db in $databases[$Matches[2]]) {
        if ($known[$db].Contains($id)) { continue }

        Write-Host "Applying $($file.Name) to $db"
        # `source` keeps going after an error and exits 0, so stop on the first
        # error and also look for one in the output.
        # (Errors arrive on stderr; with $ErrorActionPreference = 'Stop' PowerShell
        # would throw on the first stderr line before we could read the rest.)
        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $output = & $mariadb @DbRootArgs --abort-source-on-error $db -e "source $($file.FullName -replace '\\', '/')" 2>&1 | ForEach-Object { "$_" }
        $code = $LASTEXITCODE
        $ErrorActionPreference = $previous
        $output | ForEach-Object { Write-Host $_ }
        if ($code -ne 0 -or ($output | Where-Object { $_ -match '^ERROR \d+' })) {
            # A migration records its id before its first query, and the
            # migrations table is not transactional: forget the id so a fixed
            # migration runs again next time.
            & $mariadb @DbRootArgs $db -e "DELETE FROM ``migrations`` WHERE ``id`` = '$id'" | Out-Null
            throw "Migration $($file.Name) failed; it was not marked as applied."
        }
        $applied++
    }
}

Write-Host "$applied migration(s) applied"
