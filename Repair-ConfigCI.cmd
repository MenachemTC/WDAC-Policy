@echo off
setlocal EnableExtensions
cd /d "%~dp0"
fltmc >nul 2>&1
if not "%ERRORLEVEL%"=="0" (
  echo Requesting Administrator permission...
  powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs -WorkingDirectory '%~dp0'"
  exit /b
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Repair-ConfigCI.ps1"
set "EXITCODE=%ERRORLEVEL%"
echo.
if "%EXITCODE%"=="0" echo CONFIGCI IS READY. Run Build.cmd.
if not "%EXITCODE%"=="0" echo CONFIGCI REPAIR DID NOT COMPLETE. Read the message above.
pause
exit /b %EXITCODE%
