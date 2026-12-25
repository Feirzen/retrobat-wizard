@echo off
REM ---------------------------------------------------------------------------
REM  Lists every game that does not have a hand-checked player count yet,
REM  plus the games on the 5+ Players shelf.
REM
REM  The list opens in Notepad and is copied, ready to paste to Claude or
REM  straight into Settings\player-counts.ini (swap each ? for the number).
REM
REM  It only looks - nothing is changed or moved.
REM ---------------------------------------------------------------------------
title RetroBat - Check Player Counts
echo.
echo   Checking every game's player count...
echo.
echo ---------------------------------------------------------------------------

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '%~dp0..\Program\scripts\Check-PlayerCounts.ps1'"

echo ---------------------------------------------------------------------------
echo.
pause
