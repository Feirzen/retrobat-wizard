<#
    FlashpointImport.ps1 - brings games downloaded in Flashpoint onto the
    Flash shelf, with their names, descriptions and pictures.

    FUNCTIONS ONLY. Dot-source it after FlashArtwork.ps1 (it borrows
    Read-FlashGames, Find-FaPicture, Get-FaPictureExt and Update-FaGameList).
    Used by Buttons\Get Games From Flashpoint.bat through
    Show-FlashpointImport.ps1.

    WHY (Steven, 2026-12-05). He collects old Flash games with Flashpoint
    Infinity. A Flashpoint download is a "data pack" zip in
    <Flashpoint>\Data\Games, named <game id>-<number>.zip, that often holds
    several copies of the game taken from different websites plus leftover
    ad files. RetroBat needs ONE plain .swf in roms\flash. Flashpoint's
    database says which copy it really launches, and it also has the game's
    title, developer, year, genre tags and description, plus a title logo and
    a screenshot for every game. This copies all of that across.

    HOW IT FINDS THE RIGHT FILE. The database row for the download
    (game_data, path = the zip's name) has the launch address, e.g.
    http://uploads.ungrounded.net/503000/503275_rr1202c.swf. Inside the zip
    that file is content/uploads.ungrounded.net/503000/503275_rr1202c.swf.
    Checked against every download on Steven's PC on 2026-12-05 (six games,
    all found).

    READING THE DATABASE WITHOUT INSTALLING ANYTHING. Flashpoint keeps its
    list in an SQLite file. Windows 10 and 11 ship their own copy of SQLite
    (System32\winsqlite3.dll), so it is called directly. Opened read only;
    if that fails (Flashpoint busy), a copy in %TEMP% is read and deleted.

    WHAT LANDS WHERE (the same names Get Flash Artwork uses):
        roms\flash\<Title>.swf
        roms\flash\images\<Title>-image.*     Flashpoint's screenshot
        roms\flash\images\<Title>-thumb.*     the same screenshot (box art
                                              slot; Flash games had no box)
        roms\flash\images\<Title>-marquee.png Flashpoint's title logo, always PNG
        _Wizard\Settings\flash-games.ini      a section for the game, with
                                              "flashpoint = <id>" so it is
                                              never imported twice
        roms\flash\gamelist.xml               written by Update-FaGameList
                                              (backed up first)

    Pictures come full size from Flashpoint's picture server first (the
    launcher may have saved small, shrunk copies), then from the copies on
    this PC. Nothing is ever deleted or overwritten: a game already on the
    shelf (the very same file, or the same name spelled a bit
    differently) is skipped and reported. No function throws.

    ASCII ONLY, Windows PowerShell 5.1.
#>

$script:FpSkipTags = @('Officially Licensed', 'Auto-zipped', 'Side View', 'Top-Down', 'Mouse-only',
    'Keyboard-only', 'Cartoon', 'Achievements', 'Stick', 'Primate', 'Box2D', 'Upgrade')

# --- SQLite through Windows' own copy -----------------------------------------
function Initialize-FpSqlite {
    if ($null -ne ('RbFp.Sql' -as [type])) { return $true }
    $src = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
namespace RbFp {
public static class Sql {
    const string L = "winsqlite3.dll";
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_open_v2(byte[] f, out IntPtr db, int flags, IntPtr vfs);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_close_v2(IntPtr db);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_busy_timeout(IntPtr db, int ms);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_prepare_v2(IntPtr db, byte[] sql, int n, out IntPtr st, IntPtr tail);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_bind_text(IntPtr st, int i, byte[] v, int n, IntPtr d);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_step(IntPtr st);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_column_count(IntPtr st);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern IntPtr sqlite3_column_text(IntPtr st, int i);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_column_bytes(IntPtr st, int i);
    [DllImport(L, CallingConvention = CallingConvention.StdCall)] static extern int sqlite3_finalize(IntPtr st);
    static byte[] Z(string s) { return Encoding.UTF8.GetBytes(s + "\0"); }
    // 1 = read only, 2 = read and write. Zero when it cannot be opened.
    public static IntPtr Open(string path, bool readOnly) {
        IntPtr db;
        int rc = sqlite3_open_v2(Z(path), out db, readOnly ? 1 : 2, IntPtr.Zero);
        if (rc != 0) { if (db != IntPtr.Zero) sqlite3_close_v2(db); return IntPtr.Zero; }
        sqlite3_busy_timeout(db, 5000);
        return db;
    }
    public static void Close(IntPtr db) { if (db != IntPtr.Zero) sqlite3_close_v2(db); }
    // Every column as text. Null when the query fails.
    public static List<string[]> Query(IntPtr db, string sql, string[] args) {
        var rows = new List<string[]>();
        IntPtr st;
        if (sqlite3_prepare_v2(db, Z(sql), -1, out st, IntPtr.Zero) != 0) return null;
        try {
            for (int i = 0; i < args.Length; i++) {
                byte[] b = Encoding.UTF8.GetBytes(args[i] ?? "");
                sqlite3_bind_text(st, i + 1, b, b.Length, new IntPtr(-1));
            }
            int n = sqlite3_column_count(st);
            while (true) {
                int rc = sqlite3_step(st);
                if (rc == 101) break;
                if (rc != 100) return null;
                var r = new string[n];
                for (int c = 0; c < n; c++) {
                    IntPtr p = sqlite3_column_text(st, c);
                    int len = sqlite3_column_bytes(st, c);
                    if (p == IntPtr.Zero || len <= 0) { r[c] = ""; continue; }
                    byte[] buf = new byte[len];
                    Marshal.Copy(p, buf, 0, len);
                    r[c] = Encoding.UTF8.GetString(buf);
                }
                rows.Add(r);
            }
        }
        finally { sqlite3_finalize(st); }
        return rows;
    }
}
}
'@
    try { Add-Type -TypeDefinition $src -Language CSharp -ErrorAction Stop; return $true } catch { return $false }
}

# Opens Flashpoint's database. Returns @{ Db; Temp } (Temp = a folder to
# delete afterwards, or ''), or $null.
function Open-FpDatabase([string]$FpRoot) {
    if (-not (Initialize-FpSqlite)) { return $null }
    $file = Join-Path $FpRoot 'Data\flashpoint.sqlite'
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    $test = 'select count(*) from game'
    try {
        $db = [RbFp.Sql]::Open($file, $true)
        if ($db -ne [IntPtr]::Zero) {
            $r = [RbFp.Sql]::Query($db, $test, [string[]]@())
            if ($null -ne $r) { return @{ Db = $db; Temp = '' } }
            [RbFp.Sql]::Close($db)
        }
    } catch { }
    # Flashpoint is busy with it: read a copy instead.
    try {
        $tmp = Join-Path $env:TEMP ('rb-flashpoint-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -ItemType Directory -Path $tmp -Force | Out-Null
        foreach ($ext in @('', '-wal', '-shm')) {
            $p = $file + $ext
            if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination (Join-Path $tmp ('flashpoint.sqlite' + $ext)) -Force }
        }
        $db = [RbFp.Sql]::Open((Join-Path $tmp 'flashpoint.sqlite'), $false)
        if ($db -ne [IntPtr]::Zero -and $null -ne [RbFp.Sql]::Query($db, $test, [string[]]@())) { return @{ Db = $db; Temp = $tmp } }
        [RbFp.Sql]::Close($db)
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    } catch { }
    return $null
}

function Close-FpDatabase($H) {
    if ($null -eq $H) { return }
    try { [RbFp.Sql]::Close($H.Db) } catch { }
    if ([string]$H.Temp -ne '') { Remove-Item -LiteralPath $H.Temp -Recurse -Force -ErrorAction SilentlyContinue }
}

# --- finding Flashpoint on this computer ----------------------------------------
function Test-FpRoot([string]$Dir) {
    if ([string]::IsNullOrWhiteSpace($Dir)) { return $false }
    return (Test-Path -LiteralPath (Join-Path $Dir 'Data\flashpoint.sqlite'))
}

# The remembered folder if it is still there, else a search of the usual
# places (Downloads, Desktop, Documents, the home folder, and the top of
# every drive), newest first. '' when nothing is found.
function Find-FpRoot([string]$Remembered) {
    if (Test-FpRoot $Remembered) { return $Remembered }
    $bases = New-Object System.Collections.ArrayList
    foreach ($b in @('Downloads', 'Desktop', 'Documents', '')) {
        [void]$bases.Add((Join-Path $env:USERPROFILE $b))
    }
    try { foreach ($d in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) { [void]$bases.Add($d.Root) } } catch { }
    $hits = New-Object System.Collections.ArrayList
    foreach ($b in $bases) {
        if (-not (Test-Path -LiteralPath $b)) { continue }
        if (Test-FpRoot $b) { [void]$hits.Add($b) }
        try {
            foreach ($sub in @(Get-ChildItem -LiteralPath $b -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '*Flashpoint*' })) {
                if (Test-FpRoot $sub.FullName) { [void]$hits.Add($sub.FullName) }
            }
        } catch { }
    }
    if ($hits.Count -eq 0) { return '' }
    $best = $hits | Sort-Object { (Get-Item -LiteralPath (Join-Path $_ 'Data\flashpoint.sqlite')).LastWriteTime } -Descending | Select-Object -First 1
    return [string]$best
}

# Flashpoint's picture server, from its own settings, with the usual one as
# the fallback.
function Get-FpImageBase([string]$FpRoot) {
    $base = 'https://infinity.flashpointarchive.org/images/'
    try {
        $j = Get-Content -LiteralPath (Join-Path $FpRoot 'preferences.json') -Raw -ErrorAction Stop | ConvertFrom-Json
        $u = [string]$j.onDemandBaseUrl
        if ($u -match '^https://[^\s"]+$') { $base = $u }
    } catch { }
    if (-not $base.EndsWith('/')) { $base += '/' }
    return $base
}

# --- tidying Flashpoint's words for the menu --------------------------------------
# "The Fancy Pants Adventures: World 2" -> "The Fancy Pants Adventures - World 2.swf"
function ConvertTo-FpFileName([string]$Title) {
    $t = ([string]$Title) -replace '\s*:\s*', ' - '
    $t = $t -replace '[\\/*?"<>|]', ''
    $t = ($t -replace '\s+', ' ').Trim().TrimEnd(' ', '-', '.').Trim()
    if ($t -eq '') { $t = 'Flash game' }
    return ($t + '.swf')
}

# For spotting the same game under a slightly different name:
# "Age_of War", "The Fancy Pants Adventure World 3", "Bloons TD5".
function ConvertTo-FpMatchKey([string]$s) {
    $words = @((([string]$s).ToLower() -replace '\.swf$', '') -split '[^a-z0-9]+' | Where-Object { $_ -ne '' -and $_ -ne 'the' })
    return (($words | ForEach-Object { if ($_.Length -gt 3 -and $_.EndsWith('s')) { $_.Substring(0, $_.Length - 1) } else { $_ } }) -join '')
}

# The useful opening of Flashpoint's description: stops at the author's
# notes, update notices, credits and the like, and drops web addresses.
function Get-FpShortDesc([string]$Text) {
    $out = @()
    foreach ($line in (([string]$Text) -split "`r?`n")) {
        $t = $line.Trim()
        if ($t -eq '') { continue }
        if ($t -match '^(notes?|author''?s?\s+comments?|update|controls?|instructions?|credits?|how to play|tips?|changelog|version)\b') { break }
        if ($t -match 'https?://|www\.|bit\.ly|\.com/') { continue }
        $t = ($t -replace '^[-*~>\s]+', '').Trim()
        if ($t -ne '') { $out += $t }
    }
    $d = (($out -join ' ') -replace '\s+', ' ').Trim()
    if ($d.Length -gt 400) {
        $cut = $d.Substring(0, 400)
        $dot = $cut.LastIndexOf('. ')
        if ($dot -gt 120) { $d = $cut.Substring(0, $dot + 1) } else { $d = $cut.TrimEnd() + '...' }
    }
    return $d
}

function Get-FpGenre([string]$Tags) {
    foreach ($t in @(([string]$Tags) -split ';')) {
        $t = $t.Trim()
        if ($t -ne '' -and $script:FpSkipTags -notcontains $t) { return $t }
    }
    return ''
}

# "Brad Borne / Borne Games / DrNeroCF; Someone" -> "Brad Borne"
function Get-FpDeveloper([string]$Dev) {
    $d = ((([string]$Dev) -split ';')[0] -split ' / ')[0]
    return $d.Trim()
}

# --- what is already on the shelf ---------------------------------------------------
function Get-FpShelf([string]$FlashDir, [string]$IniPath) {
    $shelf = @{ Hashes = @{}; Keys = @{}; Ids = @{} }
    foreach ($f in @(Get-ChildItem -LiteralPath $FlashDir -Filter '*.swf' -File -ErrorAction SilentlyContinue)) {
        try { $shelf.Hashes[(Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash] = $f.Name } catch { }
        $shelf.Keys[(ConvertTo-FpMatchKey $f.BaseName)] = $f.Name
    }
    $list = Join-Path $FlashDir 'gamelist.xml'
    if (Test-Path -LiteralPath $list) {
        try {
            $x = New-Object System.Xml.XmlDocument
            $x.Load($list)
            foreach ($g in @($x.SelectNodes('/gameList/game'))) {
                $n = [string]$g.SelectSingleNode('name').InnerText
                $p = [string]$g.SelectSingleNode('path').InnerText
                if ($n -ne '') { $shelf.Keys[(ConvertTo-FpMatchKey $n)] = ($p -replace '^\./', '') }
            }
        } catch { }
    }
    # flash-games.ini sections that came from Flashpoint (flashpoint = <id>)
    if (Test-Path -LiteralPath $IniPath) {
        $cur = ''
        foreach ($line in [System.IO.File]::ReadAllLines($IniPath)) {
            $t = $line.Trim()
            if ($t -match '^\[(.+)\]$') { $cur = $Matches[1].Trim(); continue }
            if ($t -match '^flashpoint\s*=\s*([0-9a-fA-F-]{36})') { $shelf.Ids[$Matches[1].ToLower()] = $cur }
        }
    }
    return $shelf
}

# --- one download ----------------------------------------------------------------------
# The zip entry for a launch address, or $null.
function Find-FpEntry($Zip, [string]$LaunchCommand) {
    $u = ([string]$LaunchCommand).Trim()
    $u = $u -replace '^[A-Za-z]+://', ''
    $u = ($u -split '[?#]')[0]
    try { $u = [uri]::UnescapeDataString($u) } catch { }
    $want = 'content/' + $u
    $byName = @()
    $leaf = [System.IO.Path]::GetFileName($u)
    foreach ($e in $Zip.Entries) {
        if ($e.FullName -eq $want) { return $e }
        if ([string]::Equals($e.FullName, $want, [System.StringComparison]::OrdinalIgnoreCase)) { return $e }
        if ($leaf -ne '' -and [string]::Equals($e.Name, $leaf, [System.StringComparison]::OrdinalIgnoreCase)) { $byName += $e }
    }
    if (@($byName).Count -eq 1) { return $byName[0] }
    return $null
}

# Files next to the game's file (same folder or below), other than itself:
# a game that loads extra pieces may not run from a single .swf.
function Get-FpExtras($Zip, $Entry) {
    $dir = $Entry.FullName.Substring(0, $Entry.FullName.Length - $Entry.Name.Length)
    $n = 0
    foreach ($e in $Zip.Entries) {
        if ($e.FullName -eq $Entry.FullName -or $e.Name -eq '') { continue }
        if ($e.FullName.StartsWith($dir, [System.StringComparison]::OrdinalIgnoreCase)) { $n++ }
    }
    return $n
}

function Save-FpPicture([string]$Url, [string]$Local, [string]$ImagesDir, [string]$Stem, [string[]]$Suffixes) {
    $need = @($Suffixes | Where-Object { (Find-FaPicture $ImagesDir $Stem $_) -eq '' })
    if ($need.Count -eq 0) { return 'kept' }
    $tmp = Join-Path $ImagesDir ($Stem + '-flashpoint.part')
    $got = ''
    try {
        Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
        if ((Get-FaPictureExt $tmp) -ne '' -and (Get-Item -LiteralPath $tmp).Length -gt 1KB) { $got = 'full size' }
    } catch { }
    if ($got -eq '' -and $Local -ne '' -and (Test-Path -LiteralPath $Local)) {
        try { Copy-Item -LiteralPath $Local -Destination $tmp -Force; if ((Get-FaPictureExt $tmp) -ne '') { $got = 'from this PC' } } catch { }
    }
    if ($got -eq '') { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; return 'none' }
    $ext = Get-FaPictureExt $tmp
    foreach ($suf in $need) {
        try {
            # (2026-12-05) logos always as PNG: Flashpoint's are often JPEG, and the
            # background remover (LogoBackground.ps1) and the outline only work on PNG
            if ($suf -eq '-marquee' -and $ext -ne '.png') {
                Add-Type -AssemblyName System.Drawing
                $bytes = [System.IO.File]::ReadAllBytes($tmp)
                $ms = New-Object System.IO.MemoryStream(, $bytes)
                $img = [System.Drawing.Image]::FromStream($ms)
                try { $img.Save((Join-Path $ImagesDir ($Stem + $suf + '.png')), [System.Drawing.Imaging.ImageFormat]::Png) } finally { $img.Dispose(); $ms.Dispose() }
            }
            else { Copy-Item -LiteralPath $tmp -Destination (Join-Path $ImagesDir ($Stem + $suf + $ext)) -Force }
        } catch { }
    }
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    return $got
}

# Adds one game's section to flash-games.ini (never touches the others).
function Add-FpIniSection([string]$IniPath, $G, [string]$Id) {
    $lines = @('', ('[' + $G.File + ']'), ('name      = ' + $G.Name), ('players   = ' + $G.Players))
    if ($G.Genre -ne '') { $lines += ('genre     = ' + $G.Genre) }
    if ($G.Developer -ne '') { $lines += ('developer = ' + $G.Developer) }
    if ($G.Year -ne '') { $lines += ('year      = ' + $G.Year) }
    if ($G.Desc -ne '') { $lines += ('desc      = ' + $G.Desc) }
    $lines += ('flashpoint = ' + $Id + '    ; added by Get Games From Flashpoint, ' + (Get-Date -Format 'yyyy-MM-dd'))
    try {
        [System.IO.File]::AppendAllText($IniPath, (($lines -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
        return $true
    } catch { return $false }
}

# (2026-12-05) logos from the first run were saved as JPEG. They become PNG
# (the background remover and the outline only work on PNG), the JPEG goes to
# Backups\Archive\flashpoint-jpg-logos, and the game list is pointed at the PNG.
# Returns the games whose logo changed, for Update-FaGameList.
function Convert-FpOldLogos([string]$Root, [string]$ImgDir, [string]$IniPath) {
    $done = @()
    if (-not (Test-Path -LiteralPath $IniPath)) { return $done }
    $cur = ''; $files = @()
    foreach ($line in [System.IO.File]::ReadAllLines($IniPath)) {
        $t = $line.Trim()
        if ($t -match '^\[(.+)\]$') { $cur = $Matches[1].Trim(); continue }
        if ($t -match '^flashpoint\s*=' -and $cur -ne '') { $files += $cur }
    }
    foreach ($file in $files) {
        $stem = [System.IO.Path]::GetFileNameWithoutExtension($file)
        $jpg = Join-Path $ImgDir ($stem + '-marquee.jpg')
        $png = Join-Path $ImgDir ($stem + '-marquee.png')
        if (-not (Test-Path -LiteralPath $jpg) -or (Test-Path -LiteralPath $png)) { continue }
        try {
            Add-Type -AssemblyName System.Drawing
            $ms = New-Object System.IO.MemoryStream(, [System.IO.File]::ReadAllBytes($jpg))
            $img = [System.Drawing.Image]::FromStream($ms)
            try { $img.Save($png, [System.Drawing.Imaging.ImageFormat]::Png) } finally { $img.Dispose(); $ms.Dispose() }
            $arc = Join-Path $Root '_Wizard\Backups\Archive\flashpoint-jpg-logos'
            New-Item -ItemType Directory -Path $arc -Force | Out-Null
            Move-Item -LiteralPath $jpg -Destination (Join-Path $arc ([System.IO.Path]::GetFileName($jpg))) -Force
            $done += [pscustomobject]@{ File = $file; Name = ''; Players = ''; Genre = ''; Developer = ''; Year = ''; Desc = '' }
        } catch { }
    }
    return $done
}

# --- the whole job --------------------------------------------------------------------
# Returns @{ Ok; Message; Lines; Added }.
function Invoke-FlashpointImport([string]$Root, [string]$FpRoot) {
    $res = @{ Ok = $false; Message = ''; Lines = @(); Added = 0 }
    $flashDir = Join-Path $Root 'roms\flash'
    $imgDir = Join-Path $flashDir 'images'
    $ini = Join-Path $Root '_Wizard\Settings\flash-games.ini'
    if (-not (Test-Path -LiteralPath $flashDir)) { $res.Message = 'There is no roms\flash folder.'; return $res }
    if (-not (Test-Path -LiteralPath $imgDir)) { New-Item -ItemType Directory -Path $imgDir -Force | Out-Null }
    $gamesDir = Join-Path $FpRoot 'Data\Games'
    $zips = @(Get-ChildItem -LiteralPath $gamesDir -Filter '*.zip' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
    try { Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem -ErrorAction Stop } catch { $res.Message = 'Windows could not open zip files here.'; return $res }
    $h = Open-FpDatabase $FpRoot
    if ($null -eq $h) { $res.Message = 'Could not read Flashpoint''s game list (Data\flashpoint.sqlite). Is this Windows 10 or 11?'; return $res }
    $imgBase = Get-FpImageBase $FpRoot
    $fixed = @(Convert-FpOldLogos $Root $imgDir $ini)
    $shelf = Get-FpShelf $flashDir $ini
    $new = @()
    $lines = @()
    $cols = 'g.id, g.title, g.developer, g.releaseDate, g.tagsStr, g.playMode, g.originalDescription, g.platformName'
    $sqlData = 'select ' + $cols + ', d.launchCommand, d.applicationPath from game_data d join game g on g.id = d.gameId where d.path = ?'
    $sqlGame = 'select ' + $cols + ', g.launchCommand, g.applicationPath from game g where g.id = ?'
    # (2026-12-05) older Flashpoint games have no download of their own: pressing Play
    # fetches their files into Legacy\htdocs\<website>\<path> instead. Every .swf found
    # there is matched back to its game by that address.
    $sqlLegacy = 'select ' + $cols + ', g.launchCommand, g.applicationPath from game g where g.platformName = ''Flash'' and (g.launchCommand = ? or g.launchCommand = ?)'
    $items = New-Object System.Collections.ArrayList
    foreach ($z in $zips) {
        $id = ''
        if ($z.Name -match '^([0-9a-fA-F-]{36})') { $id = $Matches[1].ToLower() }
        $rows = [RbFp.Sql]::Query($h.Db, $sqlData, [string[]]@($z.Name))
        if (($null -eq $rows -or $rows.Count -eq 0) -and $id -ne '') { $rows = [RbFp.Sql]::Query($h.Db, $sqlGame, [string[]]@($id)) }
        if ($null -eq $rows -or $rows.Count -eq 0) { $lines += ('  ?  ' + $z.Name + ': not in Flashpoint''s list, skipped'); continue }
        [void]$items.Add(@{ Kind = 'zip'; Zip = $z; Row = $rows[0] })
    }
    $htdocs = Join-Path $FpRoot 'Legacy\htdocs'
    $seenIds = @{}
    foreach ($it0 in $items) { $seenIds[([string]$it0.Row[0]).ToLower()] = $true }
    foreach ($sw in @(Get-ChildItem -LiteralPath $htdocs -Filter '*.swf' -File -Recurse -ErrorAction SilentlyContinue)) {
        $relUrl = $sw.FullName.Substring($htdocs.Length).TrimStart('\').Replace('\', '/')
        if ($relUrl -match '^(fpdownload\.adobe\.com|autoupdate-revision\.unity3d\.com)/') { continue }
        $leg = [RbFp.Sql]::Query($h.Db, $sqlLegacy, [string[]]@(('http://' + $relUrl), ('https://' + $relUrl)))
        if ($null -eq $leg -or $leg.Count -eq 0) { continue }
        $lid = ([string]$leg[0][0]).ToLower()
        if ($seenIds.ContainsKey($lid)) { continue }
        $seenIds[$lid] = $true
        [void]$items.Add(@{ Kind = 'legacy'; Zip = $null; Row = $leg[0]; Path = $sw.FullName })
    }
    try {
        foreach ($it in $items) {
            $r = $it.Row
            $id = ([string]$r[0]).ToLower()
            $title = [string]$r[1]
            $label = $(if ($title.Length -gt 44) { $title.Substring(0, 41) + '...' } else { $title })
            if ($shelf.Ids.ContainsKey($id)) { $lines += ('  =  {0,-44} already on the shelf' -f $label); continue }
            if ([string]$r[7] -ne 'Flash') { $lines += ('  x  {0,-44} not a Flash game ({1}): play it in Flashpoint' -f $label, $r[7]); continue }
            $launch = [string]$r[8]
            if ($launch -notmatch '\.swf([?#].*)?$') { $lines += ('  x  {0,-44} starts from a web page, not one file: play it in Flashpoint' -f $label); continue }
            $file = ConvertTo-FpFileName $title
            $stem = [System.IO.Path]::GetFileNameWithoutExtension($file)
            $tmp = Join-Path $flashDir ($stem + '.flashpoint.part')
            $extras = 0
            $zip = $null
            try {
                if ($it.Kind -eq 'zip') {
                    $zip = [System.IO.Compression.ZipFile]::OpenRead($it.Zip.FullName)
                    $entry = Find-FpEntry $zip $launch
                    if ($null -eq $entry) { $lines += ('  x  {0,-44} the game file is not in the download: play it in Flashpoint' -f $label); continue }
                    $extras = Get-FpExtras $zip $entry
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $tmp, $true)
                }
                else {
                    $src = [string]$it.Path
                    if (-not (Test-Path -LiteralPath $src)) { $lines += ('  x  {0,-44} played, but its file is not on this PC (press Play in Flashpoint again)' -f $label); continue }
                    # localflash\ holds many games side by side, so files there are not this game's extras
                    $pdir = Split-Path $src -Parent
                    if ((Split-Path $pdir -Leaf) -ne 'localflash') { $extras = @(Get-ChildItem -LiteralPath $pdir -File -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne $src }).Count }
                    Copy-Item -LiteralPath $src -Destination $tmp -Force
                }
                $hash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
                $dest = Join-Path $flashDir $file
                $same = ''
                if ($shelf.Hashes.ContainsKey($hash)) { $same = $shelf.Hashes[$hash] }
                elseif (Test-Path -LiteralPath $dest) { $same = $file + ' (a different file with this name)' }
                elseif ($shelf.Keys.ContainsKey((ConvertTo-FpMatchKey $title))) { $same = $shelf.Keys[(ConvertTo-FpMatchKey $title)] }
                if ($same -ne '') {
                    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
                    $lines += ('  =  {0,-44} looks like {1} on the shelf, skipped' -f $label, $same)
                    continue
                }
                Move-Item -LiteralPath $tmp -Destination $dest -Force
            }
            catch {
                Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
                $lines += ('  x  {0,-44} could not be copied: {1}' -f $label, $_.Exception.Message)
                continue
            }
            finally { if ($null -ne $zip) { $zip.Dispose() } }
            $shelf.Hashes[$hash] = $file
            $shelf.Keys[(ConvertTo-FpMatchKey $title)] = $file
            $shelf.Ids[$id] = $file
            $year = ''
            if ([string]$r[3] -match '^(\d{4})') { $year = $Matches[1] }
            $g = [pscustomobject]@{
                File = $file; Name = $title
                Players = $(if ([string]$r[5] -match 'Multiplayer|Cooperative') { '2' } else { '1' })
                Genre = (Get-FpGenre ([string]$r[4])); Developer = (Get-FpDeveloper ([string]$r[2]))
                Year = $year; Desc = (Get-FpShortDesc ([string]$r[6]))
            }
            $sub = $id.Substring(0, 2) + '/' + $id.Substring(2, 2) + '/' + $id + '.png'
            $pLogo = Save-FpPicture ($imgBase + 'Logos/' + $sub) (Join-Path $FpRoot ('Data\Images\Logos\' + ($sub -replace '/', '\'))) $imgDir $stem @('-marquee')
            $pShot = Save-FpPicture ($imgBase + 'Screenshots/' + $sub) (Join-Path $FpRoot ('Data\Images\Screenshots\' + ($sub -replace '/', '\'))) $imgDir $stem @('-image', '-thumb')
            [void](Add-FpIniSection $ini $g $id)
            $new += $g
            $note = 'added (logo: ' + $pLogo + ', screenshot: ' + $pShot + ')'
            if ($extras -gt 0) { $note += ' - TEST IT: it comes with ' + $extras + ' extra file(s) it may need' }
            $lines += ('  +  {0,-44} {1}' -f $label, $note)
        }
    }
    finally { Close-FpDatabase $h }
    if ($new.Count -gt 0 -or $fixed.Count -gt 0) {
        $w = Update-FaGameList $Root (@($new) + @($fixed)) $false 'flash'
        if ($w -lt 0) { $res.Lines = $lines; $res.Message = 'The games are in, but gamelist.xml could not be written. Run Get Flash Artwork to finish.'; return $res }
    }
    $res.Ok = $true
    $res.Lines = $lines
    $res.Added = $new.Count
    $res.Message = $(if ($items.Count -eq 0) { 'Flashpoint has no downloaded games yet. Press Play once on a game in Flashpoint, then run this again.' } elseif ($new.Count -eq 0) { 'Nothing new to add.' } else { ('{0} new game(s) on the Flash shelf.' -f $new.Count) })
    if ($fixed.Count -gt 0) { $res.Message += (' {0} older logo(s) switched to PNG.' -f $fixed.Count) }
    return $res
}
