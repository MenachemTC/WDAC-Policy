@echo off
setlocal EnableExtensions
cd /d "%~dp0"
rem Building a policy does not need admin, so no elevation prompt.
echo Running policy builder...
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Build-Techloq-Intune-Policy.ps1" -OutputRoot "%~dp0Output"
set "EXITCODE=%ERRORLEVEL%"
echo.
if "%EXITCODE%"=="0" echo BUILD SUCCEEDED. Open the Output folder.
if not "%EXITCODE%"=="0" echo BUILD FAILED with exit code %EXITCODE%. If ConfigCI is missing, build in GitHub instead - see README.md.
pause
exit /b %EXITCODE%
