@echo off
REM ---------------------------------------------------------------------------
REM  zz-focus-back.bat - RetroBat game-end hook (2026-11-22)
REM
REM  When a game closes, make sure RetroBat's menu is the window in front, so
REM  the controller keeps working without a mouse. Steam games were the
REM  problem: Steam (or a launcher) could be left in front after the game
REM  closed. If RetroBat is already in front this does nothing at all.
REM  Two quick checks, about two seconds apart, then it is gone.
REM  Master copy: _Wizard\Program\restore\...\scripts\game-end\
REM ---------------------------------------------------------------------------

for %%I in ("%~dp0..\..\..\..") do set "RBROOT=%%~fI"
set "PSEXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

if not exist "%PSEXE%" exit /b 0
if not exist "%RBROOT%\_Wizard\Program\scripts\Focus-GameWindow.ps1" exit /b 0

start "RetroBat focus" /min "%PSEXE%" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%RBROOT%\_Wizard\Program\scripts\Focus-GameWindow.ps1" -Name emulationstation -Seconds 5 -Tries 2 -Gap 2 -Log "%RBROOT%\_Wizard\Cache\logs\couch-mouse.log"
exit /b 0
