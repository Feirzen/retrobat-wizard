<#
    Show-FlashpointImport.ps1 - the console front end for
    Buttons\Get Games From Flashpoint.bat. See FlashpointImport.ps1.
    -PickFolder asks for the Flashpoint folder even when one is remembered.
    ASCII ONLY, Windows PowerShell 5.1.
#>
param([switch]$PickFolder)
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$Ws = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$Root = Split-Path -Parent $Ws
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

Write-Host ''
Write-Host '  GET GAMES FROM FLASHPOINT'
Write-Host '  ------------------------------------------------------------'
$busy = Get-Process -Name 'emulationstation', 'RetroBat' -ErrorAction SilentlyContinue
if ($null -ne $busy) {
    Write-Host '  RetroBat is open. Close it first: it rewrites the game list when it'
    Write-Host '  exits, which would throw away everything written here.'
    Write-Host ''
    Read-Host '  Press Enter to close' | Out-Null
    exit 1
}
. (Join-Path $PSScriptRoot 'FlashArtwork.ps1')
. (Join-Path $PSScriptRoot 'FlashpointImport.ps1')

# Where Flashpoint lives differs per computer, so the last one found is
# remembered and checked again every time.
$memo = Join-Path $Ws 'Settings\flashpoint-folder.txt'
$remembered = ''
try { if (Test-Path -LiteralPath $memo) { $remembered = ([System.IO.File]::ReadAllText($memo)).Trim() } } catch { }
$fp = ''
if (-not $PickFolder) {
    Write-Host '  Looking for Flashpoint on this computer...'
    $fp = Find-FpRoot $remembered
}
if ($fp -eq '') {
    Write-Host '  Point me at your Flashpoint folder (the one with Flashpoint.lnk and a Data folder in it).'
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = 'Pick your Flashpoint folder (it has a Data folder inside)'
        $dlg.ShowNewFolderButton = $false
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $fp = $dlg.SelectedPath }
    } catch { }
    if (-not (Test-FpRoot $fp)) {
        Write-Host ''
        Write-Host '  That is not a Flashpoint folder (no Data\flashpoint.sqlite inside), so nothing was changed.'
        Write-Host ''
        Read-Host '  Press Enter to close' | Out-Null
        exit 1
    }
}
try { [System.IO.File]::WriteAllText($memo, $fp) } catch { }
Write-Host ('  Flashpoint: ' + $fp)
Write-Host '  Working (pictures download full size, a few seconds per game)...'
Write-Host ''

$r = Invoke-FlashpointImport -Root $Root -FpRoot $fp
foreach ($l in @($r.Lines)) { Write-Host $l }
Write-Host ''
Write-Host ('  ' + $r.Message)
if ($r.Added -gt 0) {
    Write-Host ''
    Write-Host '  + added   = already there   x skipped (play those in Flashpoint)'
    Write-Host '  Open RetroBat and look on the Flash shelf (or Browser Games).'
}
try {
    $log = Join-Path $Ws 'Cache\logs\flashpoint-import.log'
    $text = @((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  from ' + $fp) + @($r.Lines) + @('  ' + $r.Message, '')
    [System.IO.File]::AppendAllText($log, (($text -join "`r`n") + "`r`n"))
} catch { }
Write-Host ''
Read-Host '  Press Enter to close' | Out-Null
