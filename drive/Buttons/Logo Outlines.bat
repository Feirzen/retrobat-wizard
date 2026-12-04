@echo off
REM  LOGO OUTLINES - every game logo on black: switch the thin white outline on or off,
REM  outline or glow, thickness, brightness, and click words to add or take away.
REM  (2026-11-30) This window shows it is loading, and if it cannot open it says why.
title Logo outlines
echo Opening Logo outlines... (the first time can take a minute)
echo This little window goes away when you close Logo outlines.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0..\Program\scripts\Show-LogoGlow.ps1"
if errorlevel 1 (
  echo.
  echo Logo outlines could not open. The red text above says why.
  echo Take a screenshot for Claude, then press a key.
  pause >nul
)
