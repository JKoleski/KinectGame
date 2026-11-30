@echo off
rem Runs build_release.ps1 with the same arguments. See build_release.ps1 for the options.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0build_release.ps1" %*
exit /b %ERRORLEVEL%
