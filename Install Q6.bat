@echo off
rem Installs or updates Q6. Extract the whole zip first, then run this from the extracted folder.
if not exist "%~dp0setup\Install-Q6.ps1" (
  echo The setup folder is missing next to this file.
  echo Extract the whole Q6-Setup.zip first ^(right-click, Extract All^), then run Install Q6.bat from the extracted folder.
  pause
  exit /b 1
)
title Q6 setup
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0setup\Install-Q6.ps1" %*
if errorlevel 1 (
  echo.
  echo Q6 setup stopped. Details are in the LOGS folder inside the Q6 folder, if it got that far.
  pause
)
