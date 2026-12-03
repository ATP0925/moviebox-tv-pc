param(
    [string]$KitDir = $PSScriptRoot,
    [string]$RuntimeDir = "C:\MovieBoxTV_Runtime",
    [string]$DesktopDir = [Environment]::GetFolderPath("Desktop"),
    [switch]$Auto,
    [switch]$NoLaunch
)

$ErrorActionPreference = "Continue"
if ($KitDir.EndsWith("\")) { $KitDir = $KitDir.TrimEnd("\") }
if ($RuntimeDir.EndsWith("\")) { $RuntimeDir = $RuntimeDir.TrimEnd("\") }

function Write-Step($msg) { Write-Host "[*] $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "[+] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }

function Download-FileSafe($Url, $OutFile) {
    if ((Test-Path $OutFile) -and ((Get-Item $OutFile).Length -gt 10240)) {
        Write-Ok "Already downloaded: $(Split-Path $OutFile -Leaf)"
        return
    }
    Write-Step "Downloading $(Split-Path $OutFile -Leaf)..."
    $curlExe = "$env:SystemRoot\System32\curl.exe"
    if (Test-Path $curlExe) {
        & $curlExe -fL --retry 2 --connect-timeout 25 "$Url" -o "$OutFile"
        if ($LASTEXITCODE -eq 0) { return }
        Write-Warn "Retrying download..."
        & $curlExe -fLk --retry 2 --connect-timeout 25 "$Url" -o "$OutFile"
        if ($LASTEXITCODE -eq 0) { return }
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 3072
        $wc = New-Object System.Net.WebClient
        $wc.DownloadFile($Url, $OutFile)
        if ((Test-Path $OutFile) -and ((Get-Item $OutFile).Length -gt 10240)) { return }
    } catch {}
    throw "Failed to download: $Url"
}

function Expand-ZipFast($ZipPath, $DestDir) {
    New-Item -ItemType Directory -Force -Path $DestDir | Out-Null
    $tarExe = "$env:SystemRoot\System32\tar.exe"
    if (Test-Path $tarExe) {
        & $tarExe -xf "$ZipPath" -C "$DestDir" 2>$null
        if ($LASTEXITCODE -eq 0) { return }
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $DestDir)
}

function Find-MovieBoxApk {
    $searchDirs = @(
        $KitDir,
        $RuntimeDir,
        (Split-Path $KitDir -Parent),
        [Environment]::GetFolderPath("Desktop"),
        (Join-Path $env:USERPROFILE "Downloads")
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

    $patterns = @("*MovieBoxTV*.apk", "*MovieBox*.apk", "*.apk")
    foreach ($dir in $searchDirs) {
        foreach ($pat in $patterns) {
            $match = Get-ChildItem -Path $dir -Filter $pat -File -ErrorAction SilentlyContinue |
                     Where-Object { $_.Length -gt 5000000 } |
                     Sort-Object LastWriteTime -Descending |
                     Select-Object -First 1
            if ($match) { return $match.FullName }
        }
    }
    return $null
}

# 1. Inspect PC Specs
Write-Step "Inspecting PC hardware specs..."
$cs = Get-CimInstance Win32_ComputerSystem
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
$cores = [int]$cs.NumberOfLogicalProcessors
if ($cores -lt 2) { $cores = 2 }
$vtxReady = [bool]($cs.HypervisorPresent -or ($cpu.VirtualizationFirmwareEnabled -eq $true))
$driveLetter = $RuntimeDir.Substring(0, 1)
$freeGB = [math]::Round((Get-PSDrive $driveLetter).Free / 1GB, 1)

Write-Host "    RAM: $ramGB GB | CPU Threads: $cores | Free Disk (${driveLetter}:): $freeGB GB | Virtualization: $vtxReady"

# 2. Locate or download MovieBox APK
$apkPath = Find-MovieBoxApk
$localApkCopy = Join-Path $RuntimeDir "MovieBox.apk"
New-Item -ItemType Directory -Force -Path $RuntimeDir | Out-Null

if (-not $apkPath) {
    $apkUrl = "https://movieboxdl.in/files/MovieBox_v4.0.04.1119.03.apk"
    Download-FileSafe $apkUrl $localApkCopy
    $apkPath = $localApkCopy
} else {
    Write-Ok "Found APK: $apkPath"
    if ($apkPath -ne $localApkCopy) {
        Copy-Item $apkPath $localApkCopy -Force
        $apkPath = $localApkCopy
    }
}

# Sync helper files into RuntimeDir if KitDir differs
if ($KitDir -ne $RuntimeDir) {
    foreach ($f in @("moviebox_controller.py", "Launch_MovieBoxTV_Emulator.bat", "Launch_MovieBoxTV_Silent.vbs", "Clear_MovieBox_History.bat", "Create_Desktop_Shortcuts.ps1", "Launch_Direct.ps1", "Launch_Direct_Silent.vbs", "MovieBox_Direct_Server.ps1", "moviebox.ico")) {
        $src = Join-Path $KitDir $f
        if (Test-Path $src) { Copy-Item $src (Join-Path $RuntimeDir $f) -Force }
    }
}

# 3. Check if friend ALREADY uses a lightweight PC emulator (LDPlayer / MEmu)
$existingAdbCandidates = @(
    @{ Name = "LDPlayer 9"; Adb = "C:\LDPlayer\LDPlayer9\adb.exe"; Exe = "C:\LDPlayer\LDPlayer9\dnplayer.exe" },
    @{ Name = "LDPlayer 9 (D:)"; Adb = "D:\LDPlayer\LDPlayer9\adb.exe"; Exe = "D:\LDPlayer\LDPlayer9\dnplayer.exe" },
    @{ Name = "LDPlayer 4"; Adb = "C:\LDPlayer\LDPlayer4.0\adb.exe"; Exe = "C:\LDPlayer\LDPlayer4.0\dnplayer.exe" },
    @{ Name = "MEmu"; Adb = "C:\Program Files\Microvirt\MEmu\adb.exe"; Exe = "C:\Program Files\Microvirt\MEmu\MEmu.exe" },
    @{ Name = "MEmu (x86)"; Adb = "C:\Program Files (x86)\Microvirt\MEmu\adb.exe"; Exe = "C:\Program Files (x86)\Microvirt\MEmu\MEmu.exe" }
)
$foundThirdParty = $existingAdbCandidates | Where-Object { Test-Path $_.Adb } | Select-Object -First 1

if ($foundThirdParty) {
    Write-Ok "Detected lightweight emulator: $($foundThirdParty.Name)"
    $useExisting = $true
    if (-not $Auto) {
        $ans = Read-Host "Use $($foundThirdParty.Name) for MovieBox (Fastest for Low-Spec PC)? [Y/n]"
        if ($ans -match "^[Nn]") { $useExisting = $false }
    }
    if ($useExisting) {
        Write-Step "Starting $($foundThirdParty.Name) and installing MovieBox APK..."
        if (Test-Path $foundThirdParty.Exe) {
            Start-Process $foundThirdParty.Exe
        }
        $adb = $foundThirdParty.Adb
        for ($i = 0; $i -lt 45; $i++) {
            $devs = & $adb devices 2>$null | Select-String "device$"
            if ($devs) { break }
            Start-Sleep -Seconds 2
        }
        & $adb wait-for-device | Out-Null
        & $adb install -r "$apkPath"
        if ($LASTEXITCODE -ne 0) { throw "Failed to install APK into $($foundThirdParty.Name)" }
        & $adb shell cmd media_session volume --stream 3 --set 15 2>$null | Out-Null
        $pkgs = & $adb shell pm list packages com.community 2>$null
        $targetPkg = if ($pkgs -match "com\.community\.mbox\.tv") { "com.community.mbox.tv" } else { "com.community.oneroom" }
        & (Join-Path $RuntimeDir "Create_Desktop_Shortcuts.ps1") -AppDir $RuntimeDir -Mode Emulator -DesktopDir $DesktopDir
        if (-not $NoLaunch) {
            & $adb shell monkey -p $targetPkg -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
        }
        Write-Ok "Installed $targetPkg cleanly in $($foundThirdParty.Name)!"
        return
    }
}

# 4. Hardware checks for Custom Android Emulator
if ($freeGB -lt 6.5) {
    throw "Only $freeGB GB free on ${driveLetter}: (Android Emulator needs ~7 GB free)."
}
if (-not $vtxReady) {
    throw "CPU hardware virtualization (VT-x / SVM) is disabled."
}
if ($ramGB -lt 3.5) {
    if ($Auto) {
        throw "PC has $ramGB GB RAM (< 3.5 GB required for Android 11 Emulator)."
    }
    Write-Warn "PC has $ramGB GB RAM. Android 11 Emulator may lag under 4 GB RAM."
    $cont = Read-Host "Still try Emulator install anyway? [y/N]"
    if ($cont -notmatch "^[Yy]") { throw "User chose Direct Mode for low RAM." }
}

# 4.5 Brand-New PC Check: Microsoft Visual C++ 2015-2022 x64 Runtime
$cacheDir = Join-Path $RuntimeDir "_downloads"
New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null

if (-not (Test-Path "$env:SystemRoot\System32\vcruntime140.dll") -or -not (Test-Path "$env:SystemRoot\System32\msvcp140.dll")) {
    Write-Step "Installing Microsoft Visual C++ x64 Runtime (needed on brand-new Windows PC)..."
    $vcExe = Join-Path $cacheDir "vc_redist.x64.exe"
    try {
        Download-FileSafe "https://aka.ms/vs/17/release/vc_redist.x64.exe" $vcExe
        Start-Process $vcExe -ArgumentList "/install /quiet /norestart" -Verb RunAs -Wait -ErrorAction Stop
        Write-Ok "Visual C++ x64 Runtime installed."
    } catch {
        Write-Warn "Skipped optional system VC++ Redist install (emulator bundles local copy)."
    }
}

# 5. Install Portable Python (so moviebox_controller.py runs without pre-installed Python)

$pyExe = Join-Path $RuntimeDir "python\pythonw.exe"
if (-not (Test-Path $pyExe)) {
    $pyZip = Join-Path $cacheDir "python-embed.zip"
    Download-FileSafe "https://www.python.org/ftp/python/3.12.8/python-3.12.8-embed-amd64.zip" $pyZip
    Write-Step "Extracting portable Python 3.12..."
    Expand-ZipFast $pyZip (Join-Path $RuntimeDir "python")
    Write-Ok "Portable Python installed."
}

# 6. Install Portable JDK 17
$jdkDir = Join-Path $RuntimeDir "jdk-17"
$javaExe = Get-ChildItem -Path $jdkDir -Filter "java.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $javaExe) {
    $jdkZip = Join-Path $cacheDir "corretto-17.zip"
    Download-FileSafe "https://corretto.aws/downloads/latest/amazon-corretto-17-x64-windows-jdk.zip" $jdkZip
    Write-Step "Extracting JDK 17..."
    $jdkTmp = Join-Path $RuntimeDir "_jdk_tmp"
    if (Test-Path $jdkTmp) { Remove-Item $jdkTmp -Recurse -Force }
    Expand-ZipFast $jdkZip $jdkTmp
    $inner = Get-ChildItem $jdkTmp -Directory | Select-Object -First 1
    if (Test-Path $jdkDir) { Remove-Item $jdkDir -Recurse -Force }
    if ($inner) { Move-Item $inner.FullName $jdkDir } else { Move-Item $jdkTmp $jdkDir }
    if (Test-Path $jdkTmp) { Remove-Item $jdkTmp -Recurse -Force }
    $javaExe = Get-ChildItem -Path $jdkDir -Filter "java.exe" -Recurse | Select-Object -First 1
}
$jdkRoot = Split-Path (Split-Path $javaExe.FullName -Parent) -Parent
$env:JAVA_HOME = $jdkRoot
Write-Ok "JAVA_HOME = $jdkRoot"

# 7. Install Platform Tools
$adbExe = Join-Path $RuntimeDir "platform-tools\adb.exe"
if (-not (Test-Path $adbExe)) {
    $ptZip = Join-Path $cacheDir "platform-tools.zip"
    Download-FileSafe "https://dl.google.com/android/repository/platform-tools-latest-windows.zip" $ptZip
    Write-Step "Extracting Android Platform Tools..."
    Expand-ZipFast $ptZip $RuntimeDir
}
Write-Ok "ADB ready at $adbExe"

# 8. Install Command-Line Tools
$sdkManager = Join-Path $RuntimeDir "cmdline-tools\latest\bin\sdkmanager.bat"
$avdManager = Join-Path $RuntimeDir "cmdline-tools\latest\bin\avdmanager.bat"
if (-not (Test-Path $sdkManager)) {
    $cmdZip = Join-Path $cacheDir "cmdline-tools.zip"
    Download-FileSafe "https://dl.google.com/android/repository/commandlinetools-win-11076708_latest.zip" $cmdZip
    Write-Step "Extracting Android Command-Line Tools..."
    $cmdTmp = Join-Path $RuntimeDir "_cmd_tmp"
    if (Test-Path $cmdTmp) { Remove-Item $cmdTmp -Recurse -Force }
    Expand-ZipFast $cmdZip $cmdTmp
    New-Item -ItemType Directory -Force -Path (Join-Path $RuntimeDir "cmdline-tools") | Out-Null
    $latestDir = Join-Path $RuntimeDir "cmdline-tools\latest"
    if (Test-Path $latestDir) { Remove-Item $latestDir -Recurse -Force }
    Move-Item (Join-Path $cmdTmp "cmdline-tools") $latestDir
    Remove-Item $cmdTmp -Recurse -Force
}

$env:ANDROID_HOME = $RuntimeDir
$env:ANDROID_SDK_ROOT = $RuntimeDir
$env:ANDROID_AVD_HOME = Join-Path $RuntimeDir "avd"
New-Item -ItemType Directory -Force -Path $env:ANDROID_AVD_HOME | Out-Null

# 9. Install Emulator + Android 11 ARM-compatible Image
Write-Step "Accepting Android SDK licenses..."
$yesLines = ("y`r`n" * 25)
$yesLines | & $sdkManager "--sdk_root=$RuntimeDir" "--licenses" | Out-Null

Write-Step "Downloading Emulator & Low-Spec ARM-Compatible Android 11 Image (~1.4 GB)..."
& $sdkManager "--sdk_root=$RuntimeDir" "emulator" "system-images;android-30;google_apis_playstore;x86_64"
if ($LASTEXITCODE -ne 0) {
    throw "sdkmanager failed to install emulator/system-image."
}

if (-not $cs.HypervisorPresent) {
    try {
        & $sdkManager "--sdk_root=$RuntimeDir" "extras;google;Android_Emulator_Hypervisor_Driver" | Out-Null
        $aehdSilent = Join-Path $RuntimeDir "extras\google\Android_Emulator_Hypervisor_Driver\silent_install.bat"
        if (Test-Path $aehdSilent) {
            Write-Step "Installing Android Emulator Hypervisor Driver (Admin prompt may appear)..."
            Start-Process "cmd.exe" -ArgumentList "/c `"$aehdSilent`"" -Verb RunAs -Wait -ErrorAction Stop
        }
    } catch {
        Write-Warn "AEHD driver install was skipped or declined."
    }
}

# Verify Emulator Hardware Acceleration (AEHD / WHPX) on brand-new PC
$emuCheck = Join-Path $RuntimeDir "emulator\emulator-check.exe"
if (Test-Path $emuCheck) {
    $accelOut = (& $emuCheck accel 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        Write-Warn "Emulator hypervisor not active yet ($accelOut). Enabling Windows Hypervisor Platform..."
        try {
            Start-Process "dism.exe" -ArgumentList "/Online /Enable-Feature /FeatureName:HypervisorPlatform /All /NoRestart" -Verb RunAs -Wait -ErrorAction Stop
        } catch {}
        $null = (& $emuCheck accel 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw "Windows enabled Hypervisor/Virtualization support or requires UAC approval. Please RESTART the PC once (and verify BIOS VT-x/SVM is ON), then run this installer again."
        }
    }
    Write-Ok "Hardware acceleration verified usable."
}

# 10. Create & Tune Low-Spec AVD
Write-Step "Creating Low-Spec tuned AVD 'MovieBoxTV_LowSpec'..."
"no" | & $avdManager create avd -n "MovieBoxTV_LowSpec" -k "system-images;android-30;google_apis_playstore;x86_64" -d "pixel_5" --force

if ($ramGB -le 5.5) {
    $avdRam = 1536; $avdCores = 2; $avdHeap = 256; $avdW = 1280; $avdH = 720; $avdDpi = 160
} elseif ($ramGB -le 10.5) {
    $avdRam = 2048; $avdCores = [math]::Min(2, $cores); $avdHeap = 384; $avdW = 1280; $avdH = 720; $avdDpi = 160
} else {
    $avdRam = 4096; $avdCores = [math]::Min(4, $cores); $avdHeap = 512; $avdW = 1920; $avdH = 1080; $avdDpi = 240
}

$cfgPath = Join-Path $RuntimeDir "avd\MovieBoxTV_LowSpec.avd\config.ini"
$cfgLines = if (Test-Path $cfgPath) { Get-Content $cfgPath } else { @() }
$overrides = @{
    "abi.type"                        = "x86_64"
    "hw.cpu.arch"                     = "x86_64"
    "hw.cpu.ncore"                    = "$avdCores"
    "hw.ramSize"                      = "$avdRam"
    "vm.heapSize"                     = "$avdHeap"
    "hw.lcd.width"                    = "$avdW"
    "hw.lcd.height"                   = "$avdH"
    "hw.lcd.density"                  = "$avdDpi"
    "hw.initialOrientation"           = "landscape"
    "hw.gpu.enabled"                  = "yes"
    "hw.gpu.mode"                     = "auto"
    "hw.audioOutput"                  = "yes"
    "hw.audioInput"                   = "no"
    "hw.camera.back"                  = "none"
    "hw.camera.front"                 = "none"
    "hw.sensors.humidity"             = "no"
    "hw.sensors.pressure"             = "no"
    "hw.sensors.temperature"          = "no"
    "hw.sensors.light"                = "no"
    "hw.sensors.proximity"            = "no"
    "hw.dPad"                         = "yes"
    "hw.keyboard"                     = "yes"
    "disk.dataPartition.size"         = "8G"
    "fastboot.forceColdBoot"          = "yes"
    "firstboot.saveToLocalSnapshot"   = "no"
    "showDeviceFrame"                 = "no"
    "skin.name"                       = "${avdW}x${avdH}"
    "image.sysdir.1"                  = "system-images\android-30\google_apis_playstore\x86_64\"
}

$cfgMap = [ordered]@{}
foreach ($line in $cfgLines) {
    if ($line -match "^([^=]+)=(.*)$") { $cfgMap[$Matches[1].Trim()] = $Matches[2] }
}
foreach ($k in $overrides.Keys) { $cfgMap[$k] = $overrides[$k] }
$outLines = foreach ($k in $cfgMap.Keys) { "$k=$($cfgMap[$k])" }
Set-Content -Path $cfgPath -Value $outLines -Encoding ASCII

# 11. Boot Once to Install MovieBox APK + Max Audio
Write-Step "Booting Android TV runtime once to install MovieBox APK (~45-90s)..."
$emuExe = Join-Path $RuntimeDir "emulator\emulator.exe"
$emuProc = Start-Process $emuExe -ArgumentList "-avd MovieBoxTV_LowSpec -gpu auto -no-snapshot -no-boot-anim -no-metrics" -PassThru

for ($i = 0; $i -lt 90; $i++) {
    if ($emuProc.HasExited) {
        throw "Android Emulator failed to start (code $($emuProc.ExitCode))."
    }
    & $adbExe start-server 2>$null | Out-Null
    $booted = (& $adbExe shell getprop sys.boot_completed 2>$null) -join ""
    if ($booted.Trim() -eq "1") { break }
    Start-Sleep -Seconds 2
}

if (((& $adbExe shell getprop sys.boot_completed 2>$null) -join "").Trim() -ne "1") {
    throw "Emulator timed out booting."
}

Write-Step "Installing MovieBox APK & fixing audio volume..."
& $adbExe install -r "$apkPath"
if ($LASTEXITCODE -ne 0) {
    throw "APK install failed for $apkPath"
}
& $adbExe shell cmd media_session volume --stream 3 --set 15 2>$null | Out-Null
& $adbExe shell cmd media_session volume --stream 1 --set 15 2>$null | Out-Null
& $adbExe shell settings put system volume_music_speaker 15 2>$null | Out-Null
& $adbExe shell settings put system accelerometer_rotation 0 2>$null | Out-Null
& $adbExe shell settings put system user_rotation 1 2>$null | Out-Null

if (Test-Path $cacheDir) { Remove-Item $cacheDir -Recurse -Force -ErrorAction SilentlyContinue }

# Create Single Desktop Icon: MovieBox TV.lnk
& (Join-Path $RuntimeDir "Create_Desktop_Shortcuts.ps1") -AppDir $RuntimeDir -Mode Emulator -DesktopDir $DesktopDir

if (-not $NoLaunch) {
    $pkgs = & $adbExe shell pm list packages com.community 2>$null
    $targetPkg = if ($pkgs -match "com\.community\.mbox\.tv") { "com.community.mbox.tv" } else { "com.community.oneroom" }
    Write-Ok "Launching $targetPkg with Fullscreen + Mouse + Audio controller..."
    & $adbExe shell monkey -p $targetPkg -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
    $env:MOVIEBOX_ADB = $adbExe
    Start-Process $pyExe -ArgumentList "`"$(Join-Path $RuntimeDir 'moviebox_controller.py')`"" -WorkingDirectory $RuntimeDir
}
Write-Ok "Emulator setup finished!"
