@echo off
REM ---------------------------------------------------------------------------
REM  Puts the games you downloaded in Flashpoint onto the Flash shelf, with
REM  their names, descriptions, logos and screenshots.
REM
REM  HOW TO USE: in Flashpoint, find a game and press Play once (that
REM  downloads it). Close RetroBat, run this, pick 1. Every Flashpoint game
REM  that is not on the shelf yet is added; ones already there are skipped,
REM  so it is safe to run as often as you like. Nothing is ever deleted.
REM
REM  Flashpoint is found by itself (Downloads, Desktop, Documents, the top
REM  of every drive) and remembered in _Wizard\Settings\flashpoint-folder.txt.
REM  Pick 2 to point at a different Flashpoint folder.
REM  What happened is written to _Wizard\Cache\logs\flashpoint-import.log.
REM  The work is in _Wizard\Program\scripts\FlashpointImport.ps1.
REM ---------------------------------------------------------------------------
setlocal
title RetroBat - Get Games From Flashpoint
set PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe
set SCRIPT=%~dp0..\Program\scripts\Show-FlashpointImport.ps1
cls
echo.
echo   ===================================================================
echo     GET GAMES FROM FLASHPOINT
echo   ===================================================================
echo.
echo     1.  Add my new Flashpoint downloads to the Flash shelf  ^<- normal
echo.
echo     2.  Same, but let me pick the Flashpoint folder first
echo.
choice /c 12 /n /m "    Press 1 or 2: "
if errorlevel 2 goto :pick
echo.
echo   Starting...
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
goto :eof
:pick
echo.
echo   Starting...
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -PickFolder
