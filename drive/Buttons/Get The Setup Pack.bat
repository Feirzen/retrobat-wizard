@echo off
REM ---------------------------------------------------------------------------
REM  Steven's Setup Pack: every game's pictures and info, the Browser Games
REM  look, his console intros and RetroBat start-up videos. No game files.
REM  The first setup gets it by itself; run this to get anything new.
REM  Close RetroBat first. Safe to run as often as you like.
REM ---------------------------------------------------------------------------
setlocal
title RetroBat - Get The Setup Pack
set PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\Program\scripts\Show-SetupPack.ps1"
