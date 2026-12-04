<#
    LogoGlow.ps1 - a thin white outline (or soft glow) on game logos that vanish on the black background.
    ---------------------------------------------------------------------------
    Steven, 2026-11-27: "lots of games with black text or black parts of their
    logos that disappear in front of the black background ... I really don't
    want the white shadow on most the logos ... the logos need to stay fixed
    even on accidental rescrapes."
    Steven, 2026-11-28: "a brighter white and less glow - close to a white
    outline ... make a picker ... toggle outline or glow and then scale them up
    or down and maybe choose different areas ... or a slider of try to get more
    or less."

    FUNCTIONS ONLY. Dot-source it, then Sync-LogoGlow $Root $Ws. The PLAY flow
    runs it just before RetroBat starts. The picker (Show-LogoGlow.ps1) runs it
    for one logo at a time with -Only.

    WHICH LOGOS: only clear cases get it by themselves (about 50 of ~700): dark
    words standing on their own, like "Touched!", "for Nintendo 3DS",
    "Disney's", "The Legend of". Everything else is up to Steven in the picker.

    Settings\logo-glow.txt (the picker writes it; hand edits are fine):
        default | mode=outline;size=1.5;str=0.9;sens=0.5
        = nds/images/WarioWare - Touched! (USA)-marquee.png | on | mode=outline;size=2;str=1;sens=0.6;pts=+0.7,0.7
        + Some Game        (old style) always on, matched against any part of the file name
        - Some Game        (old style) never
    on / off / auto per logo. The settings text is explained in LogoGlow.cs.

    STAYS FIXED: every logo is remembered by its contents and the settings used,
    in Settings\logo-glow-state.txt. A rescrape writes a new file, so it is
    checked again (with the same per-logo choices, which go by file name). The
    logo as it was before is kept in Backups\Archive\logo-originals\ and is
    always what gets outlined, so changing a setting never stacks outlines.

    ASCII ONLY, Windows PowerShell 5.1.
#>

$script:LgDefault = 'mode=outline;size=1.5;str=0.9;sens=0.5'
$script:LgAutoScore = 0.03     # share of the logo that is lone dark words
$script:LgAutoPixels = 40

function Get-LgHash([string]$Path) {
    $sha = [System.Security.Cryptography.SHA1]::Create()
    try { $fs = [System.IO.File]::OpenRead($Path); try { return ([BitConverter]::ToString($sha.ComputeHash($fs))).Replace('-', '') } finally { $fs.Dispose() } }
    finally { $sha.Dispose() }
}

function Initialize-LogoGlowCode {
    if ('LogoGlow' -as [type]) {
        # an older LogoGlow (before the picker) may already be loaded in this window
        if ($null -ne [LogoGlow].GetMethod('RenderPng')) { return $true }
        return $false
    }
    $cs = Join-Path $PSScriptRoot 'LogoGlow.cs'
    if (-not (Test-Path -LiteralPath $cs)) { return $false }
    Add-Type -TypeDefinition ([System.IO.File]::ReadAllText($cs)) -ReferencedAssemblies System.Drawing
    return $true
}

# Settings\logo-glow.txt -> @{ Default; Per = @{ rel = @{ Rule; Opts } }; Force; Never }
function Read-LogoGlowRules([string]$Ws) {
    $r = @{ Default = $script:LgDefault; Per = @{}; Force = @(); Never = @() }
    $f = Join-Path $Ws 'Settings\logo-glow.txt'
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
            continue
        }
        if ($t.StartsWith('+')) { $v = $t.Substring(1).Trim().ToLowerInvariant(); if ($v -ne '') { $r.Force += $v } }
        elseif ($t.StartsWith('-')) { $v = $t.Substring(1).Trim().ToLowerInvariant(); if ($v -ne '') { $r.Never += $v } }
    }
    return $r
}

function Write-LogoGlowRules([string]$Ws, $Rules) {
    $f = Join-Path $Ws 'Settings\logo-glow.txt'
    $lines = @(
        '; LOGO GLOW - a thin white outline (or soft glow) on the parts of a logo that vanish on black.',
        '; Easiest: Wizard > Features > Logo outlines > "Choose logos...". Or by hand:',
        ';     default | <settings for every logo>',
        ';     = <system/images/file name> | on / off / auto | <settings for that logo>',
        ';     + Some Game      always on (any part of the file name)     - Some Game   never',
        '; Settings: mode=outline|glow; size=0.5-6; str=0.1-1 (brightness); sens=0-1 (catch more);',
        ';           pts=+x,y/-x,y (clicks on the logo, 0-1: + adds the word there, - removes it)',
        '; Changes happen at once from the picker, or at the next PLAY.',
        ('default | ' + $Rules.Default))
    foreach ($k in ($Rules.Per.Keys | Sort-Object)) { $p = $Rules.Per[$k]; $lines += ('= ' + $p.Rel + ' | ' + $p.Rule + ' | ' + $p.Opts) }
    foreach ($v in $Rules.Force) { $lines += ('+ ' + $v) }
    foreach ($v in $Rules.Never) { $lines += ('- ' + $v) }
    [System.IO.File]::WriteAllLines($f, [string[]]$lines)
}

# what a logo should get: @{ Rule = on|off|auto; Opts }
function Get-LogoGlowChoice($Rules, [string]$Rel) {
    $per = $Rules.Per[$Rel.ToLowerInvariant()]
    if ($null -ne $per) { return @{ Rule = $per.Rule; Opts = $(if ($per.Opts -ne '') { $per.Opts } else { $Rules.Default }) } }
    $low = $Rel.Substring($Rel.LastIndexOf('/') + 1).ToLowerInvariant()
    foreach ($n in $Rules.Never) { if ($low.Contains($n)) { return @{ Rule = 'off'; Opts = $Rules.Default } } }
    foreach ($n in $Rules.Force) { if ($low.Contains($n)) { return @{ Rule = 'on'; Opts = $Rules.Default } } }
    return @{ Rule = 'auto'; Opts = $Rules.Default }
}

function Read-LogoGlowState([string]$Ws) {
    $stateF = Join-Path $Ws 'Settings\logo-glow-state.txt'
    $s = @{ Ver = ''; Map = @{} }
    if (-not (Test-Path -LiteralPath $stateF)) { return $s }
    foreach ($l in [System.IO.File]::ReadAllLines($stateF)) {
        if ($l -match '^; (v\d+)') { $s.Ver = $Matches[1] }
        if ($l -eq '' -or $l.StartsWith(';')) { continue }
        $p = $l.Split('|')
        if ($p.Count -ge 3) { $s.Map[$p[1]] = @{ Kind = $p[0]; Hash = $p[2]; Key = $(if ($p.Count -ge 4) { $p[3] } else { '' }); Score = $(if ($p.Count -ge 5) { $p[4] } else { '' }) } }
    }
    return $s
}
function Write-LogoGlowState([string]$Ws, $Map) {
    $lines = @('; v4 - logos the outline has looked at (kind|file|contents|choice|score). Delete this file to check them all again.')
    foreach ($k in ($Map.Keys | Sort-Object)) { $m = $Map[$k]; $lines += ($m.Kind + '|' + $k + '|' + $m.Hash + '|' + $m.Key + '|' + $m.Score) }
    [System.IO.File]::WriteAllLines((Join-Path $Ws 'Settings\logo-glow-state.txt'), [string[]]$lines)
}

function Get-LogoGlowArchive([string]$Ws, [string]$Rel) {
    $sys = $Rel.Split('/')[0]; $leaf = $Rel.Substring($Rel.LastIndexOf('/') + 1)
    return (Join-Path (Join-Path (Join-Path $Ws 'Backups\Archive\logo-originals') $sys) $leaf)
}

# Returns @{ Glowed; Restored; Checked; Message }
function Sync-LogoGlow([string]$Root, [string]$Ws, [string]$Only = '') {
    $res = @{ Glowed = 0; Restored = 0; Checked = 0; Message = '' }
    $roms = Join-Path $Root 'roms'
    $arch = Join-Path $Ws 'Backups\Archive\logo-originals'
    $S = Read-LogoGlowState $Ws
    $state = $S.Map
    # first run of v4: put back every logo an earlier version changed, then judge them all again
    if ($S.Ver -ne 'v4' -and $state.Count -gt 0) {
        foreach ($rel in @($state.Keys)) {
            $st = $state[$rel]
            if ($st.Kind -ne 'glow') { continue }
            $sysn = $rel.Split('/')[0]; $leaf = $rel.Substring($rel.LastIndexOf('/') + 1)
            $live = Join-Path $roms ($sysn + '\images\' + $leaf); $orig = Join-Path (Join-Path $arch $sysn) $leaf
            try { if ((Test-Path -LiteralPath $live) -and (Test-Path -LiteralPath $orig) -and (Get-LgHash $live) -eq $st.Hash) { Copy-Item -LiteralPath $orig -Destination $live -Force; $res.Restored++ } } catch { }
        }
        $state = @{}
    }
    $rules = Read-LogoGlowRules $Ws
    if (-not (Initialize-LogoGlowCode)) { $res.Message = 'LogoGlow.cs missing or out of date (close the wizard and open it again)'; return $res }
    if ($Only -ne '') {
        $sysn = $Only.Split('/')[0]; $leaf = $Only.Substring($Only.LastIndexOf('/') + 1)
        $files = @(Get-Item -LiteralPath (Join-Path $roms ($sysn + '\images\' + $leaf)) -ErrorAction SilentlyContinue)
    } else {
        $files = @(Get-ChildItem -Path (Join-Path $roms '*\images\*-marquee.png') -File -ErrorAction SilentlyContinue)
    }
    foreach ($f in $files) {
        try {
            $rel = $f.Directory.Parent.Name + '/images/' + $f.Name
            $ch = Get-LogoGlowChoice $rules $rel
            $key = $ch.Rule + ':' + $ch.Opts
            $h = Get-LgHash $f.FullName
            $st = $state[$rel]
            if ($null -ne $st -and $st.Hash -eq $h -and $st.Key -eq $key) { continue }    # nothing changed
            # the untouched logo: the archive copy if the live file is our outlined version
            $arc = Get-LogoGlowArchive $Ws $rel
            $ours = ($null -ne $st -and $st.Kind -eq 'glow' -and $st.Hash -eq $h -and (Test-Path -LiteralPath $arc))
            $src = $(if ($ours) { $arc } else { $f.FullName })
            $score = ''
            $want = ($ch.Rule -eq 'on')
            if ($ch.Rule -eq 'auto') {
                $res.Checked++
                $px = 0; $sc = [LogoGlow]::Score($src, $ch.Opts, [ref]$px)
                $score = $sc.ToString('0.000', [System.Globalization.CultureInfo]::InvariantCulture)
                $want = ($sc -ge $script:LgAutoScore -and $px -ge $script:LgAutoPixels)
            }
            if ($want) {
                if (-not $ours) {
                    $od = Split-Path $arc -Parent
                    if (-not (Test-Path -LiteralPath $od)) { New-Item -ItemType Directory -Path $od -Force | Out-Null }
                    Copy-Item -LiteralPath $f.FullName -Destination $arc -Force
                }
                [LogoGlow]::Render($arc, $f.FullName, $ch.Opts)
                $state[$rel] = @{ Kind = 'glow'; Hash = (Get-LgHash $f.FullName); Key = $key; Score = $score }; $res.Glowed++
            } else {
                if ($ours) { Copy-Item -LiteralPath $arc -Destination $f.FullName -Force; $res.Restored++ }
                $state[$rel] = @{ Kind = 'skip'; Hash = (Get-LgHash $f.FullName); Key = $key; Score = $score }
            }
        }
        catch { $res.Message = 'some logos skipped: ' + $_.Exception.Message }
    }
    Write-LogoGlowState $Ws $state
    $g = @($state.Values | Where-Object { $_.Kind -eq 'glow' }).Count
    if ($res.Message -eq '') { $res.Message = ('{0} logo(s) outlined ({1} new, {2} put back, {3} checked)' -f $g, $res.Glowed, $res.Restored, $res.Checked) }
    return $res
}
