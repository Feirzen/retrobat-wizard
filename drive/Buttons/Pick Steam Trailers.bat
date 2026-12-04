@echo off
REM ---------------------------------------------------------------------------
REM  PICK STEAM TRAILERS - choose which trailer each Steam game shows.
REM  Click a game, click any of its Steam videos for a short preview, then
REM  "Use this trailer". "Fetch pictures again" redoes one game.
REM  Close RetroBat before saving (previews work either way).
REM  Picks are remembered in _Wizard\Settings\steam\steam-trailers.txt.
REM ---------------------------------------------------------------------------
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "%~dp0..\Program\scripts\Show-TrailerPicker.ps1"
