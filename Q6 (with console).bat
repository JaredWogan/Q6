@echo off
rem Starts Q6 with a console window that shows errors. Use Q6.vbs or the shortcut normally.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\Q6.ps1"
pause
