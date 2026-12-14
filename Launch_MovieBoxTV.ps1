param(
    [switch]$Silent
)

$ErrorActionPreference = "Continue"
$SelfDir = $PSScriptRoot.TrimEnd("\")
$LauncherLog = Join-Path $SelfDir "launcher.log"
function Write-LaunchLog($Msg) {
    try { Add-Content -Path $LauncherLog -Value ("[" + (Get-Date -Format "yyyy-MM-dd HH:mm:ss") + "] " + $Msg) -Encoding UTF8 } catch {}
}

function Get-PhysicalScreenSize {
    try {
        $t = ("Win32.DpiLaunchScreen" -as [type])
        if (-not $t) {
            $sig = '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); [DllImport("user32.dll")] public static extern int GetSystemMetrics(int nIndex);'
            $t = Add-Type -MemberDefinition $sig -Name "DpiLaunchScreen" -Namespace "Win32" -PassThru -ErrorAction SilentlyContinue
        }
        if ($t) {
            $t::SetProcessDPIAware() | Out-Null
            return @{ W = $t::GetSystemMetrics(0); H = $t::GetSystemMetrics(1) }
        }
    } catch {}
    return @{ W = 1280; H = 720 }
}

$ExpectedApkSha = "D83B4A9D648DBB6AAB815EF0C6E3D4EDD7DE014D8816937334BC14BD55FA4D3D"

function Test-ValidMovieBoxApk($Path) {
    if (-not $Path -or -not (Test-Path $Path)) { return $false }
    $it = Get-Item $Path -ErrorAction SilentlyContinue
    if (-not $it -or $it.Length -lt 50000000) { return $false }
    try {
        $fs = [System.IO.File]::OpenRead($Path)
        $b1 = $fs.ReadByte(); $b2 = $fs.ReadByte()
        $fs.Close()
        if ($b1 -ne 0x50 -or $b2 -ne 0x4B) { return $false }
        $hash = (Get-FileHash -Path $Path -Algorithm SHA256).Hash
        return ($hash -eq $ExpectedApkSha)
    } catch { return $false }
}

function Show-UserError($Title, $Msg) {
    Write-Host "[!] $Title : $Msg" -ForegroundColor Red
    if ($Silent) {
        try {
            Add-Type -AssemblyName System.Windows.Forms
            [System.Windows.Forms.MessageBox]::Show($Msg, $Title, [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch {}
    } else {
        Read-Host "Press Enter to close"
    }
}

function Test-PortOpen($HostName, $Port, $TimeoutMs = 400) {
    try {
        $c = New-Object Net.Sockets.TcpClient
        $ar = $c.BeginConnect($HostName, $Port, $null, $null)
        $ok = $ar.AsyncWaitHandle.WaitOne($TimeoutMs, $false) -and $c.Connected
        $c.Close()
        return [bool]$ok
    } catch {
        return $false
    }
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  MovieBox TV - Low-Spec PC Emulator Launcher" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# 1. Resolve RuntimeDir cleanly
$RuntimeDir = $SelfDir
$candidates = @(
    $SelfDir,
    "C:\MovieBoxTV",
    "C:\MovieBoxTV\Runtime",
    "C:\MovieBoxTV_Runtime",
    (Join-Path $env:LOCALAPPDATA "MovieBoxTV"),
    (Join-Path $env:LOCALAPPDATA "MovieBoxTV\Runtime")
)
foreach ($cand in $candidates) {
    if ($cand -and (Test-Path (Join-Path $cand "platform-tools\adb.exe"))) {
        $RuntimeDir = $cand
        break
    }
}

$AdbExe = Join-Path $RuntimeDir "platform-tools\adb.exe"
$EmuExe = Join-Path $RuntimeDir "emulator\emulator.exe"
$AvdHome = Join-Path $RuntimeDir "avd"

if (Test-Path $AvdHome) { $env:ANDROID_AVD_HOME = $AvdHome }
$env:ANDROID_HOME = $RuntimeDir
$env:ANDROID_SDK_ROOT = $RuntimeDir

$IsThirdParty = $false
if (-not (Test-Path $AdbExe)) {
    $thirdParty = @(
        @{ Adb = "C:\LDPlayer\LDPlayer9\adb.exe"; Exe = "C:\LDPlayer\LDPlayer9\dnplayer.exe" },
        @{ Adb = "D:\LDPlayer\LDPlayer9\adb.exe"; Exe = "D:\LDPlayer\LDPlayer9\dnplayer.exe" },
        @{ Adb = "C:\LDPlayer\LDPlayer4.0\adb.exe"; Exe = "C:\LDPlayer\LDPlayer4.0\dnplayer.exe" },
        @{ Adb = "C:\Program Files\Microvirt\MEmu\adb.exe"; Exe = "C:\Program Files\Microvirt\MEmu\MEmu.exe" },
        @{ Adb = "C:\Program Files (x86)\Microvirt\MEmu\adb.exe"; Exe = "C:\Program Files (x86)\Microvirt\MEmu\MEmu.exe" }
    ) | Where-Object { Test-Path $_.Adb } | Select-Object -First 1

    if ($thirdParty) {
        $AdbExe = $thirdParty.Adb
        $ThirdPartyExe = $thirdParty.Exe
        $IsThirdParty = $true
    } else {
        $setupPath = Join-Path $SelfDir "Setup_LowSpec_Emulator.ps1"
        if (Test-Path $setupPath) {
            Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$setupPath`" -KitDir `"$SelfDir`" -RuntimeDir `"$SelfDir`" -Auto"
            exit 0
        }
        Show-UserError "MovieBox TV" "MovieBox Emulator runtime not found. Please run the installer first."
        exit 1
    }
}

$env:MOVIEBOX_ADB = $AdbExe

# 2. Find Pythonw + moviebox_controller.py
$PywExe = Join-Path $RuntimeDir "python\pythonw.exe"
if (-not (Test-Path $PywExe)) { $PywExe = Join-Path $SelfDir "python\pythonw.exe" }
if (-not (Test-Path $PywExe)) {
    $cmdPy = Get-Command pythonw.exe -ErrorAction SilentlyContinue
    if ($cmdPy) { $PywExe = $cmdPy.Source }
}
$CtrlPy = Join-Path $SelfDir "moviebox_controller.py"
if (-not (Test-Path $CtrlPy)) { $CtrlPy = Join-Path $RuntimeDir "moviebox_controller.py" }

# 3. Start Ad-Blocker Proxy + Smart Controller BEFORE booting emulator
if (-not (Test-PortOpen "127.0.0.1" 18765 300)) {
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "python*" -and $_.CommandLine -like "*moviebox_controller.py*" } | ForEach-Object {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
    }
    if ((Test-Path $PywExe) -and (Test-Path $CtrlPy)) {
        Write-Host "[*] Starting Ad-Blocker Proxy & Smart Controller..." -ForegroundColor Cyan
        Start-Process $PywExe -ArgumentList "`"$CtrlPy`"" -WorkingDirectory (Split-Path $CtrlPy -Parent) -WindowStyle Hidden
        for ($i = 0; $i -lt 15; $i++) {
            Start-Sleep -Milliseconds 200
            if (Test-PortOpen "127.0.0.1" 18765 250) { break }
        }
    }
}

$ProxyArgs = @()
if (Test-PortOpen "127.0.0.1" 18765 250) {
    $ProxyArgs = @("-http-proxy", "http://127.0.0.1:18765")
}

# 4. Detect if emulator is already running
$alreadyRunning = [bool](Get-Process -Name "qemu-system-x86_64","dnplayer","MEmu" -ErrorAction SilentlyContinue | Select-Object -First 1)

if (-not $alreadyRunning) {
    if ($IsThirdParty) {
        if ($ThirdPartyExe -and (Test-Path $ThirdPartyExe)) {
            Start-Process $ThirdPartyExe
        }
    } elseif (Test-Path $EmuExe) {
        # Locate AVD
        $TargetAvd = $null
        if (Test-Path (Join-Path $RuntimeDir "avd\MovieBoxTV_LowSpec.ini")) {
            $TargetAvd = "MovieBoxTV_LowSpec"
        } elseif (Test-Path (Join-Path $env:USERPROFILE ".android\avd\MovieBoxTV_PC.ini")) {
            $TargetAvd = "MovieBoxTV_PC"
        }

        if (-not $TargetAvd) {
            $setupPath = Join-Path $SelfDir "Setup_LowSpec_Emulator.ps1"
            if (Test-Path $setupPath) {
                Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$setupPath`" -KitDir `"$SelfDir`" -RuntimeDir `"$RuntimeDir`" -Auto"
                exit 0
            }
            Show-UserError "MovieBox TV" "Android TV Virtual Device (AVD) not found. Please run installer once."
            exit 1
        }

        # Clean stale locks when QEMU isn't running
        foreach ($avdDir in @(
            (Join-Path $RuntimeDir "avd\$TargetAvd.avd"),
            (Join-Path $env:USERPROFILE ".android\avd\$TargetAvd.avd")
        )) {
            if (Test-Path $avdDir) {
                Remove-Item (Join-Path $avdDir "multiinstance.lock") -Force -ErrorAction SilentlyContinue
                Remove-Item (Join-Path $avdDir "hardware-qemu.ini.lock") -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        # Pre-check hardware acceleration cleanly so user gets actionable guidance instead of a generic crash popup
        $emuCheck = Join-Path $RuntimeDir "emulator\emulator-check.exe"
        if (Test-Path $emuCheck) {
            $accelOut = (& $emuCheck accel 2>&1) -join "`n"
            if ($LASTEXITCODE -ne 0) {
                $sysInfoStr = (& systeminfo.exe 2>$null) -join "`n"
                $biosVtOff = ($accelOut -match "VT.*disabled|SVM.*disabled|not enabled in BIOS|virtualization.*disabled") -or ($sysInfoStr -match "Virtualization Enabled In Firmware:\s*No")
                if ($biosVtOff) {
                    $biosMsg = "CPU Virtualization (Intel VT-x / AMD SVM) is OFF in your BIOS, so Android Emulator cannot start yet.`n`n" +
                               "Steps:`n" +
                               "1) Restart PC and enter BIOS (F2 / F10 / Del)`n" +
                               "2) Turn ON: Intel Virtualization Technology (VT-x) or AMD SVM Mode`n" +
                               "3) Save & Exit, then double-click 'MovieBox TV' again.`n`n" +
                               "Click YES now to reboot straight into BIOS setup, or NO to do it manually."
                    if ($Silent) {
                        try {
                            Add-Type -AssemblyName System.Windows.Forms
                            $ans = [System.Windows.Forms.MessageBox]::Show($biosMsg, "MovieBox TV - Enable BIOS Virtualization", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
                            if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                                Start-Process "shutdown.exe" -ArgumentList "/r /fw /t 2" -Verb RunAs -ErrorAction SilentlyContinue
                            }
                        } catch {}
                    } else {
                        Write-Host "[!] $biosMsg" -ForegroundColor Yellow
                        Read-Host "Press Enter to close"
                    }
                    exit 1
                } else {
                    $rebMsg = "Windows Hypervisor / AEHD driver is not active yet. One PC restart is needed before Android Emulator can start.`n`nClick YES to restart PC now, or NO to restart later."
                    if ($Silent) {
                        try {
                            Add-Type -AssemblyName System.Windows.Forms
                            $ans = [System.Windows.Forms.MessageBox]::Show($rebMsg, "MovieBox TV - Restart PC Once", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Information)
                            if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                                Start-Process "shutdown.exe" -ArgumentList "/r /t 2" -ErrorAction SilentlyContinue
                            }
                        } catch {}
                    } else {
                        Write-Host "[!] $rebMsg" -ForegroundColor Yellow
                        Read-Host "Press Enter to close"
                    }
                    exit 1
                }
            }
        }

        # Adapt AVD display & RAM cleanly to current PC screen & RAM so it fits any screen without glitching
        $cfgPath = Join-Path $RuntimeDir "avd\$TargetAvd.avd\config.ini"
        $emuUserIni = Join-Path $RuntimeDir "avd\$TargetAvd.avd\emulator-user.ini"
        $phys = Get-PhysicalScreenSize
        $csInfo = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
        $hostRamGB = if ($csInfo) { [math]::Round($csInfo.TotalPhysicalMemory / 1GB, 1) } else { 8 }
        if (Test-Path $cfgPath) {
            $rawCfg0 = Get-Content $cfgPath -Raw -ErrorAction SilentlyContinue
            if ($rawCfg0) {
                $wantW = if ($hostRamGB -le 10.5 -or $phys.W -lt 1600 -or $phys.H -lt 900) { 1280 } else { 1920 }
                $wantH = if ($wantW -eq 1280) { 720 } else { 1080 }
                $wantDpi = if ($wantW -eq 1280) { 160 } else { 240 }
                $wantRam = if ($hostRamGB -le 10.5) { 1536 } else { 3072 }
                $upd = $rawCfg0 -replace "hw\.lcd\.width=[^\r\n]+", "hw.lcd.width=$wantW" `
                                -replace "hw\.lcd\.height=[^\r\n]+", "hw.lcd.height=$wantH" `
                                -replace "hw\.lcd\.density=[^\r\n]+", "hw.lcd.density=$wantDpi" `
                                -replace "skin\.name=[^\r\n]+", "skin.name=${wantW}x${wantH}" `
                                -replace "hw\.ramSize=[^\r\n]+", "hw.ramSize=$wantRam"
                if ($upd -ne $rawCfg0) { Set-Content $cfgPath -Value $upd -Encoding ASCII }
            }
        }
        Set-Content -Path $emuUserIni -Value @("window.x = 0", "window.y = 0", "window.scale = -1.000000", "resizable.config.id = -1", "posture = 0") -Encoding ASCII

        $emuOutLog = Join-Path $RuntimeDir "emulator_launch_out.log"
        $emuErrLog = Join-Path $RuntimeDir "emulator_launch.log"
        Write-Host "[*] Launching Android TV Emulator ($TargetAvd)..." -ForegroundColor Cyan

        # Always prefer hardware/auto GPU first (prevents black screens in packed apps); fallback cleanly on early exit
        $gpuTryList = @("auto", "host", "swangle", "swiftshader_indirect")
        $launchedOk = $false
        $usedGpu = "auto"
        foreach ($gpuOverride in $gpuTryList) {
            if ($gpuOverride -eq "swiftshader_indirect") {
                Write-Host "[!] Retrying with software GPU fallback ($gpuOverride)..." -ForegroundColor Yellow
            }
            $argList = @("-avd", $TargetAvd, "-gpu", $gpuOverride, "-dns-server", "94.140.14.14,94.140.15.15", "-no-snapshot", "-no-boot-anim", "-no-metrics", "-no-passive-gps") + $ProxyArgs
            $emuProc = Start-Process $EmuExe -ArgumentList $argList -RedirectStandardOutput $emuOutLog -RedirectStandardError $emuErrLog -PassThru
            Start-Sleep -Seconds 5
            if (-not $emuProc.HasExited) {
                $launchedOk = $true
                $usedGpu = $gpuOverride
                break
            }
        }
        if ($launchedOk -and (Test-Path $cfgPath)) {
            $rawCfg = Get-Content $cfgPath -Raw -ErrorAction SilentlyContinue
            if ($rawCfg -and ($rawCfg -match "hw\.gpu\.mode=") -and ($rawCfg -notmatch "hw\.gpu\.mode=$usedGpu")) {
                ($rawCfg -replace "hw\.gpu\.mode=[^\r\n]+", "hw.gpu.mode=$usedGpu") | Set-Content $cfgPath -Encoding ASCII
            }
        }

        if (-not $launchedOk) {
            $outHints = if (Test-Path $emuOutLog) { (Get-Content $emuOutLog -ErrorAction SilentlyContinue | Select-String "ERROR|FAIL|accel|VT-x|SVM" | Select-Object -Last 5) -join "`n" } else { "" }
            $errHints = if (Test-Path $emuErrLog) { ((Get-Content $emuErrLog -Tail 5 -ErrorAction SilentlyContinue) -join "`n").Trim() } else { "" }
            $errHint = @($outHints, $errHints) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1
            if (-not $errHint) { $errHint = "Emulator exited immediately. Check if BIOS Virtualization (VT-x/SVM) is ON or restart PC once." }
            Show-UserError "MovieBox TV Emulator Error" "Emulator failed to start.`n`n$errHint"
            exit 1
        }
    }

    # 5. Wait for Android boot completion cleanly (max 150s)
    Write-Host "[*] Waiting for Android boot..." -ForegroundColor Cyan
    & $AdbExe start-server 2>$null | Out-Null
    $bootReady = $false
    for ($i = 0; $i -lt 75; $i++) {
        $bootProp = (& $AdbExe shell getprop sys.boot_completed 2>$null) -join ""
        if ($bootProp.Trim() -eq "1") {
            $bootReady = $true
            break
        }
        Start-Sleep -Seconds 2
    }

    if (-not $bootReady) {
        Show-UserError "MovieBox TV" "Android Emulator took too long to boot. Please close emulator and try again."
        exit 1
    }

    # 5b. Wait for Android PackageManager, Storage & WindowManager to settle before installing/locking orientation
    for ($w = 0; $w -lt 30; $w++) {
        $pkgSvc = (& $AdbExe shell service check package 2>$null) -join ""
        $winSvc = (& $AdbExe shell service check window 2>$null) -join ""
        $sdTest = (& $AdbExe shell ls /sdcard 2>$null)
        if (($pkgSvc -match "found") -and ($winSvc -match "found") -and ($LASTEXITCODE -eq 0)) { break }
        Start-Sleep -Seconds 1
    }

    # 6. Auto-resume / verify genuine Green MovieBox APK (D83B4A9D...)
    & $AdbExe shell settings put global verifier_verify_adb_installs 0 2>$null | Out-Null
    & $AdbExe shell settings put global package_verifier_enable 0 2>$null | Out-Null
    $pkgs = (& $AdbExe shell pm list packages com.community 2>$null) -join "`n"
    if ($pkgs -notmatch "com\.community\.oneroom") {
        $apkCand = @((Join-Path $RuntimeDir "MovieBox.apk"), (Join-Path $SelfDir "MovieBox.apk")) | Where-Object { Test-ValidMovieBoxApk $_ } | Select-Object -First 1
        if (-not $apkCand) {
            $apkDest = Join-Path $RuntimeDir "MovieBox.apk"
            Write-Host "[*] Downloading Genuine MovieBox APK (~68 MB)..." -ForegroundColor Cyan
            Write-LaunchLog "Downloading MovieBox.apk to $apkDest"
            & "$env:SystemRoot\System32\curl.exe" -fL --retry 2 --connect-timeout 25 "https://movieboxdl.in/files/MovieBox_v4.0.04.1119.03.apk" -o "$apkDest.part" 2>$null
            if ($LASTEXITCODE -ne 0) {
                & "$env:SystemRoot\System32\curl.exe" -fLk --retry 2 --connect-timeout 25 "https://movieboxdl.in/files/MovieBox_v4.0.04.1119.03.apk" -o "$apkDest.part" 2>$null
            }
            if ((Test-Path "$apkDest.part") -and ((Get-Item "$apkDest.part").Length -ge 50000000)) {
                Move-Item "$apkDest.part" $apkDest -Force
                $apkCand = $apkDest
            }
        }
        if ($apkCand) {
            Write-Host "[*] Installing MovieBox APK..." -ForegroundColor Cyan
            for ($instTry = 1; $instTry -le 3; $instTry++) {
                $instOut = (& $AdbExe install -r -g "$apkCand" 2>&1) -join "`n"
                Write-LaunchLog "adb install attempt $instTry : $instOut"
                if ($LASTEXITCODE -eq 0 -or $instOut -match "Success") { break }
                Start-Sleep -Seconds 4
            }
            $pkgs = (& $AdbExe shell pm list packages com.community 2>$null) -join "`n"
            if ($pkgs -notmatch "com\.community\.oneroom") {
                Show-UserError "MovieBox TV APK Error" "Failed to install MovieBox APK inside emulator.`n`n$instOut"
                exit 1
            }
        }
    }

    # 7. Apply AdGuard Private DNS + disable popunder browser & crashing/noisy bloat once if enabled + silence notifications + max volume
    $enabledPkgs = (& $AdbExe shell pm list packages -e 2>$null) -join "`n"
    $didDisable = $false
    $bloatList = @(
        "com.android.chrome", "org.chromium.webview_shell",
        "com.google.android.gms", "com.android.vending", "com.google.android.googlequicksearchbox",
        "com.google.android.youtube", "com.google.android.apps.maps", "com.google.android.gm",
        "com.google.android.apps.photos", "com.google.android.apps.docs", "com.google.android.videos",
        "com.google.android.music", "com.google.android.apps.tachyon", "com.google.android.apps.wellbeing",
        "com.google.android.apps.messaging", "com.android.dialer", "com.google.android.calendar",
        "com.google.android.contacts", "com.google.android.setupwizard"
    )
    foreach ($bloatPkg in $bloatList) {
        if ($enabledPkgs -match [regex]::Escape($bloatPkg)) {
            & $AdbExe shell pm disable-user --user 0 $bloatPkg 2>$null | Out-Null
            $didDisable = $true
        }
    }
    if ($didDisable) { & $AdbExe shell sync 2>$null | Out-Null }
    & $AdbExe shell settings put global heads_up_notifications_enabled 0 2>$null | Out-Null
    & $AdbExe shell settings put global zen_mode 2 2>$null | Out-Null
    & $AdbExe shell settings put global adb_notify 0 2>$null | Out-Null
    & $AdbExe shell settings put secure show_ime_with_hard_keyboard 0 2>$null | Out-Null
    & $AdbExe shell cmd notification set_dnd on 2>$null | Out-Null
    & $AdbExe shell settings delete global http_proxy 2>$null | Out-Null
    if (Test-PortOpen "dns.adguard-dns.com" 853 1500) {
        & $AdbExe shell settings put global private_dns_mode hostname 2>$null | Out-Null
        & $AdbExe shell settings put global private_dns_specifier dns.adguard-dns.com 2>$null | Out-Null
    } else {
        & $AdbExe shell settings put global private_dns_mode off 2>$null | Out-Null
    }
    & $AdbExe shell cmd media_session volume --stream 3 --set 15 2>$null | Out-Null
    & $AdbExe shell cmd media_session volume --stream 1 --set 15 2>$null | Out-Null
    & $AdbExe shell settings put system volume_music_speaker 15 2>$null | Out-Null
}

# 7b. Always lock Android to upright Landscape (ROTATION_0) and ignore portrait orientation requests
& $AdbExe shell cmd window set-fix-to-user-rotation enabled 2>$null | Out-Null
& $AdbExe shell cmd window set-user-rotation lock 0 2>$null | Out-Null
& $AdbExe shell settings put system accelerometer_rotation 0 2>$null | Out-Null
& $AdbExe shell settings put system user_rotation 0 2>$null | Out-Null

# 8. Launch MovieBox App cleanly and verify it stays focused
$pkgsNow = (& $AdbExe shell pm list packages com.community 2>$null) -join "`n"
if ($pkgsNow -notmatch "com\.community") {
    Show-UserError "MovieBox TV" "MovieBox app is not installed inside emulator. Check internet and double-click MovieBox TV again, or re-run installer."
    exit 1
}
$targetPkg = if ($pkgsNow -match "com\.community\.mbox\.tv") { "com.community.mbox.tv" } else { "com.community.oneroom" }

Write-Host "[*] Launching $targetPkg ..." -ForegroundColor Cyan
if ($alreadyRunning) {
    & $AdbExe shell am force-stop $targetPkg 2>$null | Out-Null
    Start-Sleep -Milliseconds 400
}

for ($attempt = 0; $attempt -lt 3; $attempt++) {
    if ($targetPkg -eq "com.community.oneroom") {
        & $AdbExe shell am start -W -n "com.community.oneroom/com.community.oneroom.c.a" 2>$null | Out-Null
    } else {
        & $AdbExe shell monkey -p $targetPkg -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
    }
    $focusedOk = $false
    for ($chk = 0; $chk -lt 10; $chk++) {
        Start-Sleep -Seconds 1
        $winDump = (& $AdbExe shell dumpsys window 2>$null | Select-String "mCurrentFocus|mFocusedApp|mRotation=") -join "`n"
        if ($winDump -match "mRotation=[^0]") {
            & $AdbExe shell cmd window set-fix-to-user-rotation enabled 2>$null | Out-Null
            & $AdbExe shell cmd window set-user-rotation lock 0 2>$null | Out-Null
            & $AdbExe shell settings put system user_rotation 0 2>$null | Out-Null
        }
        if ($winDump -match [regex]::Escape($targetPkg)) {
            $focusedOk = $true
            if ($chk -ge 2 -and ($winDump -match "mCurrentFocus=.*" + [regex]::Escape($targetPkg))) { break }
        }
    }
    if ($focusedOk) { break }
    & $AdbExe shell monkey -p $targetPkg -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
}

# Activate Emulator window & start controller if somehow closed
try { (New-Object -ComObject WScript.Shell).AppActivate("Android Emulator") | Out-Null } catch {}

if (-not (Test-PortOpen "127.0.0.1" 18765 250)) {
    if ((Test-Path $PywExe) -and (Test-Path $CtrlPy)) {
        Start-Process $PywExe -ArgumentList "`"$CtrlPy`"" -WorkingDirectory (Split-Path $CtrlPy -Parent) -WindowStyle Hidden
    }
}

Write-Host "[+] MovieBox TV launched cleanly!" -ForegroundColor Green
if (-not $Silent) { Start-Sleep -Seconds 2 }
