param(
    [string]$Account = 'player',
    [string]$Password = 'player',
    # A second copy of the client (for testing two players on one PC) gets
    # its own settings folder: -Profile 2 uses client\benilla-config-2.
    [string]$Profile = '',
    [string[]]$ClientArgs = @()
)
. "$PSScriptRoot\common.ps1"

$client = Join-Path $RepoRoot 'client'
$exe = Join-Path $client 'target\release\WildCardsOfAzeroth.exe'
if (-not (Test-Path $exe)) { throw 'Build the client first: tools\build-client.ps1' }

# The lobby agent's secret, so the in-game Lobby panel can host and join.
$secretFile = Join-Path $RunDir 'lobby\agent-secret.txt'
if (Test-Path $secretFile) { $env:WC_AGENT_SECRET = (Get-Content $secretFile -Raw).Trim() }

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
$env:WOW_USER = $Account
$env:WOW_PASS = $Password
# benilla only auto-logs in to the account it was told about; this local
# world's account is deliberate.
$env:WOW_ALLOW_ACCOUNT = '1'
Start-Quoted $exe $ClientArgs $client | Out-Null
Write-Host "Started WildCardsOfAzeroth.exe; it logs in as $Account"
