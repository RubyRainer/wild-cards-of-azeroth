# Starts the standalone Wild Cards agent (tools\agent) if it isn't running: the
# local link that logs the game in to a Wild Cards server through its tunnel.
# The launcher runs the same agent inside itself; this one is for testing the
# login from a source checkout (tools\launch-client.ps1 -Server <address>).
# The secret the client must send it is kept in WildCards\agent-secret.txt
# (this PC only) and read by tools\launch-client.ps1.
. "$PSScriptRoot\common.ps1"

$agent = Join-Path $RepoRoot 'tools\agent\bin\Release\net10.0\WildCardsAgent.exe'
if (-not (Test-Path $agent)) { throw 'Build the agent first: dotnet build -c Release (in tools\agent).' }

$dataDir = Join-Path $RepoRoot 'WildCards'
New-Item -ItemType Directory -Force $dataDir | Out-Null
$secretFile = Join-Path $dataDir 'agent-secret.txt'

if (Get-Process WildCardsAgent -ErrorAction SilentlyContinue) {
    Write-Host 'Agent already running'
    return
}
if (Test-PortOpen 3727) {
    Write-Host 'Port 3727 is taken (a launcher is running its own agent)'
    return
}

# Keep the secret across restarts, so a game that is already running (it read
# the secret when it started) still reaches a restarted agent.
$secret = if (Test-Path $secretFile) { (Get-Content $secretFile -Raw).Trim() } else { '' }
if ($secret -notmatch '^[0-9a-f]{32}$') {
    $secret = -join ((1..32) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })
    Set-Content -Path $secretFile -Value $secret -Encoding ascii -NoNewline
}

Write-Host 'Starting the agent...'
$log = Join-Path $RepoRoot 'Logs\agent.log'
Start-Quoted $agent @('--port', '3727', '--secret', $secret, '--log', $log) $RepoRoot 'Hidden' | Out-Null
Wait-Until { Test-PortOpen 3727 } 20 'the agent (port 3727)'
