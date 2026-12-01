# Sets this PC up to run its Wild Cards world as a server at a web address
# you own on Cloudflare (for example play.example.com), through a Cloudflare
# Tunnel: no router port to open, and your home address stays hidden.
#
#   tools\setup-server.ps1 -Address play.example.com
#
# Needs Cloudflare's cloudflared (winget install Cloudflare.cloudflared, or put
# cloudflared.exe in server\run\cloudflared). The first time, it opens your
# browser to sign in to Cloudflare and pick the domain. Then it makes a tunnel
# called wild-cards, points the address at it, and writes
# server\run\cloudflared\config.yml:
#
#   https://<address>/game-link -> the gate (127.0.0.1:3725), as a websocket
#   https://<address>/...       -> the server's website (127.0.0.1:8725)
#
# Afterwards: the launcher's ... menu > Run my world as a server.
param(
    [Parameter(Mandatory = $true)][string]$Address,
    [string]$TunnelName = 'wild-cards',
    [int]$GatePort = 3725,
    [int]$WebPort = 8725
)
. "$PSScriptRoot\common.ps1"

$Address = $Address.Trim().ToLowerInvariant() -replace '^https?://', '' -replace '/+$', ''
if ($Address -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') { throw "That isn't a web address: $Address" }

$folder = Join-Path $RunDir 'cloudflared'
New-Item -ItemType Directory -Force $folder | Out-Null
$exe = Join-Path $folder 'cloudflared.exe'
if (-not (Test-Path $exe)) {
    $installed = Get-Command cloudflared -ErrorAction SilentlyContinue
    if (-not $installed) {
        throw "cloudflared isn't installed. Install it (winget install Cloudflare.cloudflared) or put cloudflared.exe in $folder, then run this again."
    }
    Copy-Item $installed.Source $exe
}

$home_ = Join-Path $env:USERPROFILE '.cloudflared'
if (-not (Test-Path (Join-Path $home_ 'cert.pem'))) {
    Write-Host 'Sign in to Cloudflare in your browser and pick the domain for the server...'
    & $exe tunnel login
    if ($LASTEXITCODE -ne 0) { throw 'Signing in to Cloudflare failed.' }
}

$tunnels = (& $exe tunnel list --output json 2>$null) | ConvertFrom-Json
$tunnel = $tunnels | Where-Object { $_.name -eq $TunnelName } | Select-Object -First 1
if (-not $tunnel) {
    Write-Host "Making the tunnel $TunnelName..."
    & $exe tunnel create $TunnelName
    if ($LASTEXITCODE -ne 0) { throw 'Making the tunnel failed.' }
    $tunnel = ((& $exe tunnel list --output json 2>$null) | ConvertFrom-Json) | Where-Object { $_.name -eq $TunnelName } | Select-Object -First 1
}
$id = $tunnel.id
$credentials = Join-Path $home_ "$id.json"
if (-not (Test-Path $credentials)) {
    throw "The tunnel's key ($credentials) isn't on this PC. Delete the tunnel $TunnelName on Cloudflare (cloudflared tunnel delete $TunnelName) and run this again."
}

Write-Host "Pointing $Address at the tunnel..."
& $exe tunnel route dns --overwrite-dns $TunnelName $Address
if ($LASTEXITCODE -ne 0) { throw "Couldn't point $Address at the tunnel. Is the domain on this Cloudflare account?" }

$config = @"
# Wild Cards of Azeroth server: https://$Address -> this PC (tools\setup-server.ps1).
# /game-link carries the game (the gate, as a websocket); the rest is the sign-up website.
# The credentials file is the tunnel's secret; it stays in your user folder.
tunnel: $id
credentials-file: $credentials
ingress:
  - hostname: $Address
    path: ^/game-link$
    service: tcp://127.0.0.1:$GatePort
  - hostname: $Address
    service: http://127.0.0.1:$WebPort
  - service: http_status:404
"@
Set-Content -Path (Join-Path $folder 'config.yml') -Value $config -Encoding ascii

Write-Host ''
Write-Host "Done. In the launcher's ... menu, tick Run my world as a server. Friends sign up at https://$Address"
