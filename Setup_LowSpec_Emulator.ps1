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

function Download-FileSafe($Url, $OutFile, [int64]$MinBytes = 10240) {
    if ((Test-Path $OutFile) -and ((Get-Item $OutFile).Length -ge $MinBytes)) {
        Write-Ok "Already ready: $(Split-Path $OutFile -Leaf)"
        return
    }
    Write-Step "Downloading $(Split-Path $OutFile -Leaf)..."
    $partFile = "$OutFile.part"
    Remove-Item $partFile -Force -ErrorAction SilentlyContinue
    $curlExe = "$env:SystemRoot\System32\curl.exe"
    if (Test-Path $curlExe) {
        & $curlExe -fL --retry 2 --connect-timeout 25 "$Url" -o "$partFile"
        if ($LASTEXITCODE -eq 0 -and (Test-Path $partFile) -and ((Get-Item $partFile).Length -ge $MinBytes)) {
            Move-Item $partFile $OutFile -Force
            return
        }
        Write-Warn "Retrying download..."
        & $curlExe -fLk --retry 2 --connect-timeout 25 "$Url" -o "$partFile"
        if ($LASTEXITCODE -eq 0 -and (Test-Path $partFile) -and ((Get-Item $partFile).Length -ge $MinBytes)) {
            Move-Item $partFile $OutFile -Force
            return
        }
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 3072
        $wc = New-Object System.Net.WebClient
        $wc.DownloadFile($Url, $partFile)
        if ((Test-Path $partFile) -and ((Get-Item $partFile).Length -ge $MinBytes)) {
            Move-Item $partFile $OutFile -Force
            return
        }
    } catch {}
    Remove-Item $partFile -Force -ErrorAction SilentlyContinue
    throw "Failed to download: $Url"
}

function Expand-ZipFast($ZipPath, $DestDir) {
    New-Item -ItemType Directory -Force -Path $DestDir | Out-Null
    $tarExe = "$env:SystemRoot\System32\tar.exe"
    if (Test-Path $tarExe) {
        & $tarExe -xf "$ZipPath" -C "$DestDir" 2>$null
        if ($LASTEXITCODE -eq 0) { return }
    }
    Expand-Archive -Path $ZipPath -DestinationPath $DestDir -Force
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

function Find-MovieBoxApk {
    $searchDirs = @(
        $RuntimeDir,
        $KitDir,
        (Split-Path $KitDir -Parent),
        [Environment]::GetFolderPath("Desktop"),
        (Join-Path $env:USERPROFILE "Downloads")
    ) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

    $patterns = @("MovieBox.apk", "*MovieBoxTV*.apk", "*MovieBox*.apk", "*.apk")
    foreach ($dir in $searchDirs) {
        foreach ($pat in $patterns) {
            $matches = Get-ChildItem -Path $dir -Filter $pat -File -ErrorAction SilentlyContinue |
                       Where-Object { $_.Length -ge 50000000 } |
                       Sort-Object LastWriteTime -Descending
            foreach ($m in $matches) {
                if (Test-ValidMovieBoxApk $m.FullName) { return $m.FullName }
            }
        }
    }
    return $null
}

function Get-PhysicalScreenSize {
    try {
        $t = ("Win32.DpiScreenHelper" -as [type])
        if (-not $t) {
            $sig = '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); [DllImport("user32.dll")] public static extern int GetSystemMetrics(int nIndex);'
            $t = Add-Type -MemberDefinition $sig -Name "DpiScreenHelper" -Namespace "Win32" -PassThru -ErrorAction SilentlyContinue
        }
        if ($t) {
            $t::SetProcessDPIAware() | Out-Null
            return @{ W = $t::GetSystemMetrics(0); H = $t::GetSystemMetrics(1) }
        }
    } catch {}
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        return @{ W = $b.Width; H = $b.Height }
    } catch {}
    return @{ W = 1280; H = 720 }
}

function Set-AvdConfigKeys($CfgPath, $Updates) {
    $cfgLines = if (Test-Path $CfgPath) { Get-Content $CfgPath } else { @() }
    $cfgMap = [ordered]@{}
    foreach ($line in $cfgLines) {
        if ($line -match "^([^=]+)=(.*)$") { $cfgMap[$Matches[1].Trim()] = $Matches[2] }
    }
    foreach ($k in $Updates.Keys) { $cfgMap[$k] = $Updates[$k] }
    $outLines = foreach ($k in $cfgMap.Keys) { "$k=$($cfgMap[$k])" }
    Set-Content -Path $CfgPath -Value $outLines -Encoding ASCII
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

Write-Host "    RAM: $ramGB GB | CPU Threads: $cores | Free Disk (${driveLetter}:): $freeGB GB | WMI Virtualization: $vtxReady (will verify via AEHD/emulator-check)"

# 2. Locate or download exact Official Green MovieBox APK (v4.0.04.1119.03)
$apkPath = Find-MovieBoxApk
$localApkCopy = Join-Path $RuntimeDir "MovieBox.apk"
New-Item -ItemType Directory -Force -Path $RuntimeDir | Out-Null

if (-not $apkPath) {
    if (Test-Path $localApkCopy) { Remove-Item $localApkCopy -Force -ErrorAction SilentlyContinue }
    $apkUrl = "https://movieboxdl.in/files/MovieBox_v4.0.04.1119.03.apk"
    Download-FileSafe $apkUrl $localApkCopy 50000000
    if (-not (Test-ValidMovieBoxApk $localApkCopy)) {
        Remove-Item $localApkCopy -Force -ErrorAction SilentlyContinue
        throw "Downloaded MovieBox APK failed verification. Check internet connection and retry."
    }
    $apkPath = $localApkCopy
} else {
    Write-Ok "Verified Genuine MovieBox APK: $apkPath"
    if ($apkPath -ne $localApkCopy) {
        Copy-Item $apkPath $localApkCopy -Force
        $apkPath = $localApkCopy
    }
}

# Sync helper files into RuntimeDir if KitDir differs
if ($KitDir -ne $RuntimeDir) {
    foreach ($f in @("moviebox_controller.py", "Launch_MovieBoxTV.ps1", "Launch_MovieBoxTV_Emulator.bat", "Launch_MovieBoxTV_Silent.vbs", "Clear_MovieBox_History.bat", "Update_MovieBoxTV.bat", "Create_Desktop_Shortcuts.ps1", "moviebox.ico")) {
        $src = Join-Path $KitDir $f
        if (Test-Path $src) { Copy-Item $src (Join-Path $RuntimeDir $f) -Force }
    }
}

# 3. Check if friend already has a lightweight third-party emulator (optional speedup)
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
        & $adb shell settings put global private_dns_mode hostname 2>$null | Out-Null
        & $adb shell settings put global private_dns_specifier dns.adguard-dns.com 2>$null | Out-Null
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

# 4. Hardware checks before building built-in Google Android Emulator from zero
if ($freeGB -lt 6.5) {
    throw "Only $freeGB GB free on ${driveLetter}:. Built-in Android Emulator needs at least 7 GB free space."
}
if ($ramGB -lt 3.5) {
    if ($Auto) {
        throw "PC has only $ramGB GB RAM. Android 11 Emulator needs at least 4 GB RAM (3.5 GB minimum)."
    }
    Write-Warn "PC has $ramGB GB RAM. Android 11 Emulator may lag under 4 GB RAM."
    $cont = Read-Host "Still try Emulator install anyway? [y/N]"
    if ($cont -notmatch "^[Yy]") { throw "Cancelled due to low RAM ($ramGB GB)." }
}
if (-not $vtxReady) {
    Write-Warn "WMI reported Virtualization=$vtxReady (this is often a Windows WMI false-negative). Continuing to test real hardware with Google AEHD / emulator-check..."
}

# 5. Download Lightweight Components Needed From Zero (Zero Pre-Installed Tools Required)
$cacheDir = Join-Path $RuntimeDir "_downloads"
New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null

# Ensure %USERPROFILE%\.android\repositories.cfg exists so sdkmanager runs cleanly on blank PCs
$dotAndroid = Join-Path $env:USERPROFILE ".android"
New-Item -ItemType Directory -Force -Path $dotAndroid | Out-Null
$repoCfg = Join-Path $dotAndroid "repositories.cfg"
if (-not (Test-Path $repoCfg)) { Set-Content -Path $repoCfg -Value "" -Encoding ASCII }

$needVcRedist = (-not (Test-Path "$env:SystemRoot\System32\vcruntime140.dll")) -or (-not (Test-Path "$env:SystemRoot\System32\msvcp140.dll"))
$vcExe = Join-Path $cacheDir "vc_redist.x64.exe"
if ($needVcRedist) {
    try {
        Download-FileSafe "https://aka.ms/vs/17/release/vc_redist.x64.exe" $vcExe
    } catch {
        Write-Warn "Could not pre-fetch VC++ Redistributable (emulator bundles local copy)."
        $needVcRedist = $false
    }
}

# 5b. Portable Python 3.12 embed (~10 MB)
$pyExe = Join-Path $RuntimeDir "python\pythonw.exe"
if (-not (Test-Path $pyExe)) {
    $pyZip = Join-Path $cacheDir "python-embed.zip"
    Download-FileSafe "https://www.python.org/ftp/python/3.12.8/python-3.12.8-embed-amd64.zip" $pyZip
    Write-Step "Extracting portable Python 3.12..."
    Expand-ZipFast $pyZip (Join-Path $RuntimeDir "python")
    Write-Ok "Portable Python installed."
}

# 6. Portable JDK 17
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
    Start-Sleep -Milliseconds 300
    if ($inner) { Move-Item $inner.FullName $jdkDir } else { Move-Item $jdkTmp $jdkDir }
    if (Test-Path $jdkTmp) { Remove-Item $jdkTmp -Recurse -Force -ErrorAction SilentlyContinue }
    $javaExe = Get-ChildItem -Path $jdkDir -Filter "java.exe" -Recurse | Select-Object -First 1
}
$jdkRoot = Split-Path (Split-Path $javaExe.FullName -Parent) -Parent
$env:JAVA_HOME = $jdkRoot
Write-Ok "JAVA_HOME = $jdkRoot"

# 7. Platform Tools (adb.exe)
$adbExe = Join-Path $RuntimeDir "platform-tools\adb.exe"
if (-not (Test-Path $adbExe)) {
    $ptZip = Join-Path $cacheDir "platform-tools.zip"
    Download-FileSafe "https://dl.google.com/android/repository/platform-tools-latest-windows.zip" $ptZip
    Write-Step "Extracting Android Platform Tools..."
    Expand-ZipFast $ptZip $RuntimeDir
}
Write-Ok "ADB ready at $adbExe"

# 8. Command-Line Tools (sdkmanager / avdmanager)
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
    Remove-Item $cmdTmp -Recurse -Force -ErrorAction SilentlyContinue
}

$env:ANDROID_HOME = $RuntimeDir
$env:ANDROID_SDK_ROOT = $RuntimeDir
$env:ANDROID_AVD_HOME = Join-Path $RuntimeDir "avd"
New-Item -ItemType Directory -Force -Path $env:ANDROID_AVD_HOME | Out-Null

# 9. Download Google Android Emulator + Android 11 ARM-Compatible System Image
Write-Step "Accepting Android SDK licenses..."
$yesLines = ("y`r`n" * 25)
$yesLines | & $sdkManager "--sdk_root=$RuntimeDir" "--licenses" | Out-Null

Write-Step "Downloading Built-In Android Emulator & Android 11 System Image (~1.4 GB)..."
Write-Host "    (No pre-installed emulator needed - downloading everything cleanly into $RuntimeDir)"
& $sdkManager "--sdk_root=$RuntimeDir" "emulator" "system-images;android-30;google_apis_playstore;x86_64"
if ($LASTEXITCODE -ne 0) {
    throw "sdkmanager failed to download emulator/system-image. Check internet stability and retry."
}

$needAehd = -not $cs.HypervisorPresent
$aehdSilent = ""
if ($needAehd) {
    $aehdDir = Join-Path $RuntimeDir "extras\google\Android_Emulator_Hypervisor_Driver"
    $aehdSilent = Join-Path $aehdDir "silent_install.bat"
    if (-not (Test-Path $aehdSilent)) {
        & $sdkManager "--sdk_root=$RuntimeDir" "extras;google;Android_Emulator_Hypervisor_Driver" 2>$null | Out-Null
    }
    if (-not (Test-Path $aehdSilent)) {
        try {
            $aehdZip = Join-Path $cacheDir "aehd-windows.zip"
            Download-FileSafe "https://github.com/google/android-emulator-hypervisor-driver/releases/download/v2.2/aehd-windows_v2_2_0.zip" $aehdZip
            Write-Step "Extracting Google Android Emulator Hypervisor Driver (AEHD v2.2)..."
            Expand-ZipFast $aehdZip $aehdDir
        } catch {
            Write-Warn "Could not download standalone AEHD driver; will use Windows Hypervisor Platform."
        }
    }
    if (-not (Test-Path $aehdSilent)) { $needAehd = $false }
}

# 9b. Combine VC++ & AEHD Admin steps into a SINGLE UAC prompt on blank PCs
if ($needVcRedist -or $needAehd) {
    $adminScript = Join-Path $cacheDir "install_sys_prereqs.cmd"
    $lines = @("@echo off")
    if ($needVcRedist -and (Test-Path $vcExe)) {
        $lines += "echo [*] Installing Microsoft Visual C++ x64 Runtime..."
        $lines += "`"$vcExe`" /install /quiet /norestart"
    }
    if ($needAehd -and (Test-Path $aehdSilent)) {
        $lines += "echo [*] Installing Android Emulator Hypervisor Driver (AEHD)..."
        $lines += "call `"$aehdSilent`""
    }
    Set-Content -Path $adminScript -Value $lines -Encoding ASCII
    Write-Step "Installing Windows runtime/hypervisor driver (click YES once if Windows asks Admin permission)..."
    try {
        Start-Process "cmd.exe" -ArgumentList "/c `"$adminScript`"" -Verb RunAs -Wait -ErrorAction Stop
    } catch {
        Write-Warn "Admin permission skipped; continuing with available runtime."
    }
}

# 10. Create & Tune Low-Spec AVD BEFORE acceleration verification so shortcut works cleanly
$avdIni = Join-Path $env:ANDROID_AVD_HOME "MovieBoxTV_LowSpec.ini"
if (-not (Test-Path $avdIni)) {
    Write-Step "Creating Low-Spec tuned AVD 'MovieBoxTV_LowSpec'..."
    "no" | & $avdManager create avd -n "MovieBoxTV_LowSpec" -k "system-images;android-30;google_apis_playstore;x86_64" -d "pixel_5" --force
} else {
    Write-Ok "AVD 'MovieBoxTV_LowSpec' already exists; preserving app data & applying tuning..."
}

$phys = Get-PhysicalScreenSize
$physW = [int]$phys.W; $physH = [int]$phys.H
Write-Ok "Detected physical screen: ${physW}x${physH} | Host RAM: $ramGB GB"
if ($ramGB -le 10.5 -or $physW -lt 1600 -or $physH -lt 900) {
    $avdRam = 1536; $avdCores = [math]::Min(2, $cores); $avdHeap = 256; $avdW = 1280; $avdH = 720; $avdDpi = 160
} else {
    $avdRam = 3072; $avdCores = [math]::Min(4, $cores); $avdHeap = 512; $avdW = 1920; $avdH = 1080; $avdDpi = 240
}

$emuUserIni = Join-Path $RuntimeDir "avd\MovieBoxTV_LowSpec.avd\emulator-user.ini"
Set-Content -Path $emuUserIni -Value @("window.x = 0", "window.y = 0", "window.scale = -1.000000", "resizable.config.id = -1", "posture = 0") -Encoding ASCII

$cfgPath = Join-Path $RuntimeDir "avd\MovieBoxTV_LowSpec.avd\config.ini"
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
Set-AvdConfigKeys $cfgPath $overrides

# Create Desktop Icon NOW so even if a Windows Hypervisor reboot is needed, the icon is already on Desktop!
& (Join-Path $RuntimeDir "Create_Desktop_Shortcuts.ps1") -AppDir $RuntimeDir -Mode Emulator -DesktopDir $DesktopDir

# Verify Emulator Hardware Acceleration (AEHD / WHPX) directly via Google's tool + systeminfo
$emuCheck = Join-Path $RuntimeDir "emulator\emulator-check.exe"
if (Test-Path $emuCheck) {
    $accelOut = (& $emuCheck accel 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0) {
        $sysInfoStr = (& systeminfo.exe 2>$null) -join "`n"
        $biosVtOff = ($accelOut -match "VT.*disabled|SVM.*disabled|not enabled in BIOS|virtualization.*disabled") -or ($sysInfoStr -match "Virtualization Enabled In Firmware:\s*No")
        if ($biosVtOff) {
            if (Test-Path $cacheDir) { Remove-Item $cacheDir -Recurse -Force -ErrorAction SilentlyContinue }
            Write-Host ""
            Write-Host "==============================================================" -ForegroundColor Yellow
            Write-Host "  ONE BIOS SETTING NEEDED: ENABLE VT-x / AMD SVM" -ForegroundColor Yellow
            Write-Host "==============================================================" -ForegroundColor Yellow
            Write-Host "  Everything is downloaded & Desktop icon 'MovieBox TV' is ready!"
            Write-Host "  CPU Hardware Virtualization is OFF in BIOS."
            Write-Host "  1) Run: shutdown /r /fw /t 3   (or press F2 / F10 / Del on boot)"
            Write-Host "  2) Turn ON: Intel Virtualization Technology / VT-x / AMD SVM"
            Write-Host "  3) Save & Exit, then double-click 'MovieBox TV' on Desktop!"
            Write-Host "  [Details]: $accelOut"
            if (-not $NoLaunch) { Read-Host "Press Enter to close" }
            return
        }
        Write-Warn "Hypervisor not active yet. Enabling Windows Hypervisor Platform..."
        try {
            Start-Process "dism.exe" -ArgumentList "/Online /Enable-Feature /FeatureName:HypervisorPlatform /All /NoRestart" -Verb RunAs -Wait -ErrorAction Stop
        } catch {}
        $accelOut2 = (& $emuCheck accel 2>&1) -join "`n"
        if ($LASTEXITCODE -ne 0) {
            $sysInfoStr2 = (& systeminfo.exe 2>$null) -join "`n"
            $biosVtOff2 = ($accelOut2 -match "VT.*disabled|SVM.*disabled|not enabled in BIOS|virtualization.*disabled") -or ($sysInfoStr2 -match "Virtualization Enabled In Firmware:\s*No")
            if (Test-Path $cacheDir) { Remove-Item $cacheDir -Recurse -Force -ErrorAction SilentlyContinue }
            Write-Host ""
            if ($biosVtOff2) {
                Write-Host "==============================================================" -ForegroundColor Yellow
                Write-Host "  ONE BIOS SETTING NEEDED: ENABLE VT-x / AMD SVM" -ForegroundColor Yellow
                Write-Host "==============================================================" -ForegroundColor Yellow
                Write-Host "  Everything is downloaded & Desktop icon 'MovieBox TV' is ready!"
                Write-Host "  CPU Virtualization (VT-x / AMD SVM) is OFF in BIOS."
                Write-Host "  1) Run: shutdown /r /fw /t 3   (or press F2 / F10 / Del on boot)"
                Write-Host "  2) Enable Intel Virtualization Technology / AMD SVM, Save & Exit"
                Write-Host "  3) Double-click 'MovieBox TV' on Desktop!"
            } else {
                Write-Host "==============================================================" -ForegroundColor Yellow
                Write-Host "  ALMOST DONE! ONE PC RESTART NEEDED FOR HYPERVISOR" -ForegroundColor Yellow
                Write-Host "==============================================================" -ForegroundColor Yellow
                Write-Host "  Everything is downloaded & Desktop icon 'MovieBox TV' is created!"
                Write-Host "  Restart PC once, then double-click 'MovieBox TV' on Desktop -"
                Write-Host "  it will automatically finish installing & opening the app."
            }
            Write-Host "  [Details]: $accelOut2"
            if (-not $NoLaunch) { Read-Host "Press Enter to close" }
            return
        }
    }
    Write-Ok "Hardware acceleration verified usable."
}

# 11. First Boot with Ad-Block Proxy + AdGuard DNS + Auto-Fallback GPU (-gpu auto -> swiftshader_indirect)
$ctrlPy = Join-Path $RuntimeDir "moviebox_controller.py"
$env:MOVIEBOX_ADB = $adbExe
$proxyReady = $false
if ((Test-Path $pyExe) -and (Test-Path $ctrlPy)) {
    Write-Step "Starting Ad-Blocker Proxy & Smart Controller..."
    Start-Process $pyExe -ArgumentList "`"$ctrlPy`"" -WorkingDirectory $RuntimeDir
    for ($p = 0; $p -lt 15; $p++) {
        Start-Sleep -Milliseconds 200
        try {
            $tc = New-Object Net.Sockets.TcpClient("127.0.0.1", 18765)
            $tc.Close()
            $proxyReady = $true
            break
        } catch {}
    }
}

Write-Step "Booting Android runtime to install MovieBox APK (~45-90s first boot)..."
$emuExe = Join-Path $RuntimeDir "emulator\emulator.exe"
$bootSuccess = $false
$usedGpuMode = "auto"
foreach ($gpuMode in @("auto", "host", "swangle", "swiftshader_indirect")) {
    if ($gpuMode -ne "auto") {
        Write-Warn "Trying GPU mode '$gpuMode'..."
    }
    $emuArgs = "-avd MovieBoxTV_LowSpec -gpu $gpuMode -dns-server 94.140.14.14,94.140.15.15 -no-snapshot -no-boot-anim -no-metrics -no-passive-gps"
    if ($proxyReady) { $emuArgs += " -http-proxy http://127.0.0.1:18765" }
    $emuProc = Start-Process $emuExe -ArgumentList $emuArgs -PassThru
    for ($i = 0; $i -lt 90; $i++) {
        if ($emuProc.HasExited) { break }
        & $adbExe start-server 2>$null | Out-Null
        $booted = (& $adbExe shell getprop sys.boot_completed 2>$null) -join ""
        if ($booted.Trim() -eq "1") {
            $bootSuccess = $true
            $usedGpuMode = $gpuMode
            break
        }
        Start-Sleep -Seconds 2
    }
    if ($bootSuccess) { break }
    if ($emuProc -and -not $emuProc.HasExited) {
        try { Stop-Process -Id $emuProc.Id -Force -ErrorAction SilentlyContinue } catch {}
    }
}
if ($bootSuccess) {
    Set-AvdConfigKeys $cfgPath @{ "hw.gpu.mode" = $usedGpuMode }
}

if (-not $bootSuccess) {
    throw "Android Emulator did not finish booting on first run. Restart PC once and double-click 'MovieBox TV' on Desktop."
}

Write-Step "Waiting for Android package, storage & window services to settle..."
for ($w = 0; $w -lt 30; $w++) {
    $pkgSvc = (& $adbExe shell service check package 2>$null) -join ""
    $winSvc = (& $adbExe shell service check window 2>$null) -join ""
    $sdTest = (& $adbExe shell ls /sdcard 2>$null)
    if (($pkgSvc -match "found") -and ($winSvc -match "found") -and ($LASTEXITCODE -eq 0)) { break }
    Start-Sleep -Seconds 1
}

Write-Step "Installing MovieBox APK, Ad-Block DNS, silencing all notifications & locking screen..."
& $adbExe shell settings put global verifier_verify_adb_installs 0 2>$null | Out-Null
& $adbExe shell settings put global package_verifier_enable 0 2>$null | Out-Null
& $adbExe install -r -g "$apkPath"
if ($LASTEXITCODE -ne 0) {
    Start-Sleep -Seconds 3
    & $adbExe install -r -g "$apkPath"
    if ($LASTEXITCODE -ne 0) {
        throw "APK install failed for $apkPath"
    }
}
$enabledPkgs = (& $adbExe shell pm list packages -e 2>$null) -join "`n"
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
        & $adbExe shell pm disable-user --user 0 $bloatPkg 2>$null | Out-Null
        $didDisable = $true
    }
}
if ($didDisable) { & $adbExe shell sync 2>$null | Out-Null }
& $adbExe shell settings put global heads_up_notifications_enabled 0 2>$null | Out-Null
& $adbExe shell settings put global zen_mode 2 2>$null | Out-Null
& $adbExe shell settings put global adb_notify 0 2>$null | Out-Null
& $adbExe shell settings put secure show_ime_with_hard_keyboard 0 2>$null | Out-Null
& $adbExe shell cmd notification set_dnd on 2>$null | Out-Null
& $adbExe shell settings delete global http_proxy 2>$null | Out-Null
$dotOpen = $false
try {
    $tcDot = New-Object Net.Sockets.TcpClient
    $ar = $tcDot.BeginConnect("dns.adguard-dns.com", 853, $null, $null)
    if ($ar.AsyncWaitHandle.WaitOne(1500, $false) -and $tcDot.Connected) { $dotOpen = $true }
    $tcDot.Close()
} catch {}
if ($dotOpen) {
    & $adbExe shell settings put global private_dns_mode hostname 2>$null | Out-Null
    & $adbExe shell settings put global private_dns_specifier dns.adguard-dns.com 2>$null | Out-Null
} else {
    & $adbExe shell settings put global private_dns_mode off 2>$null | Out-Null
}
& $adbExe shell cmd media_session volume --stream 3 --set 15 2>$null | Out-Null
& $adbExe shell cmd media_session volume --stream 1 --set 15 2>$null | Out-Null
& $adbExe shell settings put system volume_music_speaker 15 2>$null | Out-Null
& $adbExe shell cmd window set-fix-to-user-rotation enabled 2>$null | Out-Null
& $adbExe shell cmd window set-user-rotation lock 0 2>$null | Out-Null
& $adbExe shell settings put system accelerometer_rotation 0 2>$null | Out-Null
& $adbExe shell settings put system user_rotation 0 2>$null | Out-Null

if (Test-Path $cacheDir) { Remove-Item $cacheDir -Recurse -Force -ErrorAction SilentlyContinue }

if (-not $NoLaunch) {
    $pkgs = & $adbExe shell pm list packages com.community 2>$null
    $targetPkg = if ($pkgs -match "com\.community\.mbox\.tv") { "com.community.mbox.tv" } else { "com.community.oneroom" }
    Write-Ok "Launching $targetPkg (Ad-Block + Fullscreen + Audio Controller active)..."
    if ($targetPkg -eq "com.community.oneroom") {
        & $adbExe shell am start -W -n "com.community.oneroom/com.community.oneroom.c.a" 2>$null | Out-Null
    } else {
        & $adbExe shell monkey -p $targetPkg -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
    }
    $ctrlUp = $false
    try { $tcUp = New-Object Net.Sockets.TcpClient("127.0.0.1", 18765); $tcUp.Close(); $ctrlUp = $true } catch {}
    if (-not $ctrlUp -and (Test-Path $pyExe)) {
        Start-Process $pyExe -ArgumentList "`"$ctrlPy`"" -WorkingDirectory $RuntimeDir
    }
}
Write-Ok "ALL DONE! Double-click 'MovieBox TV' on Desktop anytime."
