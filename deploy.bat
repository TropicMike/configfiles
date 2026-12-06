@echo off
rem Delegates to Windows\deploy.ps1 so Windows deployment has a single clean
rem PowerShell implementation while keeping deploy.bat as the entry point.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Windows\deploy.ps1" %*
exit /b %errorlevel%
