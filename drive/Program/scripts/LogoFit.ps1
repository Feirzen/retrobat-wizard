<#
    LogoFit.ps1 - every logo trimmed to the logo itself, so RetroBat shows it
    centred and full size.                                       (2026-12-07)

    Why: a logo picture with a lot of empty space on one side (or all round)
    shows up off centre or small. Scraped logos are made right; ours were not
    always: a cut background leaves faint dust, "centre" and rotating add
    space, some Steam logos sit low in their picture. Steven: "Anywhere a logo
    shows, will you check this it will be the right size and correctly placed?
    Retrobat does it right, but our setup doesnt auto do that."

    What it does, at every PLAY, after logo backgrounds and outlines:
      * looks at each roms\<shelf>\images\*-marquee.png (and images\series\)
        that changed since it last looked (Settings\logo-fit-state.txt);
      * leaves it alone if it is already centred and not mostly empty space
        (that is how scraped logos come);
      * otherwise trims it to the logo with the same thin border all round.
        The picture as it was is kept in Backups\Archive\logo-fit-originals\.
      * The logo background and outline lists (logo-background-state.txt,
        logo-glow-state.txt) are told about the new picture, so they do not
        mistake it for a new logo.

    Never touch a logo: add a line "- <part of its file name>" to
    Settings\logo-fit.txt (made the first time this runs).

    FUNCTIONS ONLY. ASCII only, Windows PowerShell 5.1. No function throws.
#>

function Initialize-LogoFitCode {
    if ('LogoFitV1' -as [type]) { return $true }
    $cs = Join-Path $PSScriptRoot 'LogoFit.cs'
    if (-not (Test-Path -LiteralPath $cs)) { return $false }
    Add-Type -TypeDefinition ([System.IO.File]::ReadAllText($cs)) -ReferencedAssemblies System.Drawing
    return $true
}

function Get-LfHash([string]$Path) {
    $sha = [System.Security.Cryptography.SHA1]::Create()
    try { $fs = [System.IO.File]::OpenRead($Path); try { return ([BitConverter]::ToString($sha.ComputeHash($fs))).Replace('-', '') } finally { $fs.Dispose() } }
    finally { $sha.Dispose() }
}

# a logo's new contents, told to the logo background and outline lists
function Update-LfStateHash([string]$File, [string]$Rel, [string]$Old, [string]$New) {
    if (-not (Test-Path -LiteralPath $File)) { return }
    $lines = [System.IO.File]::ReadAllLines($File)
    $changed = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $p = $lines[$i].Split('|')
        if ($p.Count -ge 3 -and $p[1] -eq $Rel -and $p[2] -eq $Old) { $p[2] = $New; $lines[$i] = ($p -join '|'); $changed = $true }
    }
    if ($changed) { [System.IO.File]::WriteAllLines($File, [string[]]$lines) }
}

# Returns @{ Fit; Message }
function Sync-LogoFit([string]$Root, [string]$Ws) {
    $res = @{ Fit = 0; Message = '' }
    try {
        if (-not (Initialize-LogoFitCode)) { $res.Message = 'LogoFit.cs missing'; return $res }
        $set = Join-Path $Ws 'Settings'
        $skipF = Join-Path $set 'logo-fit.txt'
        if (-not (Test-Path -LiteralPath $skipF)) {
            $head = @('; LOGO FIT - logos are trimmed so they sit centred and full size (LogoFit.ps1).',
                      '; To never touch a logo, add a line:  - <part of its file name>',
                      ';   e.g.  - Untitled Goose Game')
            [System.IO.File]::WriteAllLines($skipF, [string[]]$head)
        }
        $never = @()
        foreach ($l in [System.IO.File]::ReadAllLines($skipF)) { $t = $l.Trim(); if ($t.StartsWith('-')) { $v = $t.Substring(1).Trim().ToLowerInvariant(); if ($v -ne '') { $never += $v } } }
        $stateF = Join-Path $set 'logo-fit-state.txt'
        $seen = @{}
        if (Test-Path -LiteralPath $stateF) {
            foreach ($l in [System.IO.File]::ReadAllLines($stateF)) { if ($l -eq '' -or $l.StartsWith(';')) { continue }; $p = $l.Split('|'); if ($p.Count -ge 2) { $seen[$p[0]] = $p[1] } }
        }
        $roms = Join-Path $Root 'roms'
        $files = @(Get-ChildItem -Path (Join-Path $roms '*\images\*-marquee.png') -File -ErrorAction SilentlyContinue)
        $files += @(Get-ChildItem -Path (Join-Path $roms '*\images\series\*-marquee.png') -File -ErrorAction SilentlyContinue)
        $bgState = Join-Path $set 'logo-background-state.txt'
        $glowState = Join-Path $set 'logo-glow-state.txt'
        $keep = @{}
        foreach ($f in $files) {
            try {
                $sub = $(if ($f.Directory.Name -ieq 'series') { $f.Directory.Parent.Parent.Name + '/images/series/' } else { $f.Directory.Parent.Name + '/images/' })
                $rel = $sub + $f.Name
                $stamp = [string]$f.Length + ':' + [string]$f.LastWriteTimeUtc.Ticks
                if ($seen[$rel] -eq $stamp) { $keep[$rel] = $stamp; continue }
                $low = $f.Name.ToLowerInvariant(); $skip = $false
                foreach ($n in $never) { if ($low.Contains($n)) { $skip = $true; break } }
                if ($skip) { $keep[$rel] = $stamp; continue }
                $tmp = $f.FullName + '.fit.part'
                $r = [LogoFitV1]::Fit($f.FullName, $tmp, 0.04, 0.55)
                if ($r -eq 'fit') {
                    $old = Get-LfHash $f.FullName
                    $arc = Join-Path (Join-Path $Ws 'Backups\Archive\logo-fit-originals') ($sub.TrimEnd('/').Replace('/', '\'))
                    if (-not (Test-Path -LiteralPath $arc)) { New-Item -ItemType Directory -Path $arc -Force | Out-Null }
                    Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $arc $f.Name) -Force
                    Remove-Item -LiteralPath $f.FullName -Force
                    Move-Item -LiteralPath $tmp -Destination $f.FullName
                    $new = Get-LfHash $f.FullName
                    Update-LfStateHash $bgState $rel $old $new
                    Update-LfStateHash $glowState $rel $old $new
                    $res.Fit++
                    $f.Refresh()
                    $stamp = [string]$f.Length + ':' + [string]$f.LastWriteTimeUtc.Ticks
                } elseif (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
                $keep[$rel] = $stamp
            } catch { $res.Message = ('some logos skipped: ' + $_.Exception.Message) }
        }
        $lines = @('; logos LogoFit.ps1 has looked at (file|size:time). Delete this file to check them all again.')
        foreach ($k in ($keep.Keys | Sort-Object)) { $lines += ($k + '|' + $keep[$k]) }
        [System.IO.File]::WriteAllLines($stateF, [string[]]$lines)
        if ($res.Message -eq '') { $res.Message = ('{0} logo(s) trimmed to fit, {1} looked at' -f $res.Fit, $keep.Count) }
    } catch { $res.Message = ('could not run: ' + $_.Exception.Message) }
    return $res
}
