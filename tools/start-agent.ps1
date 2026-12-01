# Starts the Wild Cards lobby agent (hosting your world, joining friends') if
# it isn't running. The secret the client must send it is kept in
# server\run\lobby\agent-secret.txt (this PC only) and read by
# tools\launch-client.ps1.
. "$PSScriptRoot\common.ps1"

$agent = Join-Path $RepoRoot 'tools\agent\bin\Release\net10.0\WildCardsAgent.exe'
if (-not (Test-Path $agent)) { throw 'Build the agent first: dotnet build -c Release (in tools\agent).' }

$lobbyDir = Join-Path $RunDir 'lobby'
New-Item -ItemType Directory -Force $lobbyDir | Out-Null
$secretFile = Join-Path $lobbyDir 'agent-secret.txt'

if (Get-Process WildCardsAgent -ErrorAction SilentlyContinue) {
    Write-Host 'Lobby agent already running'
    return
}
# The launcher's server mode (its tray icon) runs the lobby itself, with this secret.
if (Test-PortOpen 3727) {
    Write-Host "A lobby is already running (the launcher's server)"
    return
}

# Keep the secret across restarts, so a game that is already running (it read
# the secret when it started) still reaches a restarted agent. A new one is
# made only the first time, or after the file is deleted.
$secret = if (Test-Path $secretFile) { (Get-Content $secretFile -Raw).Trim() } else { '' }
if ($secret -notmatch '^[0-9a-f]{32}$') {
    $secret = -join ((1..32) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })
    Set-Content -Path $secretFile -Value $secret -Encoding ascii -NoNewline
}

Write-Host 'Starting the lobby agent...'
Start-Quoted $agent @('--root', $RepoRoot, '--port', '3727', '--gate', '3725', '--db-port', "$DbPort", '--secret', $secret) $RepoRoot 'Hidden' | Out-Null
Wait-Until { Test-PortOpen 3727 } 20 'the lobby agent (port 3727)'
