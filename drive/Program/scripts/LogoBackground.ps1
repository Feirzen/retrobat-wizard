<#
    LogoBackground.ps1 - takes the solid background off game logos.
    ---------------------------------------------------------------------------
    Steven, 2026-12-05: "the logos are straight blocks, so we'll have to remove
    backgrounds on there. Maybe we incorporate it into our glow editor on the
    wizard? Like it default only looks at all the flash ones but optionally
    can search any game ... using the same controls as the glow editor. Don't
    change anything about how the current glow and outline editor works."

    FUNCTIONS ONLY. Dot-source it AFTER LogoGlow.ps1, then
    Sync-LogoBackground $Root $Ws. PLAY runs it just before Sync-LogoGlow, so a
    logo first loses its background and THEN gets its outline (if any) on top.
    The window (Show-LogoBackground.ps1, opened from the Logo outlines window
    or Buttons\Logo Backgrounds.bat) runs it for one logo at a time with -Only.
    The picture work is LogoBackground.cs.

    WHICH LOGOS: by itself only the Flash shelf ($script:LbAutoSystems), and
    only logos that sit on one plain colour (80% of the edge the same colour,
    nothing see-through already). Every other logo, on any shelf, only when
    Steven switches it on in the window.

    Settings\logo-background.txt (the window writes it; hand edits are fine):
        default | fill=edges;tol=0.18;soft=0.5;clean=0.4;crop=1
        = flash/images/Red Remover-marquee.png | on | tol=0.2;...;pts=-0.5,0.4
    on / off / auto per logo. The settings text is explained in LogoBackground.cs.

    STAYS FIXED, the same way as the outlines: the logo as it was is kept in
    Backups\Archive\logo-bg-originals\ and is always what gets cut, so a new
    setting never cuts twice, and Settings\logo-background-state.txt remembers
    what was done. A rescrape (new file) is looked at again. When the outline
    is on top of a cut logo, that is recognised as ours too (through the
    outline's own state and archive), so the two never fight.

    ASCII ONLY, Windows PowerShell 5.1.
#>

$script:LbDefault = 'fill=edges;tol=0.18;soft=0.5;clean=0.4;crop=1'
$script:LbAutoSystems = @('flash')
$script:LbAutoScore = 0.8

function Initialize-LogoBgCode {
    if ('LogoBackground' -as [type]) { return $true }
    $cs = Join-Path $PSScriptRoot 'LogoBackground.cs'
    if (-not (Test-Path -LiteralPath $cs)) { return $false }
    Add-Type -TypeDefinition ([System.IO.File]::ReadAllText($cs)) -ReferencedAssemblies System.Drawing
    return $true
}

function Get-LbHash([string]$Path) {
    $sha = [System.Security.Cryptography.SHA1]::Create()
    try { $fs = [System.IO.File]::OpenRead($Path); try { return ([BitConverter]::ToString($sha.ComputeHash($fs))).Replace('-', '') } finally { $fs.Dispose() } }
    finally { $sha.Dispose() }
}

# Settings\logo-background.txt -> @{ Default; Per = @{ rel = @{ Rel; Rule; Opts } } }
function Read-LogoBgRules([string]$Ws) {
    $r = @{ Default = $script:LbDefault; Per = @{} }
    $f = Join-Path $Ws 'Settings\logo-background.txt'
    if (-not (Test-Path -LiteralPath $f)) { return $r }
    foreach ($l in [System.IO.File]::ReadAllLines($f)) {
        $t = $l.Trim()
        if ($t -eq '' -or $t.StartsWith(';')) { continue }
        if ($t -match '^default\s*\|\s*(.+)$') { $r.Default = $Matches[1].Trim(); continue }
        if ($t.StartsWith('=')) {
            $p = $t.Substring(1).Split('|')
            if ($p.Count -ge 2) {
                $rel = $p[0].Trim().Replace('\', '/')
                $rule = $p[1].Trim().ToLowerInvariant(); if ($rule -notin @('on', 'off', 'auto')) { $rule = 'auto' }
                $o = $(if ($p.Count -ge 3) { $p[2].Trim() } else { '' })
                $r.Per[$rel.ToLowerInvariant()] = @{ Rel = $rel; Rule = $rule; Opts = $o }
            }
        }
    }
    return $r
}

function Write-LogoBgRules([string]$Ws, $Rules) {
    $f = Join-Path $Ws 'Settings\logo-background.txt'
    $lines = @(
        '; LOGO BACKGROUNDS - takes the plain background block off a logo so it sits on black like a real logo.',
        '; Easiest: Logo outlines window > "Remove backgrounds...". Or by hand:',
        ';     default | <settings for every logo>',
        ';     = <system/images/file name> | on / off / auto | <settings for that logo>',
        '; Auto = only Flash logos on one plain colour. Everything else only when switched on here.',
        '; Settings: fill=edges|all; tol=0.02-0.6 (how much counts as background); soft=0-1 (soft edge);',
        ';           clean=0-1 (pull leftover tint out of the edge); crop=1|0 (trim empty space);',
        ';           pts=-x,y/+x,y (clicks, 0-1: - takes the area there away too, + keeps it; -w / +w = that colour everywhere)',
        '; Changes happen at once from the window, or at the next PLAY.',
        ('default | ' + $Rules.Default))
    foreach ($k in ($Rules.Per.Keys | Sort-Object)) { $p = $Rules.Per[$k]; $lines += ('= ' + $p.Rel + ' | ' + $p.Rule + ' | ' + $p.Opts) }
    [System.IO.File]::WriteAllLines($f, [string[]]$lines)
}

function Get-LogoBgChoice($Rules, [string]$Rel) {
    $per = $Rules.Per[$Rel.ToLowerInvariant()]
    if ($null -ne $per) { return @{ Rule = $per.Rule; Opts = $(if ($per.Opts -ne '') { $per.Opts } else { $Rules.Default }) } }
    return @{ Rule = 'auto'; Opts = $Rules.Default }
}

function Test-LogoBgAutoSystem([string]$Rel) { return ($script:LbAutoSystems -contains $Rel.Split('/')[0].ToLowerInvariant()) }

function Read-LogoBgState([string]$Ws) {
    $f = Join-Path $Ws 'Settings\logo-background-state.txt'
    $m = @{}
    if (-not (Test-Path -LiteralPath $f)) { return $m }
    foreach ($l in [System.IO.File]::ReadAllLines($f)) {
        if ($l -eq '' -or $l.StartsWith(';')) { continue }
        $p = $l.Split('|')
        if ($p.Count -ge 4) { $m[$p[1]] = @{ Kind = $p[0]; Hash = $p[2]; Key = $p[3]; Score = $(if ($p.Count -ge 5) { $p[4] } else { '' }) } }
    }
    return $m
}
function Write-LogoBgState([string]$Ws, $Map) {
    $lines = @('; v1 - logos the background remover has looked at (kind|file|contents of OUR cut logo|choice|score). Delete this file to check them all again.')
    foreach ($k in ($Map.Keys | Sort-Object)) { $m = $Map[$k]; $lines += ($m.Kind + '|' + $k + '|' + $m.Hash + '|' + $m.Key + '|' + $m.Score) }
    [System.IO.File]::WriteAllLines((Join-Path $Ws 'Settings\logo-background-state.txt'), [string[]]$lines)
}

function Get-LogoBgArchive([string]$Ws, [string]$Rel) {
    $sys = $Rel.Split('/')[0]; $leaf = $Rel.Substring($Rel.LastIndexOf('/') + 1)
    return (Join-Path (Join-Path (Join-Path $Ws 'Backups\Archive\logo-bg-originals') $sys) $leaf)
}

# Where a logo stands right now: @{ Ours (the live file is our cut, maybe with the outline on top);
# Src (the untouched logo to work from); GlowTop (the outline is on top of it) }
function Get-LogoBgSource([string]$Ws, [string]$Rel, [string]$Live, $St) {
    $h = Get-LbHash $Live
    $arc = Get-LogoBgArchive $Ws $Rel
    $glowTop = $false; $glowArc = ''
    if (Get-Command Read-LogoGlowState -ErrorAction SilentlyContinue) {
        $gs = (Read-LogoGlowState $Ws).Map[$Rel]
        $ga = Get-LogoGlowArchive $Ws $Rel
        if ($null -ne $gs -and $gs.Kind -eq 'glow' -and $gs.Hash -eq $h -and (Test-Path -LiteralPath $ga)) { $glowTop = $true; $glowArc = $ga }
    }
    # what is under the outline, if there is one
    $under = $(if ($glowTop) { Get-LbHash $glowArc } else { $h })
    $ours = ($null -ne $St -and $St.Kind -eq 'bg' -and $St.Hash -eq $under -and (Test-Path -LiteralPath $arc))
    $src = $(if ($ours) { $arc } elseif ($glowTop) { $glowArc } else { $Live })
    return @{ Ours = $ours; Src = $src; GlowTop = $glowTop; Under = $under }
}

# Returns @{ Cut; Restored; Checked; Message }
function Sync-LogoBackground([string]$Root, [string]$Ws, [string]$Only = '') {
    $res = @{ Cut = 0; Restored = 0; Checked = 0; Message = '' }
    if (-not (Initialize-LogoBgCode)) { $res.Message = 'LogoBackground.cs missing'; return $res }
    $roms = Join-Path $Root 'roms'
    $state = Read-LogoBgState $Ws
    $rules = Read-LogoBgRules $Ws
    if ($Only -ne '') {
        $sysn = $Only.Split('/')[0]; $leaf = $Only.Substring($Only.LastIndexOf('/') + 1)
        $files = @(Get-Item -LiteralPath (Join-Path $roms ($sysn + '\images\' + $leaf)) -ErrorAction SilentlyContinue)
    } else {
        $files = @(Get-ChildItem -Path (Join-Path $roms '*\images\*-marquee.png') -File -ErrorAction SilentlyContinue)
    }
    foreach ($f in $files) {
        try {
            $rel = $f.Directory.Parent.Name + '/images/' + $f.Name
            $ch = Get-LogoBgChoice $rules $rel
            $auto = ($ch.Rule -eq 'auto')
            # outside the auto shelves, auto means "leave it alone" and is never even opened
            if ($auto -and -not (Test-LogoBgAutoSystem $rel) -and $null -eq $state[$rel]) { continue }
            $key = $ch.Rule + ':' + $ch.Opts
            $st = $state[$rel]
            $where = Get-LogoBgSource $Ws $rel $f.FullName $st
            if ($null -ne $st -and $st.Key -eq $key -and ($st.Hash -eq $where.Under)) { continue }   # nothing changed
            $arc = Get-LogoBgArchive $Ws $rel
            $score = ''
            $want = ($ch.Rule -eq 'on')
            if ($auto -and (Test-LogoBgAutoSystem $rel)) {
                $res.Checked++
                $sc = [LogoBackground]::Score($where.Src)
                $score = $sc.ToString('0.000', [System.Globalization.CultureInfo]::InvariantCulture)
                $want = ($sc -ge $script:LbAutoScore)
            }
            if ($want) {
                if (-not $where.Ours) {
                    $od = Split-Path $arc -Parent
                    if (-not (Test-Path -LiteralPath $od)) { New-Item -ItemType Directory -Path $od -Force | Out-Null }
                    Copy-Item -LiteralPath $where.Src -Destination $arc -Force
                }
                [LogoBackground]::Render($arc, $f.FullName, $ch.Opts)
                $state[$rel] = @{ Kind = 'bg'; Hash = (Get-LbHash $f.FullName); Key = $key; Score = $score }; $res.Cut++
            } else {
                if ($where.Ours) { Copy-Item -LiteralPath $arc -Destination $f.FullName -Force; $res.Restored++ }
                $state[$rel] = @{ Kind = 'skip'; Hash = $(if ($where.Ours) { Get-LbHash $f.FullName } else { $where.Under }); Key = $key; Score = $score }
            }
        }
        catch { $res.Message = 'some logos skipped: ' + $_.Exception.Message }
    }
    Write-LogoBgState $Ws $state
    $n = @($state.Values | Where-Object { $_.Kind -eq 'bg' }).Count
    if ($res.Message -eq '') { $res.Message = ('{0} logo(s) without a background ({1} new, {2} put back, {3} checked)' -f $n, $res.Cut, $res.Restored, $res.Checked) }
    return $res
}
