. "$PSScriptRoot\common.ps1"

# The lobby agent first: closing it stops hosting and closes the router port.
# Only this tree's processes: a separate install (a test copy) may be running too.
function Get-OwnProcess([string]$Name) {
    Get-Process $Name -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($RepoRoot, [StringComparison]::OrdinalIgnoreCase) }
}

foreach ($proc in Get-OwnProcess WildCardsAgent) {
    Write-Host 'Stopping the lobby agent...'
    $proc.Kill()
    $proc.WaitForExit()
}

foreach ($name in 'mangosd', 'realmd') {
    foreach ($proc in Get-OwnProcess $name) {
        Write-Host "Stopping $name..."
        if (-not $proc.CloseMainWindow() -or -not $proc.WaitForExit(20000)) {
            Write-Host "$name did not exit in time, killing it"
            $proc.Kill()
            $proc.WaitForExit()
        }
    }
}

if (Test-DbUp) {
    Write-Host 'Stopping MariaDB...'
    & (Join-Path $MariaDir 'bin\mariadb-admin.exe') @DbRootArgs shutdown
    if ($LASTEXITCODE -ne 0) { throw "mariadb-admin shutdown failed with exit code $LASTEXITCODE." }
}

Write-Host 'Server stopped'
