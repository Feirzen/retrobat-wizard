<#
    Get-Ps3Firmware.ps1 - puts Sony's PS3 system software where RetroBat wants it.
    ---------------------------------------------------------------------------
    Steven, 2026-11-30: "the PS3 emulator firmware, can we include that in the
    wizard downloader?" The firmware is Sony's to hand out, so it is never
    shipped with the wizard: each setup fetches its own copy straight from Sony
    (the same file playstation.com offers), into bios\PS3UPDAT.PUP. The first
    PS3 game started from RetroBat then opens RPCS3 to install it.

    Runs in the background (the wizard starts it, hidden, when this setup has
    PS3 games and no firmware yet). Never blocks anything. Status for the
    wizard in _Wizard\Cache\ps3-firmware.txt: downloading / ready / failed|why.
    Log: _Wizard\Cache\logs\ps3-firmware.log. ASCII ONLY, Windows PowerShell 5.1.

    WHERE THE FILE IS: Sony's own update list for PS3 consoles names the
    current file (a CDN= line); its address changes with every firmware
    version, so it is looked up each time instead of written down here. If the
    list cannot be read, playstation.com's PS3 system software page is read
    for its PS3UPDAT.PUP link instead.
#>
param([string]$Root = '')
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
if ($Root -eq '') { $Root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent }
$Ws = Join-Path $Root '_Wizard'
$Log = Join-Path $Ws 'Cache\logs\ps3-firmware.log'
$Status = Join-Path $Ws 'Cache\ps3-firmware.txt'
function Note([string]$m) { try { Add-Content -LiteralPath $Log -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m) } catch { } }
function Set-Status([string]$s) { try { [System.IO.File]::WriteAllText($Status, $s) } catch { } }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$bios = Join-Path $Root 'bios'
$out = Join-Path $bios 'PS3UPDAT.PUP'
if (Test-Path -LiteralPath $out) { Set-Status 'ready'; exit 0 }
$mutex = New-Object System.Threading.Mutex($false, 'Local\RetroBatWizardPs3Firmware')
if (-not $mutex.WaitOne(0)) { exit 0 }   # one at a time
try {
    Set-Status 'downloading'
    Note 'looking up the current PS3 firmware'
    $wc = New-Object System.Net.WebClient
    $wc.Headers.Add('User-Agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) RetroBat-Wizard')
    $url = ''
    foreach ($list in @('http://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt', 'https://fus01.ps3.update.playstation.net/update/ps3/list/us/ps3-updatelist.txt')) {
        try {
            $t = $wc.DownloadString($list)
            $m = [regex]::Matches($t, 'CDN=(https?://[^;\s]+?PS3UPDAT\.PUP)')
            if ($m.Count -gt 0) { $url = $m[$m.Count - 1].Groups[1].Value; break }
        } catch { Note ('update list: ' + $_.Exception.Message) }
    }
    if ($url -eq '') {
        try {
            $h = $wc.DownloadString('https://www.playstation.com/en-us/support/hardware/ps3/system-software/')
            $m = [regex]::Match($h, 'https?://[^"''\s<>]+?PS3UPDAT\.PUP')
            if ($m.Success) { $url = $m.Value }
        } catch { Note ('support page: ' + $_.Exception.Message) }
    }
    # only Sony's own servers
    if ($url -eq '' -or $url -notmatch '^https?://[a-z0-9.-]+\.(playstation\.net|playstation\.com)/') { throw 'Sony''s download could not be found' }
    Note ('downloading ' + $url)
    if (-not (Test-Path -LiteralPath $bios)) { [void](New-Item -ItemType Directory -Path $bios -Force) }
    $part = $out + '.part'
    $wc2 = New-Object System.Net.WebClient
    $wc2.Headers.Add('User-Agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) RetroBat-Wizard')
    $wc2.DownloadFile($url, $part)
    $len = (Get-Item -LiteralPath $part).Length
    # a real one is about 200 MB and starts with the PUP signature "SCEUF"
    $fs = [System.IO.File]::OpenRead($part); $hdr = New-Object byte[] 5; [void]$fs.Read($hdr, 0, 5); $fs.Dispose()
    if ($len -lt 100MB -or [System.Text.Encoding]::ASCII.GetString($hdr) -ne 'SCEUF') { Remove-Item -LiteralPath $part -Force; throw ('the download was not a PS3 firmware file ({0:N0} bytes)' -f $len) }
    Move-Item -LiteralPath $part -Destination $out -Force
    Note ('done: bios\PS3UPDAT.PUP, {0:N0} MB' -f ($len / 1MB))
    Set-Status 'ready'
}
catch {
    Note ('FAILED - ' + $_.Exception.Message)
    Set-Status ('failed|' + $_.Exception.Message)
    try { if (Test-Path -LiteralPath ($out + '.part')) { Remove-Item -LiteralPath ($out + '.part') -Force } } catch { }
}
finally { try { $mutex.ReleaseMutex() } catch { } }
