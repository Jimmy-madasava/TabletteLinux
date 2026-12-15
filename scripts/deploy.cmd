@echo off
rem Windows launcher for deploy.ps1 (same options as deploy.sh: --release TAG --default --boot --dist DIR --dry-run)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy.ps1" %*
exit /b %ERRORLEVEL%
