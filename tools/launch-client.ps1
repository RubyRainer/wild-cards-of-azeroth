param(
    # No account: the game's login screen, where you log in yourself (on this
    # PC, straight to the local login server).
    [string]$Account = '',
    [string]$Password = '',
    # A Wild Cards server's address (play.example.com): log in to it as a
    # friend's game does, through the agent (tools\start-agent.ps1) and the
    # server's tunnel, instead of to this PC's login server.
    [string]$Server = '',
    # A second copy of the client (for testing two players on one PC) gets
    # its own settings folder: -Profile 2 uses client\benilla-config-2.
    [string]$Profile = '',
    [string[]]$ClientArgs = @()
)
. "$PSScriptRoot\common.ps1"

$client = Join-Path $RepoRoot 'client'
$exe = Join-Path $client 'target\release\WildCardsOfAzeroth.exe'
if (-not (Test-Path $exe)) { throw 'Build the client first: tools\build-client.ps1' }

if ($Server) {
    & "$PSScriptRoot\start-agent.ps1"
    $env:WC_AGENT_SECRET = (Get-Content (Join-Path $RepoRoot 'WildCards\agent-secret.txt') -Raw).Trim()
    $env:WC_AGENT_PORT = '3727'
    $env:WC_SERVER = $Server
}

$env:BENILLA_HOME = Join-Path $client ('benilla-config' + $(if ($Profile) { "-$Profile" } else { '' }))
New-Item -ItemType Directory -Force (Join-Path $env:BENILLA_HOME 'AddOns') | Out-Null

# benilla loads addons from BENILLA_HOME\AddOns; link the Wild Cards addon
# from the repository so edits show up on the next /reload.
$addonLink = Join-Path $env:BENILLA_HOME 'AddOns\WildCards'
if (-not (Test-Path $addonLink)) {
    New-Item -ItemType Junction -Path $addonLink -Target (Join-Path $RepoRoot 'Interface\AddOns\WildCards') | Out-Null
}

Get-ChildItem (Join-Path $env:BENILLA_HOME 'cache') -Filter *.bin -Recurse -ErrorAction SilentlyContinue | Remove-Item -Force
if (-not (Test-Path (Join-Path $client 'WoW'))) { $env:WOW_DATA = Join-Path $RepoRoot 'Data' }
if (-not $Server) { $env:WOW_HOST = '127.0.0.1' }
if ($Account -and -not $Server) {
    $env:WOW_USER = $Account
    $env:WOW_PASS = $Password
    # benilla only auto-logs in to the account it was told about; this local
    # world's account is deliberate.
    $env:WOW_ALLOW_ACCOUNT = '1'
}
Start-Quoted $exe $ClientArgs $client | Out-Null
Write-Host $(if ($Account) { "Started WildCardsOfAzeroth.exe; it logs in as $Account" } else { 'Started WildCardsOfAzeroth.exe at the login screen' })
