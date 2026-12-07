<#
    GameSeries.ps1 - one entry for a whole series in Browser Games.
    ---------------------------------------------------------------------------
    Steven, 2026-12-05: "I have lots of games that could get collapsed into a
    single title ... I don't need 5 Bloons TDs listed on there, when you could
    just pick it and then select which from there ... it really only needs to
    apply to anything in the browser games collection, ie windows or flash
    games, and only needs to show up within browser games."

    HOW IT WORKS
      * Settings\game-series.ini lists the series (Steven and Claude pick them
        together; nothing is grouped by guesswork):
            [Bloons TD]
            show = flash/Bloons TD5.swf        the one entry Browser Games keeps
            game = flash/Bloons TD.swf         every version, in the order the
            game = flash/Bloons TD 2.swf       picker shows them
            ...
      * Browser Games (and any other collection) keeps only the "show" game of
        each series; the others leave the collection. They stay on their own
        Flash / Windows shelf, untouched.
      * The "show" game is renamed to the series name in its game list (e.g.
        "Bloons TD"), with a description listing the versions. Its own name
        and description are remembered in Settings\game-series-state.json and
        put back if it stops being a series.
      * Pressing A on it: system\scripts\game-launch.vbs sees it is a series
        and runs SeriesPicker.ps1 first, a controller-friendly screen with
        every version; the one picked is what starts.
    Added 2026-12-06 (Steven: "add in the description a list of every game we
    have for that umbrella ... as the thumb box art each logo on a single image,
    no background, just each logo stacked ... use the logo that doesn't specify
    which version"):
      * logo = <file in Settings\series-logos> or <shelf/game> (that game's own
        logo): the series' logo in RetroBat, one that names no single version.
      * The box art is every version's logo stacked on one see-through picture,
        made again by itself whenever one of those logos changes.
      * Both are written to roms\<shelf>\images\series\ and the "show" game's
        marquee / thumbnail point there; its own pictures are remembered in the
        state file and put back if it stops being a series.
      * The description is the list of every version.
    Sync-GameSeries runs inside Sync-Collections (GameInfo.ps1), so at every
    PLAY, while RetroBat is closed. Every member must be on the same shelf as
    the "show" game (a Flash game and a PC game cannot share one launch).

    FUNCTIONS ONLY. ASCII only, Windows PowerShell 5.1. No function throws.
#>

# [ { Name; Show (rel); Games (rel list) } ], rel = "<shelf>/<file>" with / between
function Read-GameSeries([string]$Ws) {
    $f = Join-Path $Ws 'Settings\game-series.ini'
    $out = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $f)) { return @() }
    $cur = $null
    foreach ($l in [System.IO.File]::ReadAllLines($f)) {
        $t = $l.Trim()
        if ($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')) { continue }
        if ($t -match '^\[(.+)\]$') { $cur = [pscustomobject]@{ Name = $Matches[1].Trim(); Show = ''; Logo = ''; Games = (New-Object System.Collections.ArrayList) }; [void]$out.Add($cur); continue }
        if ($null -eq $cur) { continue }
        $eq = $t.IndexOf('='); if ($eq -lt 1) { continue }
        $k = $t.Substring(0, $eq).Trim().ToLowerInvariant()
        $v = $t.Substring($eq + 1).Trim().Replace('\', '/')
        if ($k -eq 'logo') { $cur.Logo = $v; continue }
        if ($v -notmatch '^[^/]+/[^/].*$') { continue }
        if ($k -eq 'show') { $cur.Show = $v }
        elseif ($k -eq 'game') { [void]$cur.Games.Add($v) }
    }
    foreach ($s in $out) {
        if ($s.Show -eq '' -and $s.Games.Count -gt 0) { $s.Show = $s.Games[0] }
        if ($s.Show -ne '' -and -not ($s.Games | Where-Object { $_ -ieq $s.Show })) { [void]$s.Games.Insert(0, $s.Show) }
    }
    return @($out | Where-Object { $_.Show -ne '' -and $_.Games.Count -ge 2 })
}

# collection entries ("./roms/flash/Bloons TD 2.swf", lower case) that leave collections
function Get-GameSeriesHidden([string]$Ws) {
    $h = @{}
    foreach ($s in @(Read-GameSeries $Ws)) {
        foreach ($g in $s.Games) { if ($g -ine $s.Show) { $h[('./roms/' + $g).ToLowerInvariant()] = $true } }
    }
    return $h
}

function Get-GsGameNode($Xml, [string]$File) {
    foreach ($e in @($Xml.SelectNodes('/gameList/game'))) {
        $p = [string]$e.SelectSingleNode('path').InnerText
        if ($p -ieq ('./' + $File) -or $p -ieq $File) { return $e }
    }
    return $null
}
function Set-GsField($Xml, $Node, [string]$Tag, [string]$Value) {
    $n = $Node.SelectSingleNode($Tag)
    if ($null -eq $n) { $n = $Xml.CreateElement($Tag); [void]$Node.AppendChild($n) }
    $n.InnerText = $Value
}

# --- series pictures (2026-12-06) -------------------------------------------------------
function Get-GsSafe([string]$Name) { return (($Name -replace '[\\/:*?"<>|]', '') -replace '\s+', ' ').Trim() }
# a game's logo file on disk (its game list's marquee, else <stem>-marquee.png)
function Get-GsLogoFile([string]$Root, $Xml, [string]$Rel) {
    $sh = $Rel.Split('/')[0]; $file = $Rel.Substring($Rel.IndexOf('/') + 1)
    $node = Get-GsGameNode $Xml $file
    $cands = @()
    if ($null -ne $node -and $null -ne $node.SelectSingleNode('marquee')) {
        $m = [string]$node.SelectSingleNode('marquee').InnerText
        if ($m -ne '' -and $m -notmatch '/series/') { $cands += (Join-Path (Join-Path $Root ('roms\' + $sh)) ($m -replace '^\./', '').Replace('/', '\')) }
    }
    $cands += (Join-Path $Root ('roms\' + $sh + '\images\' + [System.IO.Path]::GetFileNameWithoutExtension($file) + '-marquee.png'))
    foreach ($c in $cands) { if (Test-Path -LiteralPath $c) { return $c } }
    return ''
}
function Get-GsSig([string[]]$Files) {
    $parts = @()
    foreach ($f in $Files) { try { $i = Get-Item -LiteralPath $f; $parts += ($i.Name + ':' + $i.Length + ':' + $i.LastWriteTimeUtc.Ticks) } catch { $parts += ($f + ':gone') } }
    return ($parts -join '|')
}
# (2026-12-07) the box art: every logo on its own card, stacked like a deck,
# "Games in this collection:" above the top card. Drawn by SeriesArt.cs.
function New-GsStack([string[]]$Files, [string]$Out) {
    if (-not ('SeriesArtV1' -as [type])) {
        $cs = Join-Path $PSScriptRoot 'SeriesArt.cs'
        if (-not (Test-Path -LiteralPath $cs)) { return $false }
        Add-Type -TypeDefinition ([System.IO.File]::ReadAllText($cs)) -ReferencedAssemblies System.Drawing
    }
    return [bool][SeriesArtV1]::Render([string[]]@($Files), $Out)
}

# Names the "show" games after their series (and puts back the ones that are not any more).
# Returns @{ Message }
function Sync-GameSeries([string]$Root) {
    $ws = Join-Path $Root '_Wizard'
    $res = @{ Message = '' }
    $stateF = Join-Path $ws 'Settings\game-series-state.json'
    $state = @{}
    try {
        if (Test-Path -LiteralPath $stateF) {
            $j = [System.IO.File]::ReadAllText($stateF) | ConvertFrom-Json
            foreach ($p in $j.PSObject.Properties) { $state[$p.Name] = @{ Name = [string]$p.Value.Name; Desc = [string]$p.Value.Desc; Marquee = [string]$p.Value.Marquee; Thumb = [string]$p.Value.Thumb; HasPics = [bool]$p.Value.HasPics; Sig = [string]$p.Value.Sig } }
        }
    } catch { $state = @{} }
    $series = @(Read-GameSeries $ws)
    $want = @{}
    foreach ($s in $series) { $want[$s.Show.ToLowerInvariant()] = $s }
    # every shelf that has something to do
    $shelves = @{}
    foreach ($k in $want.Keys) { $shelves[$k.Split('/')[0]] = $true }
    foreach ($k in $state.Keys) { $shelves[$k.Split('/')[0]] = $true }
    # (2026-12-07, Steven: "only show the entire collection, and not each individual game")
    # The other versions get <hidden>true</hidden>, so RetroBat's All Games list and the shelf show
    # just the series; the picker still opens any of them. Every game hidden here is written down
    # (Settings\series-hidden.txt, "shelf|./file" like family-hidden.txt), so a game stops being
    # hidden only if this hid it, never one hidden by hand or by the family filter.
    $hidF = Join-Path $ws 'Settings\series-hidden.txt'
    $hid = @{}
    try { if (Test-Path -LiteralPath $hidF) { foreach ($l in [System.IO.File]::ReadAllLines($hidF)) { if ($l -ne '' -and -not $l.StartsWith(';')) { $hid[$l.ToLowerInvariant()] = $true } } } } catch { }
    $wantHide = @{}
    foreach ($s in $series) {
        foreach ($g in $s.Games) { if ($g -ine $s.Show) { $i = $g.IndexOf('/'); $wantHide[($g.Substring(0, $i) + '|./' + $g.Substring($i + 1)).ToLowerInvariant()] = $g } }
    }
    foreach ($k in $wantHide.Keys) { $shelves[$k.Split('|')[0]] = $true }
    foreach ($k in $hid.Keys) { $shelves[$k.Split('|')[0]] = $true }
    $hiddenN = 0; $shownN = 0
    $named = 0; $back = 0
    foreach ($sh in $shelves.Keys) {
        $list = Join-Path $Root ('roms\' + $sh + '\gamelist.xml')
        if (-not (Test-Path -LiteralPath $list)) { continue }
        try {
            $xml = New-Object System.Xml.XmlDocument
            $xml.Load($list)
            $changed = $false
            # put back the ones that stopped being a series
            foreach ($k in @($state.Keys)) {
                if ($k.Split('/')[0] -ne $sh -or $want.ContainsKey($k)) { continue }
                $node = Get-GsGameNode $xml ($k.Substring($k.IndexOf('/') + 1))
                if ($null -ne $node) {
                    Set-GsField $xml $node 'name' $state[$k].Name; Set-GsField $xml $node 'desc' $state[$k].Desc
                    if ($state[$k].HasPics) { Set-GsField $xml $node 'marquee' $state[$k].Marquee; Set-GsField $xml $node 'thumbnail' $state[$k].Thumb }
                    $changed = $true; $back++
                }
                $state.Remove($k)
            }
            foreach ($k in @($want.Keys)) {
                if ($k.Split('/')[0] -ne $sh) { continue }
                $s = $want[$k]
                $node = Get-GsGameNode $xml ($s.Show.Substring($s.Show.IndexOf('/') + 1))
                if ($null -eq $node) { continue }
                $curName = [string]$node.SelectSingleNode('name').InnerText
                $curDesc = $(if ($null -ne $node.SelectSingleNode('desc')) { [string]$node.SelectSingleNode('desc').InnerText } else { '' })
                if (-not $state.ContainsKey($k)) { $state[$k] = @{ Name = $curName; Desc = $curDesc; Marquee = ''; Thumb = ''; HasPics = $false; Sig = '' } }
                # the versions by their own names, as their game lists have them
                $names = @(); $logos = @()
                foreach ($g in $s.Games) {
                    if ($g.Split('/')[0] -ne $sh) { continue }
                    if ($g -ieq $s.Show) { $names += $state[$k].Name }
                    else {
                        $gn = Get-GsGameNode $xml ($g.Substring($g.IndexOf('/') + 1))
                        if ($null -ne $gn) { $names += [string]$gn.SelectSingleNode('name').InnerText }
                        else { $names += [System.IO.Path]::GetFileNameWithoutExtension($g) }
                    }
                    $lf = Get-GsLogoFile $Root $xml $g
                    if ($lf -ne '') { $logos += $lf }
                }
                $desc = ('{0} games in one. Press A and pick which one to play:' -f $names.Count) + "`n" + (($names | ForEach-Object { '- ' + $_ }) -join "`n")
                if ($curName -ne $s.Name -or $curDesc -ne $desc) { Set-GsField $xml $node 'name' $s.Name; Set-GsField $xml $node 'desc' $desc; $changed = $true; $named++ }
                # (2026-12-06) the series' own logo and the stacked box art
                try {
                    if (-not $state[$k].HasPics) {
                        $state[$k].Marquee = $(if ($null -ne $node.SelectSingleNode('marquee')) { [string]$node.SelectSingleNode('marquee').InnerText } else { '' })
                        $state[$k].Thumb = $(if ($null -ne $node.SelectSingleNode('thumbnail')) { [string]$node.SelectSingleNode('thumbnail').InnerText } else { '' })
                        $state[$k].HasPics = $true
                    }
                    $dir = Join-Path $Root ('roms\' + $sh + '\images\series')
                    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
                    $safe = Get-GsSafe $s.Name
                    $logoSrc = ''
                    if ($s.Logo -ne '') {
                        if ($s.Logo -match '^[^/]+/.+\.[a-z0-9]+$' -and $s.Logo -notmatch '\.png$') { $logoSrc = Get-GsLogoFile $Root $xml $s.Logo }
                        else { $p = Join-Path $ws ('Settings\series-logos\' + $s.Logo); if (Test-Path -LiteralPath $p) { $logoSrc = $p } }
                    }
                    $mq = Join-Path $dir ($safe + '-marquee.png'); $th = Join-Path $dir ($safe + '-thumb.png')
                    $sig = (Get-GsSig (@($logos) + @($logoSrc))) + '|v3'
                    if ($sig -ne $state[$k].Sig -or -not (Test-Path -LiteralPath $th)) {
                        if ($logoSrc -ne '') { Copy-Item -LiteralPath $logoSrc -Destination $mq -Force }
                        try { [void](New-GsStack $logos $th) } catch { $res.Message = ('series box art: ' + $s.Name + ': ' + $_.Exception.Message) }
                        $state[$k].Sig = $sig
                    }
                    $wantM = $(if (Test-Path -LiteralPath $mq) { './images/series/' + $safe + '-marquee.png' } else { $state[$k].Marquee })
                    $wantT = $(if (Test-Path -LiteralPath $th) { './images/series/' + $safe + '-thumb.png' } else { $state[$k].Thumb })
                    $nm = $node.SelectSingleNode('marquee'); $nt = $node.SelectSingleNode('thumbnail')
                    if ($null -eq $nm -or [string]$nm.InnerText -ne $wantM) { if ($wantM -ne '') { Set-GsField $xml $node 'marquee' $wantM; $changed = $true } }
                    if ($null -eq $nt -or [string]$nt.InnerText -ne $wantT) { if ($wantT -ne '') { Set-GsField $xml $node 'thumbnail' $wantT; $changed = $true } }
                } catch { $res.Message = ('series pictures: ' + $s.Name + ': ' + $_.Exception.Message) }
            }
            # (2026-12-07) hide the other versions; show again the ones this hid that left their series.
            # The record changes only once the game list is saved.
            $hidAdd = @(); $hidDel = @()
            foreach ($k in @($wantHide.Keys)) {
                if ($k.Split('|')[0] -ne $sh) { continue }
                $g = $wantHide[$k]
                $node = Get-GsGameNode $xml ($g.Substring($g.IndexOf('/') + 1))
                if ($null -eq $node) { continue }
                $hn = $node.SelectSingleNode('hidden')
                if ($null -eq $hn -or ([string]$hn.InnerText).Trim() -ne 'true') { Set-GsField $xml $node 'hidden' 'true'; $changed = $true; $hidAdd += $k; $hiddenN++ }
            }
            foreach ($k in @($hid.Keys)) {
                if ($k.Split('|')[0] -ne $sh -or $wantHide.ContainsKey($k)) { continue }
                $node = Get-GsGameNode $xml ($k.Substring($k.IndexOf('|') + 3))
                if ($null -ne $node) { $hn = $node.SelectSingleNode('hidden'); if ($null -ne $hn) { [void]$node.RemoveChild($hn); $changed = $true; $shownN++ } }
                $hidDel += $k
            }
            if ($changed) {
                $b = Join-Path $ws ('Backups\Archive\' + $sh + '-gamelist_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '_series')
                New-Item -ItemType Directory -Path $b -Force | Out-Null
                Copy-Item -LiteralPath $list -Destination (Join-Path $b 'gamelist.xml') -Force
                $set = New-Object System.Xml.XmlWriterSettings
                $set.Indent = $true; $set.IndentChars = "`t"; $set.Encoding = New-Object System.Text.UTF8Encoding($false)
                $w = [System.Xml.XmlWriter]::Create($list, $set)
                try { $xml.Save($w) } finally { $w.Close() }
            }
            foreach ($k in $hidAdd) { $hid[$k] = $true }
            foreach ($k in $hidDel) { $hid.Remove($k) }
        } catch { $res.Message = ('series: ' + $sh + ' skipped: ' + $_.Exception.Message) }
    }
    try {
        $o = New-Object psobject
        foreach ($k in ($state.Keys | Sort-Object)) { $o | Add-Member -NotePropertyName $k -NotePropertyValue ([pscustomobject]$state[$k]) }
        [System.IO.File]::WriteAllText($stateF, ($o | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
    try {
        $lines = @('; Games the series hid (GameSeries.ps1). Shown again only by it, when they leave a series.') + @($hid.Keys | Sort-Object)
        [System.IO.File]::WriteAllLines($hidF, [string[]]$lines)
    } catch { }
    if ($res.Message -eq '') { $res.Message = ('{0} series ({1} renamed, {2} put back, {3} versions hidden, {4} shown again)' -f $series.Count, $named, $back, $hiddenN, $shownN) }
    return $res
}
