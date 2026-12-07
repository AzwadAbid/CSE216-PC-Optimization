@echo off
rem CSE 216 PC Optimization Assignment - double-click to start or continue.
rem Runs the one command from the README. The script policy is bypassed for this one window only; nothing permanent.
if exist "%~dp0Run-Assignment.ps1" goto run
echo.
echo   [STOP]   The other assignment files are missing.
echo            Right-click the downloaded ZIP, choose Extract All, and start this file from the extracted folder.
echo.
pause
exit /b 1
:run
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Run-Assignment.ps1"
if errorlevel 1 pause
