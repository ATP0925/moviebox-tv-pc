@echo off
title MovieBox TV - Low-Spec Emulator Installer
color 0B
cls
echo ======================================================================
echo   MovieBox TV - Low-Spec PC Emulator Setup
echo   Auto-tunes RAM / CPU / 720p HD GPU for Smooth Low-Spec Playback
echo ======================================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup_LowSpec_Emulator.ps1" -KitDir "%~dp0" -Auto
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [!] Setup did not finish cleanly.
    echo     TIP: If your PC cannot run an Android Emulator, double-click:
    echo     "2_Play_Without_Emulator_UltraLowSpec.bat" (Uses ~80 MB RAM!)
    pause
    exit /b 1
)
echo.
echo [SUCCESS] Setup complete! Look for "MovieBox TV (Emulator)" on Desktop.
pause
