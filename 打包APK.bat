@echo off
chcp 65001 >nul
echo Building Android APK...
echo.

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "GODOT=%ROOT%\Godot.exe"
set "PROJECT=%ROOT%"
set "OUTPUT=%ROOT%\export\android\starfall.apk"

if not exist "%GODOT%" (
    echo [ERROR] Godot.exe not found
    pause
    exit /b 1
)

"%GODOT%" --headless --path "%PROJECT%" --export-debug "Android" "%OUTPUT%"

if %ERRORLEVEL% EQU 0 (
    echo.
    echo [OK] Export success: %OUTPUT%
    echo.
    dir "%OUTPUT%"
) else (
    echo.
    echo [FAIL] Export failed.
)
pause
