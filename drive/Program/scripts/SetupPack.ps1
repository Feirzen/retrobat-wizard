<#
    SetupPack.ps1 - Steven's RetroBat setup, without the games.
    ---------------------------------------------------------------------------
    Steven, 2026-12-07: "I basically want everyone to be able to get my exact
    current setup, apart from uploading the specific same games I have, which
    if they did find all the same games and upload them, I would want them to
    end up with the EXACT same setup ... if people add any games that I have
    made logos or images for, the images and logos are there waiting for them."

    THE PACK (built on Steven's drive by tools/setup_pack.py, kept on GitHub:
    setup-pack/pack.json in the repo, the zips on the "setup-pack" release)
      art-<shelf>.zip   every picture of every game on that shelf
      info.zip          his game lists (names, descriptions, players, genres,
                        series, art) and the browser-game shortcuts
      theme.zip         his console intro videos + the Browser Games look
      splash.zip        his RetroBat start-up videos
    No game file is ever in it.

    WHAT HAPPENS
      Install-SetupPack (first setup, and the "Get Steven's Setup Pack" button):
        downloads what is new or changed, checks every file's SHA-256, and
        unpacks it into _Wizard\SetupPack. Start-up videos go straight into
        RetroBat's video folder, and his start-up video settings are written
        once. The browser-game shortcuts go on the Windows shelf if missing.
      Sync-SetupPack (every PLAY, inside the game-list step, RetroBat closed):
        for each game in his lists whose file is on this drive and that has
        not been done yet: his name, description, players, genre, series and
        pictures go into this drive's game list, and the pictures are copied
        next to the game. Each game is done ONCE (Settings\setup-pack-applied.txt),
        so anything changed here afterwards stays changed.
        Also makes an empty RetroBat collection file for each collection in
        Settings\collections.ini, so the Browser Games tile fills itself.
      The family filter lists, player counts, series, logo settings and the
      logo tools' records ship as SEEDS with the wizard (written once, never
      synced again), so his edited logos are never edited a second time.

    FUNCTIONS ONLY. ASCII only, Windows PowerShell 5.1. No function throws.
#>

$script:SpPackUrl = 'https://raw.githubusercontent.com/Feirzen/retrobat-wizard/main/setup-pack/pack.json'
$script:SpFileUrl = 'https://github.com/Feirzen/retrobat-wizard/releases/download/setup-pack/'
$script:SpArtFields = @('image', 'thumbnail', 'marquee', 'fanart')

function Get-SpUtf8 { return (New-Object System.Text.UTF8Encoding($false)) }

function Save-SpFile([string]$Url, [string]$OutFile, $OnBytes = $null) {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    $req = [System.Net.HttpWebRequest]::Create($Url)
    $req.UserAgent = 'RetroBat-Wizard'; $req.AllowAutoRedirect = $true
    $req.Timeout = 60000; $req.ReadWriteTimeout = 120000
    $resp = $req.GetResponse()
    try {
        $in = $resp.GetResponseStream(); $out = [System.IO.File]::Create($OutFile)
        try {
            $buf = New-Object byte[] (256KB); $got = [long]0
            while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $out.Write($buf, 0, $n); $got += $n
                if ($null -ne $OnBytes) { & $OnBytes $got }
            }
        }
        finally { $out.Close(); $in.Close() }
    }
    finally { $resp.Close() }
}

function Get-SpSha([string]$Path) { return ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()) }

function Read-SpInstalled([string]$Ws) {
    $h = @{}
    $f = Join-Path $Ws 'Settings\setup-pack.txt'
    if (Test-Path -LiteralPath $f) {
        foreach ($l in [System.IO.File]::ReadAllLines($f)) {
            if ($l -eq '' -or $l.StartsWith(';')) { continue }
            $i = $l.IndexOf('='); if ($i -gt 0) { $h[$l.Substring(0, $i).Trim()] = $l.Substring($i + 1).Trim() }
        }
    }
    return $h
}
function Write-SpInstalled([string]$Ws, $H) {
    $lines = @('; The Setup Pack files this drive has (SetupPack.ps1). Delete this file to get them all again.')
    foreach ($k in ($H.Keys | Sort-Object)) { $lines += ($k + ' = ' + $H[$k]) }
    [System.IO.File]::WriteAllLines((Join-Path $Ws 'Settings\setup-pack.txt'), [string[]]$lines)
}

# Unpacks a zip under $Dest. $NewTime: give every file today's time (the theme
# restore copies a video only when it is newer than the theme's own).
# $OnlyMissing: never replace a file that is already there.
function Expand-SpZip([string]$Zip, [string]$Dest, [switch]$NewTime, [switch]$OnlyMissing) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $n = 0
    $z = [System.IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        foreach ($e in $z.Entries) {
            if ($e.FullName.EndsWith('/') -or $e.Name -eq '') { continue }
            $rel = $e.FullName.Replace('/', '\')
            if ($rel.Contains('..')) { continue }
            $out = Join-Path $Dest $rel
            if ($OnlyMissing -and (Test-Path -LiteralPath $out)) { continue }
            $dir = Split-Path $out -Parent
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $true)
            if ($NewTime) { try { (Get-Item -LiteralPath $out).LastWriteTime = Get-Date } catch { } }
            $n++
        }
    }
    finally { $z.Dispose() }
    return $n
}

# His start-up video settings, written into retrobat.ini [SplashScreen] once.
function Set-SpSplash([string]$Root, $Splash) {
    $ini = Join-Path $Root 'retrobat.ini'
    if (-not (Test-Path -LiteralPath $ini) -or $null -eq $Splash) { return }
    $lines = New-Object System.Collections.ArrayList
    [void]$lines.AddRange([string[]][System.IO.File]::ReadAllLines($ini))
    $want = @{}; foreach ($p in $Splash.PSObject.Properties) { $want[$p.Name] = [string]$p.Value }
    $in = $false; $end = -1; $done = @{}
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $t = ([string]$lines[$i]).Trim()
        if ($t.StartsWith('[')) { if ($in) { $end = $i; break }; $in = ($t -eq '[SplashScreen]'); continue }
        if (-not $in -or $t.StartsWith(';')) { continue }
        $eq = $t.IndexOf('='); if ($eq -lt 1) { continue }
        $k = $t.Substring(0, $eq).Trim()
        if ($want.ContainsKey($k)) { $lines[$i] = ($k + '=' + $want[$k]); $done[$k] = $true }
    }
    if ($in -and $end -lt 0) { $end = $lines.Count }
    if ($end -ge 0) { foreach ($k in $want.Keys) { if (-not $done.ContainsKey($k)) { $lines.Insert($end, ($k + '=' + $want[$k])); $end++ } } }
    [System.IO.File]::WriteAllLines($ini, [string[]]$lines)
}

# Downloads and unpacks what is new. $OnStatus gets a line of text to show.
# Returns @{ Ok; Message; Got }.
function Install-SetupPack([string]$Root, [string]$Ws, $OnStatus = $null) {
    $res = @{ Ok = $false; Message = ''; Got = 0 }
    $say = { param($t) if ($null -ne $OnStatus) { try { & $OnStatus $t } catch { } } }
    try {
        $cache = Join-Path $Ws 'Cache\setup-pack'
        $pack = Join-Path $Ws 'SetupPack'
        foreach ($d in @($cache, $pack)) { if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null } }
        & $say 'checking the setup pack'
        $pj = Join-Path $cache 'pack.json'
        Save-SpFile ($script:SpPackUrl + '?t=' + [DateTime]::UtcNow.Ticks) $pj
        $P = [System.IO.File]::ReadAllText($pj) | ConvertFrom-Json
        $have = Read-SpInstalled $Ws
        $todo = @($P.assets | Where-Object { [string]$have[[string]$_.name] -ne [string]$_.sha256 })
        $total = [long]0; foreach ($a in $todo) { $total += [long]$a.size }
        $doneBytes = [long]0; $i = 0
        foreach ($a in $todo) {
            $i++
            $name = [string]$a.name
            $part = Join-Path $cache ($name + '.part')
            $base = $doneBytes
            $script:spLastMb = -1
            $mb = { param($g) $m = [math]::Floor(($base + $g) / 2MB); if ($m -ne $script:spLastMb) { $script:spLastMb = $m; & $say ('downloading the setup pack: {0} of {1} MB ({2} of {3})' -f [math]::Round(($base + $g) / 1MB), [math]::Round($total / 1MB), $i, $todo.Count) } }
            $ok = $false
            for ($try = 1; $try -le 3 -and -not $ok; $try++) {
                try {
                    Save-SpFile ($script:SpFileUrl + [Uri]::EscapeDataString($name)) $part $mb
                    if ((Get-Item -LiteralPath $part).Length -eq [long]$a.size -and (Get-SpSha $part) -eq [string]$a.sha256) { $ok = $true }
                } catch { }
            }
            if (-not $ok) { throw ('could not download ' + $name + ' (checked 3 times)') }
            $doneBytes += [long]$a.size
            & $say ('unpacking ' + $name)
            switch ([string]$a.kind) {
                'art'    {
                    $d = Join-Path $pack ('art\' + [string]$a.shelf)
                    [void](Expand-SpZip $part $d)
                }
                'info'   {
                    [void](Expand-SpZip $part (Join-Path $pack 'info-new'))
                    $old = Join-Path $pack 'info'
                    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
                    Rename-Item -LiteralPath (Join-Path $pack 'info-new') -NewName 'info'
                    # the browser-game shortcuts, on the Windows shelf if they are not there yet
                    $ws2 = Join-Path $pack 'info\windows'
                    if (Test-Path -LiteralPath $ws2) {
                        $shelf = Join-Path $Root 'roms\windows'
                        if (-not (Test-Path -LiteralPath $shelf)) { New-Item -ItemType Directory -Path $shelf -Force | Out-Null }
                        foreach ($f in @(Get-ChildItem -LiteralPath $ws2 -File)) {
                            $to = Join-Path $shelf $f.Name
                            if (-not (Test-Path -LiteralPath $to)) { Copy-Item -LiteralPath $f.FullName -Destination $to }
                        }
                    }
                }
                'theme'  { [void](Expand-SpZip $part (Join-Path $pack 'theme') -NewTime) }
                'splash' { [void](Expand-SpZip $part (Join-Path $Root 'emulationstation\.emulationstation\video') -OnlyMissing) }
            }
            Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
            $have[$name] = [string]$a.sha256
            Write-SpInstalled $Ws $have
            $res.Got++
        }
        if (-not $have.ContainsKey('splash-settings') -and $null -ne $P.splash) {
            Set-SpSplash $Root $P.splash
            $have['splash-settings'] = [string]$P.version
            Write-SpInstalled $Ws $have
        }
        $res.Ok = $true
        $res.Message = $(if ($res.Got -gt 0) { ('setup pack {0}: {1} file(s) downloaded' -f $P.version, $res.Got) } else { ('setup pack {0}: up to date' -f $P.version) })
    }
    catch { $res.Message = ('setup pack: ' + $_.Exception.Message) }
    return $res
}

function Set-SpField($Xml, $Node, [string]$Tag, [string]$Value) {
    $n = $Node.SelectSingleNode($Tag)
    if ($null -eq $n) { $n = $Xml.CreateElement($Tag); [void]$Node.AppendChild($n) }
    $n.InnerText = $Value
}

# Puts his game info and pictures on every one of his games this drive has
# that has not had them yet. Returns @{ Message; Games }.
function Sync-SetupPack([string]$Root, [string]$Ws) {
    $res = @{ Message = ''; Games = 0 }
    $pack = Join-Path $Ws 'SetupPack'
    $infoDir = Join-Path $pack 'info'
    # an empty RetroBat collection file for every collection the wizard fills (Browser Games)
    try {
        $ci = Join-Path $Ws 'Settings\collections.ini'
        $colDir = Join-Path $Root 'emulationstation\.emulationstation\collections'
        if ((Test-Path -LiteralPath $ci) -and (Test-Path -LiteralPath (Split-Path $colDir -Parent))) {
            foreach ($l in [System.IO.File]::ReadAllLines($ci)) {
                if ($l.Trim() -match '^\[(.+)\]$') {
                    if (-not (Test-Path -LiteralPath $colDir)) { New-Item -ItemType Directory -Path $colDir -Force | Out-Null }
                    $cf = Join-Path $colDir ('custom-' + $Matches[1].Trim() + '.cfg')
                    if (-not (Test-Path -LiteralPath $cf)) { [System.IO.File]::WriteAllText($cf, '', (Get-SpUtf8)) }
                }
            }
        }
    } catch { }
    if (-not (Test-Path -LiteralPath $infoDir)) { $res.Message = 'no setup pack here'; return $res }
    $recF = Join-Path $Ws 'Settings\setup-pack-applied.txt'
    $rec = @{}
    if (Test-Path -LiteralPath $recF) { foreach ($l in [System.IO.File]::ReadAllLines($recF)) { if ($l -ne '' -and -not $l.StartsWith(';')) { $rec[$l] = $true } } }
    $newRec = 0; $pics = 0
    foreach ($ix in @(Get-ChildItem -LiteralPath $infoDir -Filter '*.xml' -File)) {
        $sh = $ix.BaseName
        $shelf = Join-Path $Root ('roms\' + $sh)
        if (-not (Test-Path -LiteralPath $shelf)) { continue }
        try {
            $px = New-Object System.Xml.XmlDocument; $px.Load($ix.FullName)
            $gl = Join-Path $shelf 'gamelist.xml'
            $gx = New-Object System.Xml.XmlDocument
            if (Test-Path -LiteralPath $gl) { $gx.Load($gl) } else { $gx.LoadXml('<?xml version="1.0"?><gameList />') }
            $byPath = @{}
            foreach ($g in @($gx.SelectNodes('/gameList/game'))) { $pn = $g.SelectSingleNode('path'); if ($null -ne $pn) { $byPath[([string]$pn.InnerText).Trim().ToLowerInvariant()] = $g } }
            $changed = $false
            foreach ($pg in @($px.SelectNodes('/gameList/game'))) {
                $path = ([string]$pg.SelectSingleNode('path').InnerText).Trim()
                $key = ($sh + '|' + $path).ToLowerInvariant()
                if ($rec.ContainsKey($key)) { continue }
                $rel = $path; if ($rel.StartsWith('./')) { $rel = $rel.Substring(2) }
                if ($rel -eq '' -or $rel.Contains('..')) { continue }
                if (-not (Test-Path -LiteralPath (Join-Path $shelf ($rel.Replace('/', '\'))))) { continue }   # not on this drive (yet)
                $node = $byPath[$path.ToLowerInvariant()]
                if ($null -eq $node) {
                    $node = $gx.CreateElement('game'); [void]$gx.DocumentElement.AppendChild($node)
                    Set-SpField $gx $node 'path' $path
                }
                foreach ($c in @($pg.ChildNodes)) {
                    if ($c.NodeType -ne 'Element' -or $c.Name -eq 'path') { continue }
                    $v = [string]$c.InnerText
                    if ($script:SpArtFields -contains $c.Name) {
                        $ar = $v; if ($ar.StartsWith('./')) { $ar = $ar.Substring(2) }
                        if ($ar -eq '' -or $ar.Contains('..')) { continue }
                        $src = Join-Path $pack ('art\' + $sh + '\' + $ar.Replace('/', '\'))
                        $dst = Join-Path $shelf ($ar.Replace('/', '\'))
                        if (Test-Path -LiteralPath $src) {
                            $dd = Split-Path $dst -Parent
                            if (-not (Test-Path -LiteralPath $dd)) { New-Item -ItemType Directory -Path $dd -Force | Out-Null }
                            if (-not (Test-Path -LiteralPath $dst) -or (Get-Item -LiteralPath $dst).Length -ne (Get-Item -LiteralPath $src).Length) { Copy-Item -LiteralPath $src -Destination $dst -Force; $pics++ }
                        }
                        if (-not (Test-Path -LiteralPath $dst)) { continue }   # never point at a picture that is not here
                    }
                    Set-SpField $gx $node $c.Name $v
                }
                $rec[$key] = $true; $newRec++; $changed = $true
            }
            if ($changed) {
                if (Test-Path -LiteralPath $gl) {
                    $b = Join-Path $Ws ('Backups\Archive\' + $sh + '-gamelist_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '_setuppack')
                    New-Item -ItemType Directory -Path $b -Force | Out-Null
                    Copy-Item -LiteralPath $gl -Destination (Join-Path $b 'gamelist.xml') -Force
                }
                $set = New-Object System.Xml.XmlWriterSettings
                $set.Indent = $true; $set.IndentChars = "`t"; $set.Encoding = (Get-SpUtf8)
                $w = [System.Xml.XmlWriter]::Create($gl, $set)
                try { $gx.Save($w) } finally { $w.Close() }
            }
        }
        catch { $res.Message = ('setup pack: ' + $sh + ' skipped: ' + $_.Exception.Message) }
    }
    if ($newRec -gt 0) {
        try {
            $lines = @('; Games that got Steven''s info and pictures from the Setup Pack (SetupPack.ps1). Each is done once.') + @($rec.Keys | Sort-Object)
            [System.IO.File]::WriteAllLines($recF, [string[]]$lines)
        } catch { }
    }
    $res.Games = $newRec
    if ($res.Message -eq '') { $res.Message = ('setup pack: {0} game(s) got info and pictures, {1} picture(s) copied' -f $newRec, $pics) }
    return $res
}
