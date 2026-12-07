@echo off
REM  LOGO BACKGROUNDS - takes the plain block of colour off game logos (the ones from Flashpoint come on one)
REM  so they sit on black like real logos. Same window style as Logo Outlines; also opens from
REM  the "Remove backgrounds..." button in there. Starts on the Flash logos; the search box finds
REM  any game. Settings: _Wizard\Settings\logo-background.txt. Log: _Wizard\Cache\logs\logo-background.log
title Logo backgrounds
echo Opening Logo backgrounds... (the first time can take a minute)
echo This little window goes away when you close Logo backgrounds.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0..\Program\scripts\Show-LogoBackground.ps1"
if errorlevel 1 (
  echo.
  echo Logo backgrounds could not open. The red text above says why.
  echo Take a screenshot for Claude, then press a key.
  pause >nul
)
