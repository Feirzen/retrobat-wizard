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

# ---------------------------------------------------------------------------
#  REPO KEY (3.6, 2026-12-10)
#  Gets the wizard ready for its GitHub repo to go private. When this setup
#  has a friends key, downloads from Feirzen/retrobat-wizard (and only from
#  it) carry the key. With no key, or when GitHub turns the key down, the
#  download is tried the old way, so nothing changes while the repo is public.
#  The key is never logged and never sent to any other address.
# ---------------------------------------------------------------------------
$script:SpKeyPrefixes = @('https://raw.githubusercontent.com/Feirzen/retrobat-wizard/', 'https://github.com/Feirzen/retrobat-wizard/releases/download/')
$script:SpKeyOverride = $null   # tests only: the key to use instead of reading the drive

function Get-SpRepoKey([string]$Ws) {
    if ($null -ne $script:SpKeyOverride) { return [string]$script:SpKeyOverride }
    if ([string]::IsNullOrEmpty($Ws)) { return '' }
    foreach ($rel in @(@('People', 'social', 'social-token.txt'), @('social', 'social-token.txt'))) {
        $p = $Ws
        foreach ($seg in $rel) { $p = [System.IO.Path]::Combine($p, $seg) }
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $t = ''
        try { $t = ([System.IO.File]::ReadAllText($p)).Trim() } catch { continue }
        if ($t.StartsWith('rb1:')) {
            try {
                $rev = [System.Text.Encoding]::ASCII.GetString([Convert]::FromBase64String($t.Substring(4)))
                $arr = $rev.ToCharArray(); [array]::Reverse($arr); $t = -join $arr
            } catch { continue }
        }
        if ($t -match '^(github_pat_|ghp_)[A-Za-z0-9_]+$') { return $t }
    }
    return ''
}

# True only for addresses in the wizard's own repo.
function Test-SpKeyUrl([string]$Url) {
    if ([string]::IsNullOrEmpty($Url)) { return $false }
    foreach ($pre in $script:SpKeyPrefixes) {
        if ($Url.StartsWith($pre, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# The HTTP status of a failed web call (0 when there was no answer at all).
function Get-SpHttpCode($Err) {
    try {
        $ex = $Err
        if ($ex -is [System.Management.Automation.ErrorRecord]) { $ex = $ex.Exception }
        while ($null -ne $ex) {
            if ($ex -is [System.Net.WebException] -and $null -ne $ex.Response) { return [int]$ex.Response.StatusCode }
            if ($null -ne $ex.PSObject.Properties['Response'] -and $null -ne $ex.Response -and $null -ne $ex.Response.StatusCode) { return [int]$ex.Response.StatusCode }
            $ex = $ex.InnerException
        }
    } catch { }
    return 0
}

function Get-SpUtf8 { return (New-Object System.Text.UTF8Encoding($false)) }

# 3.6: $Ws lets it find the friends key. Files from the wizard's own repo go
# with the key (release files through GitHub's API, since a private repo's
# download links don't take a key); if that fails, the plain link as before.
function Save-SpFile([string]$Url, [string]$OutFile, $OnBytes = $null, [string]$Ws = '') {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    $key = $(if (Test-SpKeyUrl $Url) { Get-SpRepoKey $Ws } else { '' })
    if ($key -ne '') {
        try {
            if ($Url -match '^https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/([^/?#]+)') {
                $name = [Uri]::UnescapeDataString($Matches[3])
                $h = @{ Authorization = "Bearer $key"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
                $rel = Invoke-WebRequest -Uri ('https://api.github.com/repos/{0}/releases/tags/{1}' -f $Matches[1], $Matches[2]) -Headers $h -UseBasicParsing -TimeoutSec 60 -ErrorAction Stop
                $c = $rel.Content
                if ($c -is [byte[]]) { $c = [System.Text.Encoding]::UTF8.GetString($c) }
                $asset = @((([string]$c) | ConvertFrom-Json).assets | Where-Object { $null -ne $_ -and [string]$_.name -eq $name })
                if ($asset.Count -eq 0) { throw 'not on the release' }
                $h.Accept = 'application/octet-stream'
                Save-SpStream ([string]$asset[0].url) $OutFile $OnBytes $h
            }
            else { Save-SpStream $Url $OutFile $OnBytes @{ Authorization = ('token ' + $key) } }
            return
        }
        catch { try { if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force } } catch { } }
    }
    Save-SpStream $Url $OutFile $OnBytes $null
}

function Save-SpStream([string]$Url, [string]$OutFile, $OnBytes = $null, $Headers = $null) {
    $req = [System.Net.HttpWebRequest]::Create($Url)
    $req.UserAgent = 'RetroBat-Wizard'; $req.AllowAutoRedirect = $true
    $req.Timeout = 60000; $req.ReadWriteTimeout = 120000
    if ($null -ne $Headers) {
        foreach ($k in @($Headers.Keys)) {
            if ([string]$k -eq 'Accept') { $req.Accept = [string]$Headers[$k] }
            else { $req.Headers[[string]$k] = [string]$Headers[$k] }
        }
    }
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
    [void][System.IO.Directory]::CreateDirectory((Join-Path $Ws 'Settings'))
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
            if (-not (Test-Path -LiteralPath $dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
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
    if (-not (Test-Path -LiteralPath $ini) -or $null -eq $Splash) { return $false }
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
    if ($end -lt 0) { return $false }   # no [SplashScreen] section: leave this RetroBat as it is
    foreach ($k in $want.Keys) { if (-not $done.ContainsKey($k)) { $lines.Insert($end, ($k + '=' + $want[$k])); $end++ } }
    [System.IO.File]::WriteAllLines($ini, [string[]]$lines)
    return $true
}

# Downloads and unpacks what is new. $OnStatus gets a line of text to show.
# Returns @{ Ok; Message; Got }.
function Install-SetupPack([string]$Root, [string]$Ws, $OnStatus = $null) {
    $res = @{ Ok = $false; Message = ''; Got = 0 }
    $say = { param($t) if ($null -ne $OnStatus) { try { & $OnStatus $t } catch { } } }
    try {
        $cache = Join-Path $Ws 'Cache\setup-pack'
        $pack = Join-Path $Ws 'SetupPack'
        foreach ($d in @($cache, $pack)) { if (-not (Test-Path -LiteralPath $d)) { [void][System.IO.Directory]::CreateDirectory($d) } }
        & $say 'checking the setup pack'
        $pj = Join-Path $cache 'pack.json'
        Save-SpFile ($script:SpPackUrl + '?t=' + [DateTime]::UtcNow.Ticks) $pj $null $Ws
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
                    Save-SpFile ($script:SpFileUrl + [Uri]::EscapeDataString($name)) $part $mb $Ws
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
                    $new = Join-Path $pack 'info-new'; $old = Join-Path $pack 'info'; $gone = Join-Path $pack 'info-old'
                    foreach ($x in @($new, $gone)) { if (Test-Path -LiteralPath $x) { [System.IO.Directory]::Delete($x, $true) } }
                    [void](Expand-SpZip $part $new)
                    # swap: the old one aside, the new one in, then the old one away
                    if (Test-Path -LiteralPath $old) { [System.IO.Directory]::Move($old, $gone) }
                    [System.IO.Directory]::Move($new, $old)
                    if (Test-Path -LiteralPath $gone) { [System.IO.Directory]::Delete($gone, $true) }
                    # the browser-game shortcuts, on the Windows shelf if they are not there yet
                    $ws2 = Join-Path $pack 'info\windows'
                    if (Test-Path -LiteralPath $ws2) {
                        $shelf = Join-Path $Root 'roms\windows'
                        if (-not (Test-Path -LiteralPath $shelf)) { [void][System.IO.Directory]::CreateDirectory($shelf) }
                        foreach ($f in @(Get-ChildItem -LiteralPath $ws2 -File)) {
                            $to = Join-Path $shelf $f.Name
                            if (-not (Test-Path -LiteralPath $to)) { [System.IO.File]::Copy($f.FullName, $to, $false) }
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
            if (Set-SpSplash $Root $P.splash) { $have['splash-settings'] = [string]$P.version }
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
    try {
        $pack = Join-Path $Ws 'SetupPack'
        $infoDir = Join-Path $pack 'info\info'    # info.zip holds info\<shelf>.xml and windows\*
        # an empty RetroBat collection file for every collection the wizard fills (Browser Games)
        try {
            $ci = Join-Path $Ws 'Settings\collections.ini'
            $colDir = Join-Path $Root 'emulationstation\.emulationstation\collections'
            if ((Test-Path -LiteralPath $ci) -and (Test-Path -LiteralPath (Join-Path $Root 'emulationstation'))) {
                foreach ($l in [System.IO.File]::ReadAllLines($ci)) {
                    if ($l.Trim() -match '^\[(.+)\]$') {
                        [void][System.IO.Directory]::CreateDirectory($colDir)
                        $cf = Join-Path $colDir ('custom-' + $Matches[1].Trim() + '.cfg')
                        if (-not (Test-Path -LiteralPath $cf)) { [System.IO.File]::WriteAllText($cf, '', (Get-SpUtf8)) }
                    }
                }
            }
        } catch { }
        if (-not (Test-Path -LiteralPath $infoDir)) { $res.Message = ''; return $res }   # no pack on this drive (Steven's own)
        $recF = Join-Path $Ws 'Settings\setup-pack-applied.txt'
        $rec = @{}
        try { if (Test-Path -LiteralPath $recF) { foreach ($l in [System.IO.File]::ReadAllLines($recF)) { if ($l -ne '' -and -not $l.StartsWith(';')) { $rec[$l] = $true } } } } catch { }
        $norm = { param($p) (([string]$p).Trim() -replace '\\', '/' -replace '^\./', '').ToLowerInvariant() }
        $newRec = 0; $pics = 0; $fails = @()
        foreach ($ix in @(Get-ChildItem -LiteralPath $infoDir -File | Where-Object { $_.Extension -eq '.xml' })) {
            $sh = $ix.BaseName
            $shelf = Join-Path $Root ('roms\' + $sh)
            if (-not (Test-Path -LiteralPath $shelf)) { continue }
            try {
                $px = New-Object System.Xml.XmlDocument
                $fs = [System.IO.File]::OpenRead($ix.FullName); try { $px.Load($fs) } finally { $fs.Close() }
                # only the games that are on this drive and not done yet
                $todo = New-Object System.Collections.ArrayList
                foreach ($pg in @($px.SelectNodes('/gameList/game'))) {
                    $pn = $pg.SelectSingleNode('path'); if ($null -eq $pn) { continue }
                    $path = ([string]$pn.InnerText).Trim()
                    $key = ($sh + '|' + $path).ToLowerInvariant()
                    if ($rec.ContainsKey($key)) { continue }
                    $rel = (& $norm $path)
                    if ($rel -eq '' -or ($rel -split '/') -contains '..') { continue }
                    if (-not (Test-Path -LiteralPath (Join-Path $shelf ($path.Trim() -replace '^\./', '' -replace '/', '\')))) { continue }
                    [void]$todo.Add(@{ Node = $pg; Path = $path; Key = $key; Rel = $rel })
                }
                if ($todo.Count -eq 0) { continue }
                $gl = Join-Path $shelf 'gamelist.xml'
                $gx = New-Object System.Xml.XmlDocument
                if (Test-Path -LiteralPath $gl) { $fs = [System.IO.File]::OpenRead($gl); try { $gx.Load($fs) } finally { $fs.Close() } }
                else { $gx.LoadXml('<?xml version="1.0"?><gameList />') }
                if ($null -eq $gx.DocumentElement -or $gx.DocumentElement.Name -ne 'gameList') { throw 'its gamelist.xml is not a RetroBat game list' }
                $byPath = @{}
                foreach ($g in @($gx.SelectNodes('/gameList/game'))) { $pn = $g.SelectSingleNode('path'); if ($null -ne $pn) { $byPath[(& $norm $pn.InnerText)] = $g } }
                $done = New-Object System.Collections.ArrayList
                foreach ($t in $todo) {
                    try {
                        $node = $byPath[$t.Rel]
                        if ($null -eq $node) {
                            $node = $gx.CreateElement('game'); [void]$gx.DocumentElement.AppendChild($node)
                            Set-SpField $gx $node 'path' $t.Path
                            $byPath[$t.Rel] = $node
                        }
                        foreach ($c in @($t.Node.ChildNodes)) {
                            if ($c.NodeType -ne 'Element' -or $c.Name -eq 'path') { continue }
                            $v = [string]$c.InnerText
                            if ($v.Trim() -eq '') { continue }
                            if ($script:SpArtFields -contains $c.Name) {
                                $ar = ($v.Trim() -replace '^\./', '' -replace '/', '\')
                                if ($ar -eq '' -or ($ar -split '\\') -contains '..') { continue }
                                $src = Join-Path $pack ('art\' + $sh + '\' + $ar)
                                $dst = Join-Path $shelf $ar
                                if (Test-Path -LiteralPath $src) {
                                    [void][System.IO.Directory]::CreateDirectory((Split-Path $dst -Parent))
                                    if (-not (Test-Path -LiteralPath $dst) -or (Get-Item -LiteralPath $dst).Length -ne (Get-Item -LiteralPath $src).Length) { [System.IO.File]::Copy($src, $dst, $true); $pics++ }
                                }
                                if (-not (Test-Path -LiteralPath $dst)) { continue }   # never point at a picture that is not here
                            }
                            Set-SpField $gx $node $c.Name $v
                        }
                        [void]$done.Add($t.Key)
                    }
                    catch { $fails += ($sh + ': one game skipped: ' + $_.Exception.Message) }
                }
                if ($done.Count -gt 0) {
                    if (Test-Path -LiteralPath $gl) {
                        $b = Join-Path $Ws ('Backups\Archive\' + $sh + '-gamelist_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '_setuppack')
                        [void][System.IO.Directory]::CreateDirectory($b)
                        [System.IO.File]::Copy($gl, (Join-Path $b 'gamelist.xml'), $true)
                    }
                    # written to a new file first, then swapped in, so a failure never leaves half a game list
                    $tmp = $gl + '.setuppack-tmp'
                    $set = New-Object System.Xml.XmlWriterSettings
                    $set.Indent = $true; $set.IndentChars = "`t"; $set.Encoding = (Get-SpUtf8)
                    $w = [System.Xml.XmlWriter]::Create($tmp, $set)
                    try { $gx.Save($w) } finally { $w.Close() }
                    [System.IO.File]::Copy($tmp, $gl, $true)
                    [System.IO.File]::Delete($tmp)
                    # only now are these games done
                    foreach ($k in $done) { $rec[$k] = $true }
                    $newRec += $done.Count
                }
            }
            catch { $fails += ($sh + ' skipped: ' + $_.Exception.Message) }
        }
        if ($newRec -gt 0) {
            try {
                $lines = @('; Games that got Steven''s info and pictures from the Setup Pack (SetupPack.ps1). Each is done once.') + @($rec.Keys | Sort-Object)
                [System.IO.File]::WriteAllLines($recF, [string[]]$lines)
            } catch { $fails += ('record: ' + $_.Exception.Message) }
        }
        $res.Games = $newRec
        $res.Message = ('setup pack: {0} game(s) got info and pictures, {1} picture(s) copied' -f $newRec, $pics)
        if ($fails.Count -gt 0) { $res.Message += ('; ' + ($fails -join '; ')) }
    }
    catch { $res.Message = ('setup pack: ' + $_.Exception.Message) }
    return $res
}
