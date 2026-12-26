<#
    GamePrep.ps1 - getting the games ready for RetroBat, only when something
    changed, and mostly while nobody is waiting.                (2026-12-07)

    Steven: "I dont want to have too many tools or steps setup for every time
    I press PLAY ... just do the health checks, and include in the health
    checks that our files are where theyre supposed to be, and only fix
    anything if anything is off." / "make sure it happens and wont cause
    issues when it crashes".

    THE FIX-UPS (the same ones PLAY always ran, same order, same code):
      1. Steam shelf         (SteamEngine.ps1, Sync-SteamSystem)
      2. Game lists          (GameInfo.ps1: player counts, controllers,
                              collections, game series)
      3. Family filter       (FamilyFilter.ps1)
      4. Logo backgrounds    (LogoBackground.ps1)
      5. Logo outlines       (LogoGlow.ps1)
      6. Logo sizes          (LogoFit.ps1; series pictures made again after)

    WHEN THEY RUN:
      * AFTER PLAYING. PLAY starts a small hidden helper (Run-GamePrep.ps1
        -AfterPlay). It waits for RetroBat to close, then does the fix-ups
        quietly, at low priority. If RetroBat starts again meanwhile, it
        stops between two fix-ups and waits again.
      * OVERNIGHT, if something asks for it (Run-GamePrep.ps1 -IfNeeded).
      * AT PLAY, only if something changed since the last time they all
        finished: the "fingerprint" below (file sizes and dates only, nothing
        is opened) differs, or the last run never finished (a crash, the PC
        turned off, the drive pulled out). Then PLAY runs them beside the
        window and shows each step.

    CRASH-SAFE BY DESIGN: the "all done" mark (Cache\prep-state.txt) is only
    written after every fix-up finished. Anything less, and the next PLAY
    simply does them all again, exactly like PLAY always did. Only one run
    at a time (Cache\prep.lock, with the process number, so a run that died
    never blocks anything).

    FUNCTIONS ONLY. Run-GamePrep.ps1 is the runner. ASCII only, Windows
    PowerShell 5.1. No function throws.
#>

function Get-GpFile([string]$Root, [string]$Name) { return (Join-Path (Join-Path $Root '_Wizard\Cache') $Name) }

function Write-GpLog([string]$Root, [string]$Text) {
    try {
        $f = Join-Path (Join-Path $Root '_Wizard\Cache\logs') 'game-prep.log'
        $d = Split-Path $f -Parent
        if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 1MB) { Move-Item -LiteralPath $f -Destination ($f + '.old') -Force }
        [System.IO.File]::AppendAllText($f, ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $Text + "`r`n"))
    } catch { }
}

function Test-GpRetroBatRunning {
    try { return ($null -ne (Get-Process -Name 'emulationstation', 'RetroBat', 'BatGui' -ErrorAction SilentlyContinue)) } catch { return $false }
}

# --- which Steam games are there, and nothing else about them ------------------
# (2026-12-26) This used to be the date on the steamapps folder. Steam touches
# that folder every time any game updates, so nearly every PLAY did all the
# fix-ups (about 18 seconds) with nothing for them to do. What the Steam shelf
# is made from is each game's number, name, folder and "is it installed", so
# that is what counts. 92 games take a few hundredths of a second to read.
function Get-GpSteamGames([string]$SteamApps) {
    $o = New-Object System.Text.StringBuilder
    foreach ($fi in @((New-Object System.IO.DirectoryInfo($SteamApps)).GetFiles('appmanifest_*.acf') | Sort-Object Name)) {
        $l = $fi.Name
        try {
            $t = [System.IO.File]::ReadAllText($fi.FullName)
            foreach ($k in @('name', 'installdir')) { $l += '|' + [regex]::Match($t, ('"' + $k + '"\s+"((?:[^"\\]|\\.)*)"')).Groups[1].Value }
            $flags = 0; [void][int]::TryParse([regex]::Match($t, '"StateFlags"\s+"(\d+)"').Groups[1].Value, [ref]$flags)
            $l += '|' + [string](($flags -band 4) -ne 0)
        } catch { $l += '|unreadable' }   # Steam is writing it this moment
        [void]$o.Append($l + "`n")
    }
    return $o.ToString()
}

# --- the fingerprint: everything the fix-ups read, by size and date only ------
function Get-GpFingerprint([string]$Root) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('v2|' + $env:COMPUTERNAME + "`n")
    $add = { param($fi) [void]$sb.Append($fi.FullName.Substring($Root.Length) + '|' + $fi.Length + '|' + $fi.LastWriteTimeUtc.Ticks + "`n") }
    $roms = Join-Path $Root 'roms'
    if (Test-Path -LiteralPath $roms) {
        foreach ($d in @((New-Object System.IO.DirectoryInfo($roms)).GetDirectories() | Sort-Object Name)) {
            # a game added or taken away changes the folder's own date
            [void]$sb.Append('dir|' + $d.Name + '|' + $d.LastWriteTimeUtc.Ticks + "`n")
            foreach ($fi in @($d.GetFiles('gamelist.xml'))) { & $add $fi }
            $img = Join-Path $d.FullName 'images'
            if (Test-Path -LiteralPath $img) {
                $di = New-Object System.IO.DirectoryInfo($img)
                foreach ($fi in @($di.GetFiles('*-marquee.png') | Sort-Object Name)) { & $add $fi }
                $ser = Join-Path $img 'series'
                if (Test-Path -LiteralPath $ser) { foreach ($fi in @((New-Object System.IO.DirectoryInfo($ser)).GetFiles('*.png') | Sort-Object Name)) { & $add $fi } }
            }
        }
    }
    # the hand-made lists and switches
    $set = Join-Path $Root '_Wizard\Settings'
    if (Test-Path -LiteralPath $set) { foreach ($fi in @((New-Object System.IO.DirectoryInfo($set)).GetFiles('*', [System.IO.SearchOption]::AllDirectories) | Sort-Object FullName)) { & $add $fi } }
    # the fix-ups themselves: an update to any of them means run them again
    $scr = Join-Path $Root '_Wizard\Program\scripts'
    if (Test-Path -LiteralPath $scr) {
        $di = New-Object System.IO.DirectoryInfo($scr)
        foreach ($fi in @(@($di.GetFiles('*.ps1')) + @($di.GetFiles('*.cs')) | Sort-Object Name)) { & $add $fi }
    }
    # Steam on this computer: a game installed or removed
    if (Get-Command Get-SteamComputerLibraries -ErrorAction SilentlyContinue) {
        try {
            foreach ($lib in @(Get-SteamComputerLibraries -Root $Root)) {
                $sa = Join-Path $lib 'steamapps'
                if (Test-Path -LiteralPath $sa) { [void]$sb.Append('steam|' + $sa + "`n" + (Get-GpSteamGames $sa)) }
            }
            if (Get-Command Get-SteamProfileFile -ErrorAction SilentlyContinue) {
                $pf = Get-SteamProfileFile -Root $Root
                if ($pf -ne '' -and (Test-Path -LiteralPath $pf)) { & $add (Get-Item -LiteralPath $pf) }
            }
        } catch { [void]$sb.Append("steam|unknown`n") }
    }
    $sha = [System.Security.Cryptography.SHA1]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($sb.ToString())))).Replace('-', '') }
    finally { $sha.Dispose() }
}

# All fix-ups finished since anything changed? (and no more than 7 days ago, as a safety net)
function Test-GpClean([string]$Root) {
    try {
        $f = Get-GpFile $Root 'prep-state.txt'
        if (-not (Test-Path -LiteralPath $f)) { return $false }
        $kv = @{}
        foreach ($l in [System.IO.File]::ReadAllLines($f)) { $i = $l.IndexOf('='); if ($i -gt 0) { $kv[$l.Substring(0, $i).Trim()] = $l.Substring($i + 1).Trim() } }
        if ([string]$kv['clean'] -eq '') { return $false }
        $when = [datetime]::MinValue
        if (-not [datetime]::TryParseExact([string]$kv['when'], 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$when)) { return $false }
        if (((Get-Date) - $when).TotalDays -gt 7) { return $false }
        return ($kv['clean'] -eq (Get-GpFingerprint $Root))
    } catch { return $false }
}

# --- one run at a time ----------------------------------------------------------
function Test-GpBusy([string]$Root, [string]$Kind = 'prep') {
    try {
        $f = Get-GpFile $Root ($Kind + '.lock')
        if (-not (Test-Path -LiteralPath $f)) { return $false }
        $p = ([System.IO.File]::ReadAllText($f)).Trim().Split('|')
        if ($p.Count -lt 2) { return $false }
        $proc = Get-Process -Id ([int]$p[0]) -ErrorAction SilentlyContinue
        if ($null -eq $proc) { return $false }
        # the same process, not a new one that got the same number (2 s slack for how the time is read)
        return ([math]::Abs($proc.StartTime.ToUniversalTime().Ticks - [long]$p[1]) -lt 20000000)
    } catch { return $false }
}
function Enter-GpLock([string]$Root, [string]$Kind = 'prep') {
    $f = Get-GpFile $Root ($Kind + '.lock')
    $me = Get-Process -Id $PID
    $txt = ([string]$PID + '|' + [string]$me.StartTime.ToUniversalTime().Ticks)
    for ($try = 0; $try -lt 2; $try++) {
        try {
            $d = Split-Path $f -Parent
            if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            $fs = New-Object System.IO.FileStream($f, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::Read)
            try { $b = [System.Text.Encoding]::ASCII.GetBytes($txt); $fs.Write($b, 0, $b.Length) } finally { $fs.Dispose() }
            return $true
        } catch {
            if (Test-GpBusy $Root $Kind) { return $false }
            try { Remove-Item -LiteralPath $f -Force -ErrorAction Stop } catch { return $false }   # left by a run that died
        }
    }
    return $false
}
function Exit-GpLock([string]$Root, [string]$Kind = 'prep') {
    try {
        $f = Get-GpFile $Root ($Kind + '.lock')
        if ((Test-Path -LiteralPath $f) -and ([System.IO.File]::ReadAllText($f)).StartsWith([string]$PID + '|')) { Remove-Item -LiteralPath $f -Force }
    } catch { }
}

function Set-GpProgress([string]$Root, [int]$Step, [int]$Of, [string]$Label) {
    try { [System.IO.File]::WriteAllText((Get-GpFile $Root 'prep-progress.txt'), ('{0}|{1}|{2}' -f $Step, $Of, $Label)) } catch { }
}
# @{ Step; Of; Label } or $null
function Read-GpProgress([string]$Root) {
    try {
        $p = ([System.IO.File]::ReadAllText((Get-GpFile $Root 'prep-progress.txt'))).Split('|')
        if ($p.Count -ge 3) { return @{ Step = [int]$p[0]; Of = [int]$p[1]; Label = $p[2] } }
    } catch { }
    return $null
}

# --- the fix-ups --------------------------------------------------------------
# Returns @{ Done (all six worked); Lines (what each said) }.
# -StopWhenRetroBatStarts: the after-play run stops between two fix-ups if
# RetroBat is started again, and leaves the rest for later.
function Invoke-GamePrep([string]$Root, [switch]$StopWhenRetroBatStarts) {
    $res = @{ Done = $false; Lines = @() }
    $ws = Join-Path $Root '_Wizard'
    $scr = Join-Path $ws 'Program\scripts'
    # wait (up to 2 minutes) if another run is going, then take the lock
    $t0 = Get-Date
    while (-not (Enter-GpLock $Root 'prep')) {
        if (((Get-Date) - $t0).TotalSeconds -gt 120) { $res.Lines += 'another run is still going, left to it'; return $res }
        Start-Sleep -Milliseconds 500
    }
    $started = Get-Date
    try {
        # a fresh start: no "all done" mark until this run really is
        try { $sf = Get-GpFile $Root 'prep-state.txt'; if (Test-Path -LiteralPath $sf) { Remove-Item -LiteralPath $sf -Force } } catch { }
        $failed = $false
        $libs = @('ProfileEngine.ps1', 'SteamEngine.ps1', 'PlayerCounts.ps1', 'GameInfo.ps1', 'FamilyFilter.ps1', 'LogoGlow.ps1', 'LogoBackground.ps1', 'LogoFit.ps1')
        foreach ($l in $libs) {
            $p = Join-Path $scr $l
            if (Test-Path -LiteralPath $p) { try { . $p } catch { $failed = $true; $res.Lines += ('could not load ' + $l + ': ' + $_.Exception.Message) } }
        }
        $steps = @(
            @{ Label = 'Steam games'; Run = {
                if (-not (Get-Command Sync-SteamSystem -ErrorAction SilentlyContinue)) { return 'steam: not here, skipped' }
                return ('steam: ' + (Sync-SteamSystem -Root $Root).Message) } },
            @{ Label = 'Game lists'; Run = {
                if (-not (Get-Command Invoke-GameInfoSync -ErrorAction SilentlyContinue)) { return 'game lists: GameInfo.ps1 not found, skipped' }
                $gi = Invoke-GameInfoSync -Root $Root
                $o = @($gi.Messages | ForEach-Object { 'game lists: ' + $_ })
                if ($gi.SettingsChanged) {
                    $ap = Join-Path $scr 'Apply-Settings.ps1'
                    if (Test-Path -LiteralPath $ap) { $null = & $ap *>&1; $o += 'game lists: controller settings changed, applied them' }
                }
                return $o } },
            @{ Label = 'Family filter'; Run = {
                if (-not (Get-Command Sync-FamilyFilter -ErrorAction SilentlyContinue)) { return 'family filter: not here, skipped' }
                return ('family filter: ' + (Sync-FamilyFilter $Root $ws).Message) } },
            @{ Label = 'Logo backgrounds'; Run = {
                if (-not (Get-Command Sync-LogoBackground -ErrorAction SilentlyContinue)) { return 'logo backgrounds: not here, skipped' }
                return ('logo backgrounds: ' + (Sync-LogoBackground $Root $ws).Message) } },
            @{ Label = 'Logo outlines'; Run = {
                if (-not (Get-Command Sync-LogoGlow -ErrorAction SilentlyContinue)) { return 'logo glow: not here, skipped' }
                return ('logo glow: ' + (Sync-LogoGlow $Root $ws).Message) } },
            @{ Label = 'Logo sizes'; Run = {
                if (-not (Get-Command Sync-LogoFit -ErrorAction SilentlyContinue)) { return 'logo fit: not here, skipped' }
                $lf = Sync-LogoFit $Root $ws
                $o = @('logo fit: ' + $lf.Message)
                # a series' logo and box art are made from its games' logos
                if ($lf.Fit -gt 0 -and (Get-Command Sync-GameSeries -ErrorAction SilentlyContinue)) { $o += ('logo fit: series pictures made again - ' + (Sync-GameSeries $Root).Message) }
                return $o } }
        )
        $n = $steps.Count
        for ($i = 0; $i -lt $n; $i++) {
            if ($StopWhenRetroBatStarts -and (Test-GpRetroBatRunning)) { $res.Lines += 'RetroBat started again, the rest waits until it closes'; return $res }
            Set-GpProgress $Root ($i + 1) $n $steps[$i].Label
            $ts = Get-Date
            try { foreach ($line in @(& $steps[$i].Run)) { $res.Lines += ('{0} ({1:0.0} s)' -f $line, ((Get-Date) - $ts).TotalSeconds) } }
            catch { $failed = $true; $res.Lines += ($steps[$i].Label + ': could not apply - ' + $_.Exception.Message) }
        }
        # one that failed: no mark, so the next PLAY tries them all again (as PLAY always did)
        if ($failed) { $res.Lines += 'not all of them worked, so the next PLAY does them again'; return $res }
        # all six worked: the mark, with the fingerprint of how things are NOW
        $fp = Get-GpFingerprint $Root
        [System.IO.File]::WriteAllLines((Get-GpFile $Root 'prep-state.txt'), [string[]]@(
            '; GamePrep.ps1: every fix-up finished at "when", and this is how the files looked then.',
            '; Delete this file and the next PLAY does them all again.',
            ('when = ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')),
            ('clean = ' + $fp)))
        $res.Done = $true
        $res.Lines += ('all done in {0:0.0} s' -f ((Get-Date) - $started).TotalSeconds)
    }
    catch { $res.Lines += ('stopped: ' + $_.Exception.Message) }
    finally {
        Set-GpProgress $Root 0 0 ''
        Exit-GpLock $Root 'prep'
    }
    return $res
}
