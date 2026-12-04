@echo off
setlocal EnableExtensions
cd /d "%~dp0"
fltmc >nul 2>&1
if not "%ERRORLEVEL%"=="0" (
  echo Requesting Administrator permission...
  powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs -WorkingDirectory '%~dp0'"
  exit /b
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Export-Driver-For-GitHub.ps1"
set "EXITCODE=%ERRORLEVEL%"
echo.
rem Separate lines, no ( ) blocks: a folder path containing ")" would break a parenthesized block.
if "%EXITCODE%"=="0" echo EXPORT SUCCEEDED. Upload this folder: "%~dp0input"
if not "%EXITCODE%"=="0" echo EXPORT FAILED with exit code %EXITCODE%.
pause
exit /b %EXITCODE%
