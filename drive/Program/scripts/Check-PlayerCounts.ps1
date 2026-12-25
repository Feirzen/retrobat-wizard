<#
    Check-PlayerCounts.ps1
    ---------------------------------------------------------------------------
    Lists every game that does not have a hand-checked player count yet, so
    you can copy the list to Claude (or fill the numbers in yourself).

    It only LOOKS. Nothing on the drive is changed except one text file in
    Cache\ (player-counts-check.txt), which is safe to delete any time.

    What it shows, in plain words:
      1. Games missing a count: in a game list, not in player-counts.ini.
         Handheld systems are skipped, because they get 1 automatically.
         The lines are already in player-counts.ini format with a ? for the
         count, so they can be pasted straight under their [console].
      2. Counts that will change on the next PLAY: the game list still shows
         a different number than player-counts.ini (normal after a re-scrape).
      3. The 5+ Players shelf: every game the list says 5 or more people can
         play on this couch.

    The list is also copied to the clipboard and opened in Notepad.
    Added by the night shift, Dec 2026 (flag s20261222075522). Windows PowerShell 5.1.
#>

$ErrorActionPreference = 'Stop'
$root    = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$ws      = Join-Path $root '_Wizard'
$romsDir = Join-Path $root 'roms'
$listPath = Join-Path $ws 'Settings\player-counts.ini'
$outDir  = Join-Path $ws 'Cache'
$outPath = Join-Path $outDir 'player-counts-check.txt'
$utf8    = New-Object System.Text.UTF8Encoding($false)

. (Join-Path $PSScriptRoot 'PlayerCounts.ps1')

if (-not (Test-Path -LiteralPath $listPath)) { Write-Host '  No player-counts.ini found, nothing to check.'; return }
if (-not (Test-Path -LiteralPath $romsDir))  { Write-Host '  No roms folder found, nothing to check.'; return }

$list = Read-PlayerCountList $listPath

# Same list as PlayerCounts.ps1: one screen means one player, so these get 1
# automatically unless player-counts.ini says otherwise.
$handhelds = @('gb','gbc','gba','nds','3ds','gamegear','psp','ngp','ngpc',
               'wonderswan','wonderswancolor','pokemini','virtualboy','gw',
               'flash','scummvm')

$gameRx    = New-Object System.Text.RegularExpressions.Regex('<game\b[^>]*>.*?</game>', 'Singleline')
$pathRx    = New-Object System.Text.RegularExpressions.Regex('<path>(.*?)</path>', 'Singleline')
$nameRx    = New-Object System.Text.RegularExpressions.Regex('<name>(.*?)</name>', 'Singleline')
$playersRx = New-Object System.Text.RegularExpressions.Regex('<players>(.*?)</players>', 'Singleline')

$missing = [ordered]@{}           # console -> list of ini-ready lines
$stale   = New-Object System.Collections.ArrayList
$party   = New-Object System.Collections.ArrayList
$total = 0; $nMissing = 0; $problems = @()

foreach ($dir in @(Get-ChildItem -LiteralPath $romsDir -Directory | Sort-Object Name)) {
    $gl = Join-Path $dir.FullName 'gamelist.xml'
    if (-not (Test-Path -LiteralPath $gl)) { continue }
    $console = $dir.Name.ToLowerInvariant()
    $wanted = @{}
    if ($list.ContainsKey($console)) { $wanted = $list[$console] }
    try { $text = [System.IO.File]::ReadAllText($gl, $utf8) }
    catch { $problems += ($console + ': ' + $_.Exception.Message); continue }

    foreach ($m in $gameRx.Matches($text)) {
        $pm = $pathRx.Match($m.Value)
        if (-not $pm.Success) { continue }
        $total++
        $path = [System.Net.WebUtility]::HtmlDecode($pm.Groups[1].Value).Trim()
        if ($path.StartsWith('./')) { $path = $path.Substring(2) }
        $key = ConvertTo-PcKey $path
        $nm = $nameRx.Match($m.Value)
        $title = $path
        if ($nm.Success) { $title = [System.Net.WebUtility]::HtmlDecode($nm.Groups[1].Value).Trim() }
        $pl = $playersRx.Match($m.Value)
        $current = ''
        if ($pl.Success) { $current = $pl.Groups[1].Value.Trim() }

        if ($wanted.ContainsKey($key)) {
            $count = [string]$wanted[$key]
            if ($current -ne $count) { [void]$stale.Add(("[{0}]  {1}: shows {2}, becomes {3} on the next PLAY" -f $console, $title, $(if ($current) { $current } else { 'nothing' }), $count)) }
            $most = 0
            foreach ($d in [System.Text.RegularExpressions.Regex]::Matches($count, '\d+')) { if ([int]$d.Value -gt $most) { $most = [int]$d.Value } }
            if ($most -ge 5) { [void]$party.Add((New-Object psobject -Property @{ Most = $most; Line = ("{0,-6} {1}   [{2}]" -f $count, $title, $console) })) }
            continue
        }
        if ($handhelds -contains $console) { continue }

        if (-not $missing.Contains($console)) { $missing[$console] = New-Object System.Collections.ArrayList }
        $says = $current; if ($says -eq '') { $says = 'nothing' }
        [void]$missing[$console].Add(("?     | {0} | {1}   ; scraper says {2}" -f $path, $title, $says))
        $nMissing++
    }
}

$out = New-Object System.Collections.ArrayList
[void]$out.Add('PLAYER COUNT CHECK  ' + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
[void]$out.Add(("{0} games looked at. {1} have no hand-checked count yet." -f $total, $nMissing))
[void]$out.Add('Rule: how many people on the same couch can play on ONE console (taking turns counts, online does not).')
[void]$out.Add('')
[void]$out.Add('1. GAMES MISSING A COUNT')
if ($nMissing -eq 0) { [void]$out.Add('   None. Every game is covered.') }
else {
    [void]$out.Add('   Paste a block under the same [console] in Settings\player-counts.ini and')
    [void]$out.Add('   swap each ? for the real number (like 1, 1-2 or 1-4), or send the list to Claude.')
    foreach ($c in $missing.Keys) {
        [void]$out.Add('')
        [void]$out.Add('[' + $c + ']')
        foreach ($l in $missing[$c]) { [void]$out.Add($l) }
    }
}
[void]$out.Add('')
[void]$out.Add('2. COUNTS THAT CHANGE ON THE NEXT PLAY')
if ($stale.Count -eq 0) { [void]$out.Add('   None. The game lists match player-counts.ini.') }
else { foreach ($l in $stale) { [void]$out.Add('   ' + $l) } }
[void]$out.Add('')
[void]$out.Add(("3. THE 5+ PLAYERS SHELF ({0} games)" -f $party.Count))
foreach ($p in @($party | Sort-Object @{ Expression = 'Most'; Descending = $true }, Line)) { [void]$out.Add('   ' + $p.Line) }
if ($problems.Count -gt 0) { [void]$out.Add(''); [void]$out.Add('Could not read: ' + ($problems -join '; ')) }

if (-not (Test-Path -LiteralPath $outDir)) { New-Item -ItemType Directory -Path $outDir | Out-Null }
[System.IO.File]::WriteAllLines($outPath, [string[]]$out, $utf8)
try { Set-Clipboard -Value ([string]::Join("`r`n", [string[]]$out)) } catch { }

Write-Host ("  {0} games looked at." -f $total)
Write-Host ("  {0} still need a player count." -f $nMissing)
Write-Host ("  {0} will change the next time you press PLAY." -f $stale.Count)
Write-Host ("  {0} are on the 5+ Players shelf." -f $party.Count)
Write-Host ''
Write-Host '  The full list is copied, and it is opening in Notepad now.'
Write-Host ('  (It is saved here too: ' + $outPath + ')')
try { Start-Process notepad.exe -ArgumentList ('"' + $outPath + '"') } catch { }
