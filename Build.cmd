@echo off
setlocal EnableExtensions
cd /d "%~dp0"
fltmc >nul 2>&1
if not "%ERRORLEVEL%"=="0" (
  echo Requesting Administrator permission...
  powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs -WorkingDirectory '%~dp0'"
  exit /b
)
echo Running elevated policy builder...
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Build-Techloq-Intune-Policy.ps1" -OutputRoot "%~dp0Output"
set "EXITCODE=%ERRORLEVEL%"
echo.
if "%EXITCODE%"=="0" echo BUILD SUCCEEDED. Open the Output folder.
if not "%EXITCODE%"=="0" echo BUILD FAILED with exit code %EXITCODE%.
pause
exit /b %EXITCODE%
