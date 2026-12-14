@echo off
title MovieBox TV - Low-Spec Emulator Launcher
color 0B
cls
echo ============================================================
echo   MovieBox TV - Low-Spec PC Emulator Launcher
echo ============================================================
echo.

set "SILENT_MODE=0"
if /i "%~1"=="--silent" set "SILENT_MODE=1"

set "SELF_DIR=%~dp0"
if "%SELF_DIR:~-1%"=="\" set "SELF_DIR=%SELF_DIR:~0,-1%"

set "RUNTIME_DIR=%SELF_DIR%"
if not exist "%RUNTIME_DIR%\platform-tools\adb.exe" (
    if exist "C:\MovieBoxTV\platform-tools\adb.exe" set "RUNTIME_DIR=C:\MovieBoxTV"
    if exist "C:\MovieBoxTV\Runtime\platform-tools\adb.exe" set "RUNTIME_DIR=C:\MovieBoxTV\Runtime"
    if exist "C:\MovieBoxTV_Runtime\platform-tools\adb.exe" set "RUNTIME_DIR=C:\MovieBoxTV_Runtime"
    if exist "%LOCALAPPDATA%\MovieBoxTV\platform-tools\adb.exe" set "RUNTIME_DIR=%LOCALAPPDATA%\MovieBoxTV"
    if exist "%LOCALAPPDATA%\MovieBoxTV\Runtime\platform-tools\adb.exe" set "RUNTIME_DIR=%LOCALAPPDATA%\MovieBoxTV\Runtime"
    if exist "C:\Users\atpad\CustomAndroidRuntime\platform-tools\adb.exe" set "RUNTIME_DIR=C:\Users\atpad\CustomAndroidRuntime"
)

if exist "%RUNTIME_DIR%\avd" set "ANDROID_AVD_HOME=%RUNTIME_DIR%\avd"
set "ANDROID_HOME=%RUNTIME_DIR%"
set "ANDROID_SDK_ROOT=%RUNTIME_DIR%"

set "ADB_EXE=%RUNTIME_DIR%\platform-tools\adb.exe"
set "EMU_EXE=%RUNTIME_DIR%\emulator\emulator.exe"

if not exist "%ADB_EXE%" (
    if exist "C:\LDPlayer\LDPlayer9\adb.exe" set "ADB_EXE=C:\LDPlayer\LDPlayer9\adb.exe"
    if exist "D:\LDPlayer\LDPlayer9\adb.exe" set "ADB_EXE=D:\LDPlayer\LDPlayer9\adb.exe"
    if exist "C:\LDPlayer\LDPlayer4.0\adb.exe" set "ADB_EXE=C:\LDPlayer\LDPlayer4.0\adb.exe"
    if exist "C:\Program Files\Microvirt\MEmu\adb.exe" set "ADB_EXE=C:\Program Files\Microvirt\MEmu\adb.exe"
    if exist "C:\Program Files (x86)\Microvirt\MEmu\adb.exe" set "ADB_EXE=C:\Program Files (x86)\Microvirt\MEmu\adb.exe"
)

if not exist "%ADB_EXE%" (
    if exist "%SELF_DIR%\Launch_Direct.ps1" (
        echo [*] Emulator not found, switching to Direct MovieBox TV mode...
        powershell -NoProfile -ExecutionPolicy Bypass -File "%SELF_DIR%\Launch_Direct.ps1"
        exit /b 0
    )
    if "%SILENT_MODE%"=="1" (
        powershell -NoProfile -Command "Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show('MovieBox Emulator runtime not found. Please run 1_Install_LowSpec_Emulator.bat or the PowerShell install command first.', 'MovieBox TV')"
    ) else (
        echo [!] Runtime not installed yet. Run 1_Install_LowSpec_Emulator.bat first!
        pause
    )
    exit /b 1
)

set "MOVIEBOX_ADB=%ADB_EXE%"

:: Close stale controller only
powershell -NoProfile -Command "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*moviebox_controller.py*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }" >nul 2>&1

:: Clear stale lock files
for %%A in (MovieBoxTV_LowSpec MovieBoxTV_PC) do (
    if exist "%RUNTIME_DIR%\avd\%%A.avd\multiinstance.lock" del /f /q "%RUNTIME_DIR%\avd\%%A.avd\multiinstance.lock" >nul 2>&1
    if exist "%RUNTIME_DIR%\avd\%%A.avd\hardware-qemu.ini.lock" rmdir /s /q "%RUNTIME_DIR%\avd\%%A.avd\hardware-qemu.ini.lock" >nul 2>&1
    if exist "%USERPROFILE%\.android\avd\%%A.avd\multiinstance.lock" del /f /q "%USERPROFILE%\.android\avd\%%A.avd\multiinstance.lock" >nul 2>&1
    if exist "%USERPROFILE%\.android\avd\%%A.avd\hardware-qemu.ini.lock" rmdir /s /q "%USERPROFILE%\.android\avd\%%A.avd\hardware-qemu.ini.lock" >nul 2>&1
)

:: Check if emulator already running
tasklist /FI "IMAGENAME eq qemu-system-x86_64.exe" 2>nul | findstr /i "qemu" >nul
if %ERRORLEVEL% EQU 0 goto launch_app
tasklist /FI "IMAGENAME eq dnplayer.exe" 2>nul | findstr /i "dnplayer" >nul
if %ERRORLEVEL% EQU 0 goto launch_app
tasklist /FI "IMAGENAME eq MEmu.exe" 2>nul | findstr /i "MEmu" >nul
if %ERRORLEVEL% EQU 0 goto launch_app

set "TARGET_AVD=MovieBoxTV_LowSpec"
if not exist "%RUNTIME_DIR%\avd\MovieBoxTV_LowSpec.ini" (
    if exist "%USERPROFILE%\.android\avd\MovieBoxTV_PC.ini" set "TARGET_AVD=MovieBoxTV_PC"
)

if exist "%EMU_EXE%" (
    echo [*] Starting Low-Spec Android TV Runtime (%TARGET_AVD%)...
    :: Uses hw.gpu.mode from config.ini (auto or swiftshader_indirect fallback)
    start "" "%EMU_EXE%" -avd %TARGET_AVD% -no-snapshot -no-boot-anim -no-metrics
) else (
    if exist "C:\LDPlayer\LDPlayer9\dnplayer.exe" start "" "C:\LDPlayer\LDPlayer9\dnplayer.exe"
    if exist "D:\LDPlayer\LDPlayer9\dnplayer.exe" start "" "D:\LDPlayer\LDPlayer9\dnplayer.exe"
    if exist "C:\LDPlayer\LDPlayer4.0\dnplayer.exe" start "" "C:\LDPlayer\LDPlayer4.0\dnplayer.exe"
    if exist "C:\Program Files\Microvirt\MEmu\MEmu.exe" start "" "C:\Program Files\Microvirt\MEmu\MEmu.exe"
    if exist "C:\Program Files (x86)\Microvirt\MEmu\MEmu.exe" start "" "C:\Program Files (x86)\Microvirt\MEmu\MEmu.exe"
)

echo [*] Waiting for Android device...
"%ADB_EXE%" wait-for-device

:wait_loop
"%ADB_EXE%" shell getprop sys.boot_completed 2>nul | findstr "1" >nul
if %ERRORLEVEL% NEQ 0 (
    ping -n 2 127.0.0.1 >nul
    goto wait_loop
)

:: Auto-resume APK install if PC restarted right before APK was installed
"%ADB_EXE%" shell pm list packages 2>nul | findstr "com.community" >nul
if %ERRORLEVEL% NEQ 0 (
    if exist "%RUNTIME_DIR%\MovieBox.apk" (
        echo [*] Finishing first-time MovieBox APK installation...
        "%ADB_EXE%" install -r "%RUNTIME_DIR%\MovieBox.apk" >nul 2>&1
    ) else if exist "%SELF_DIR%\MovieBox.apk" (
        echo [*] Finishing first-time MovieBox APK installation...
        "%ADB_EXE%" install -r "%SELF_DIR%\MovieBox.apk" >nul 2>&1
    )
)

:: Max media volume + landscape orientation
"%ADB_EXE%" shell cmd media_session volume --stream 3 --set 15 >nul 2>&1
"%ADB_EXE%" shell cmd media_session volume --stream 1 --set 15 >nul 2>&1
"%ADB_EXE%" shell settings put system volume_music_speaker 15 >nul 2>&1
"%ADB_EXE%" shell settings put system accelerometer_rotation 0 >nul 2>&1
"%ADB_EXE%" shell settings put system user_rotation 1 >nul 2>&1

:launch_app
echo [*] Launching MovieBox app...
set "TARGET_PKG=com.community.oneroom"
"%ADB_EXE%" shell pm list packages 2>nul | findstr "com.community.mbox.tv" >nul
if %ERRORLEVEL% EQU 0 set "TARGET_PKG=com.community.mbox.tv"

"%ADB_EXE%" shell monkey -p %TARGET_PKG% -c android.intent.category.LAUNCHER 1 >nul 2>&1
powershell -NoProfile -Command "(New-Object -ComObject WScript.Shell).AppActivate('Android Emulator')" >nul 2>&1

set "PYW_EXE=%RUNTIME_DIR%\python\pythonw.exe"
if not exist "%PYW_EXE%" set "PYW_EXE=%SELF_DIR%\python\pythonw.exe"
if not exist "%PYW_EXE%" (
    for /f "delims=" %%P in ('where pythonw.exe 2^>nul') do (
        set "PYW_EXE=%%P"
        goto start_ctrl
    )
)

:start_ctrl
set "CTRL_PY=%SELF_DIR%\moviebox_controller.py"
if not exist "%CTRL_PY%" set "CTRL_PY=%RUNTIME_DIR%\moviebox_controller.py"

if exist "%PYW_EXE%" (
    if exist "%CTRL_PY%" (
        echo [*] Starting Smart Keyboard / Mouse / Fullscreen Controller...
        start "" "%PYW_EXE%" "%CTRL_PY%"
    )
)

echo.
echo [SUCCESS] MovieBox active! Keys: F/F11 Fullscreen | WASD/Arrows | L Audio | K Subtitles | R Fix Audio
ping -n 3 127.0.0.1 >nul
