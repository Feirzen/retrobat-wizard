<#
    Show-SetupPack.ps1 - the console front end for Buttons\Get The Setup Pack.bat.
    Downloads what is new in Steven's Setup Pack and puts it on every game this
    drive has. See SetupPack.ps1. ASCII ONLY, Windows PowerShell 5.1.
#>
$ErrorActionPreference = 'Continue'
$Ws = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$Root = Split-Path -Parent $Ws
Write-Host ''
Write-Host '  THE SETUP PACK: ART, GAME INFO, INTROS'
Write-Host '  ------------------------------------------------------------'
$busy = Get-Process -Name 'emulationstation', 'RetroBat' -ErrorAction SilentlyContinue
if ($null -ne $busy) {
    Write-Host '  RetroBat is open. Close it first: it rewrites the game lists when it'
    Write-Host '  exits, which would throw away everything written here.'
    Write-Host ''
    Read-Host '  Press Enter to close' | Out-Null
    exit 1
}
. (Join-Path $PSScriptRoot 'SetupPack.ps1')
$last = ''
$r = Install-SetupPack $Root $Ws { param($t) if ($t -ne $script:last) { $script:last = $t; Write-Host ('  ' + $t) } }
Write-Host ('  ' + $r.Message)
if ($r.Ok) {
    $s = Sync-SetupPack $Root $Ws
    Write-Host ('  ' + $s.Message)
    $th = Join-Path $PSScriptRoot 'Restore-CkauBookTheme.ps1'
    if (Test-Path -LiteralPath $th) { try { $null = & $th *>&1; Write-Host '  theme: collection look and console intros put in place' } catch { Write-Host ('  theme: ' + $_.Exception.Message) } }
}
Write-Host ''
Read-Host '  Done. Press Enter to close' | Out-Null
