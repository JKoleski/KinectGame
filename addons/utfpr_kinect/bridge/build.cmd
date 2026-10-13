@echo off
rem Runs build.ps1 with the same arguments. See build.ps1 for the options.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" %*
exit /b %ERRORLEVEL%
