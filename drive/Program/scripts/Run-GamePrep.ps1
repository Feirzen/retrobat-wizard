<#
    Run-GamePrep.ps1 - runs the fix-ups in GamePrep.ps1 in its own hidden
    window, so the wizard never freezes for them.                (2026-12-07)

      -Root <drive's RetroBat folder>   (worked out from this file if left out)
      -AfterPlay   started by PLAY: waits for RetroBat to close, then does
                   the fix-ups at low priority (only if something changed).
                   One of these at a time; it gives up after 24 hours.
      -IfNeeded    for a quiet moment (Steven's nightly job uses it): does them
                   at low priority if something changed and RetroBat is closed,
                   and ends straight away if not.
      (no switch)  PLAY needs them now: does them and ends. PLAY waits and
                   shows each step.

    What it did goes to _Wizard\Cache\logs\game-prep.log, and the last run's
    lines to _Wizard\Cache\prep-result.txt (PLAY copies them into wizard.log).
    ASCII only, Windows PowerShell 5.1.
#>
param([string]$Root = '', [switch]$AfterPlay, [switch]$IfNeeded)
$ErrorActionPreference = 'Continue'
if ($Root -eq '') { $Root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent }
. (Join-Path $PSScriptRoot 'GamePrep.ps1')
# Steam is part of the fingerprint, so it is loaded the same way the wizard has it
foreach ($l in @('ProfileEngine.ps1', 'SteamEngine.ps1')) {
    $p = Join-Path $PSScriptRoot $l
    if (Test-Path -LiteralPath $p) { try { . $p } catch { } }
}

function Save-GpResult($Lines) {
    try { [System.IO.File]::WriteAllLines((Get-GpFile $Root 'prep-result.txt'), [string[]]@($Lines)) } catch { }
    foreach ($l in @($Lines)) { Write-GpLog $Root ('  ' + $l) }
}

if ($IfNeeded) {
    try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch { }
    if (Test-GpRetroBatRunning) { Write-GpLog $Root 'quiet time: RetroBat is open, left alone'; exit 0 }
    if (Test-GpBusy $Root 'prep') { exit 0 }
    if (Test-GpClean $Root) { Write-GpLog $Root 'quiet time: nothing changed, nothing to do'; exit 0 }
    Write-GpLog $Root 'quiet time: something changed, doing the fix-ups'
    $r = Invoke-GamePrep $Root -StopWhenRetroBatStarts
    Save-GpResult $r.Lines
    exit 0
}

if (-not $AfterPlay) {
    Write-GpLog $Root 'PLAY: something changed, doing the fix-ups'
    $r = Invoke-GamePrep $Root
    Save-GpResult $r.Lines
    exit 0
}

# --- after playing -------------------------------------------------------------
try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch { }
if (-not (Enter-GpLock $Root 'watch')) { exit 0 }   # one is already waiting
try {
    Write-GpLog $Root 'after play: waiting for RetroBat to close'
    $deadline = (Get-Date).AddHours(24)
    # RetroBat takes a moment to appear (the start video plays first)
    $t0 = Get-Date
    while (-not (Test-GpRetroBatRunning) -and ((Get-Date) - $t0).TotalSeconds -lt 120) { Start-Sleep -Seconds 2 }
    while ((Get-Date) -lt $deadline) {
        # closed for 8 seconds in a row (between two games it is never closed)
        $quiet = 0
        while ($quiet -lt 8 -and (Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 2
            if (Test-GpRetroBatRunning) { $quiet = 0 } else { $quiet += 2 }
        }
        if ((Get-Date) -ge $deadline) { break }
        if (Test-GpClean $Root) { Write-GpLog $Root 'after play: nothing changed, nothing to do'; break }
        if (Test-GpBusy $Root 'prep') { Start-Sleep -Seconds 5; continue }   # PLAY is doing them right now
        Write-GpLog $Root 'after play: RetroBat closed, doing the fix-ups'
        $r = Invoke-GamePrep $Root -StopWhenRetroBatStarts
        Save-GpResult $r.Lines
        if ($r.Done) { break }
        Start-Sleep -Seconds 5   # started again, or another run had it: look again
    }
}
catch { Write-GpLog $Root ('after play: stopped - ' + $_.Exception.Message) }
finally { Exit-GpLock $Root 'watch' }
exit 0
