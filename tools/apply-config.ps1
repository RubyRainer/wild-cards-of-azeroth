. "$PSScriptRoot\common.ps1"

# A server's config: its .conf.dist with each overrides file applied in turn.
# The class realm's world server (mangosd-classes.conf) is mangosd's with
# mangosd-classes.overrides.conf on top.
function Merge-Config([string]$Name, [string]$Dist = $Name, [string[]]$Layers = @($Name)) {
    $dist   = Join-Path $RunDir "$Dist.conf.dist"
    $target = Join-Path $RunDir "$Name.conf"

    $lines = [System.Collections.Generic.List[string]][System.IO.File]::ReadAllLines($dist)
    $applied = 0
    foreach ($layer in $Layers) {
        $overrides = Join-Path $ConfigDir "$layer.overrides.conf"
        foreach ($line in [System.IO.File]::ReadAllLines($overrides)) {
            if ($line -notmatch '^\s*([\w.]+)\s*=') { continue }
            $key = $Matches[1]
            $pattern = '^\s*' + [regex]::Escape($key) + '\s*='
            $index = $lines.FindIndex([Predicate[string]]{ param($l) $l -match $pattern })
            if ($index -lt 0) { throw "$overrides sets '$key', which $dist does not define." }
            $lines[$index] = $line.Trim()
            $applied++
        }
    }

    [System.IO.File]::WriteAllLines($target, $lines)
    Write-Host "$Name.conf: $applied override(s) applied"
}

New-Item -ItemType Directory -Force $LogDir | Out-Null
New-Item -ItemType Directory -Force (Join-Path $LogDir 'classes') | Out-Null
Merge-Config 'mangosd'
Merge-Config 'mangosd-classes' 'mangosd' @('mangosd', 'mangosd-classes')
Merge-Config 'realmd'
