@echo off
title Clear MovieBox History & Playback Cache
color 0C
cls
echo ============================================================
echo   Clearing MovieBox Watch History ^& Cached Playback State...
echo ============================================================
echo.

set "SELF_DIR=%~dp0"
if "%SELF_DIR:~-1%"=="\" set "SELF_DIR=%SELF_DIR:~0,-1%"

set "ADB_EXE=%SELF_DIR%\platform-tools\adb.exe"
if not exist "%ADB_EXE%" set "ADB_EXE=C:\MovieBoxTV\platform-tools\adb.exe"
if not exist "%ADB_EXE%" set "ADB_EXE=C:\MovieBoxTV\Runtime\platform-tools\adb.exe"
if not exist "%ADB_EXE%" set "ADB_EXE=C:\MovieBoxTV_Runtime\platform-tools\adb.exe"
if not exist "%ADB_EXE%" set "ADB_EXE=%LOCALAPPDATA%\MovieBoxTV\platform-tools\adb.exe"
if not exist "%ADB_EXE%" set "ADB_EXE=%LOCALAPPDATA%\MovieBoxTV\Runtime\platform-tools\adb.exe"
if not exist "%ADB_EXE%" (
    if exist "C:\LDPlayer\LDPlayer9\adb.exe" set "ADB_EXE=C:\LDPlayer\LDPlayer9\adb.exe"
    if exist "D:\LDPlayer\LDPlayer9\adb.exe" set "ADB_EXE=D:\LDPlayer\LDPlayer9\adb.exe"
    if exist "C:\Program Files\Microvirt\MEmu\adb.exe" set "ADB_EXE=C:\Program Files\Microvirt\MEmu\adb.exe"
)
if not exist "%ADB_EXE%" (
    echo [!] ADB not found; make sure emulator is installed/running.
    pause
    exit /b 1
)

"%ADB_EXE%" shell pm clear com.community.mbox.tv >nul 2>&1
"%ADB_EXE%" shell pm clear com.community.oneroom >nul 2>&1
"%ADB_EXE%" shell cmd media_session volume --stream 3 --set 15 >nul 2>&1

echo [+] Watch history ^& playback cache cleared!
echo [*] Re-launching fresh...
set "TARGET_PKG=com.community.oneroom"
"%ADB_EXE%" shell pm list packages 2>nul | findstr "com.community.mbox.tv" >nul
if %ERRORLEVEL% EQU 0 set "TARGET_PKG=com.community.mbox.tv"
"%ADB_EXE%" shell monkey -p %TARGET_PKG% -c android.intent.category.LAUNCHER 1 >nul 2>&1
timeout /t 3 >nul
