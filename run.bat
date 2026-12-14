@echo off
title Diskman - Live Activity Terminal
cd /d "%~dp0"

:: Check for Administrator elevation
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo =====================================================================
    echo   DISKMAN - Requesting Administrator Privileges...
    echo =====================================================================
    echo.
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process cmd.exe -ArgumentList '/c \"\"%~f0\"\"' -Verb RunAs" 2>nul
    rem errorlevel must be tested this way inside ( ): %errorLevel% here would be the value from before the block
    if not errorlevel 1 exit /b
    echo [!] Administrator elevation was not granted or unavailable.
    echo [*] Launching Diskman in Standard User Mode...
    echo.
)

echo =====================================================================
net session >nul 2>&1
if %errorLevel% equ 0 (
    echo   DISKMAN - C: DRIVE STORAGE CLEANER ^& JUNK PURGER ^(Elevated Admin^)
) else (
    echo   DISKMAN - C: DRIVE STORAGE CLEANER ^& JUNK PURGER ^(Standard User^)
)
echo   Real-time activity and deletion logs will stream live below.
echo =====================================================================
echo.
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0src\app.ps1"
echo.
echo =====================================================================
echo   Diskman session ended. Press any key to close this terminal.
echo =====================================================================
pause >nul
