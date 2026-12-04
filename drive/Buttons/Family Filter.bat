@echo off
REM  FAMILY FILTER - see every game with its picture, what family-friendly hides and why,
REM  Claude's suggestions, and hide or let through several games at once.
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "%~dp0..\Program\scripts\Show-FamilyManager.ps1"
