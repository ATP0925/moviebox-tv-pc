param(
    [string]$InstallDir = $(if ($env:MOVIEBOX_INSTALL_DIR) { $env:MOVIEBOX_INSTALL_DIR } else { "" }),
    [string]$DesktopDir = $(if ($env:MOVIEBOX_TEST_DESKTOP) { $env:MOVIEBOX_TEST_DESKTOP } else { [Environment]::GetFolderPath("Desktop") }),
    [bool]$NoLaunch = ($env:MOVIEBOX_NO_LAUNCH -eq "1")
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 3072

$RepoRaw = "https://raw.githubusercontent.com/ATP0925/moviebox-tv-pc/main"
try {
    $headInfo = Invoke-RestMethod -Uri "https://api.github.com/repos/ATP0925/moviebox-tv-pc/commits/main" -Headers @{ "User-Agent" = "MovieBoxTV-Installer" } -TimeoutSec 10
    if ($headInfo.sha) {
        $RepoRaw = "https://raw.githubusercontent.com/ATP0925/moviebox-tv-pc/$($headInfo.sha)"
    }
} catch {}

function Ensure-WritableInstallDir {
    if (-not [string]::IsNullOrWhiteSpace($InstallDir)) {
        New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
        return $InstallDir
    }
    $candidates = @()
    foreach ($letter in @("C", "D", "E", "F")) {
        $drv = Get-PSDrive -Name $letter -ErrorAction SilentlyContinue
        if ($drv -and $drv.Free -ge 8GB) {
            $candidates += "${letter}:\MovieBoxTV"
        }
    }
    $candidates += "C:\MovieBoxTV"
    $candidates += (Join-Path $env:LOCALAPPDATA "MovieBoxTV")
    $candidates = $candidates | Select-Object -Unique

    foreach ($candidate in $candidates) {
        try {
            New-Item -ItemType Directory -Force -Path $candidate | Out-Null
            $probe = Join-Path $candidate ".write_test"
            Set-Content -Path $probe -Value "ok" -Force
            Remove-Item $probe -Force
            return $candidate
        } catch {}
    }
    throw "Unable to create writable install folder."
}

function Download-RepoFile($FileName, $DestDir) {
    $url = "$RepoRaw/$FileName"
    $dest = Join-Path $DestDir $FileName
    $part = "$dest.part"
    try {
        Invoke-WebRequest -Uri $url -OutFile $part -UseBasicParsing -TimeoutSec 45
        if ((Test-Path $part) -and ((Get-Item $part).Length -gt 0)) {
            Move-Item $part $dest -Force
            return
        }
    } catch {}
    & curl.exe -fL --retry 2 --connect-timeout 20 "$url" -o "$part"
    if ($LASTEXITCODE -ne 0) {
        & curl.exe -fLk --retry 2 --connect-timeout 20 "$url" -o "$part"
        if ($LASTEXITCODE -ne 0) {
            Remove-Item $part -Force -ErrorAction SilentlyContinue
            throw "Failed to download $FileName from $url"
        }
    }
    Move-Item $part $dest -Force
}

try {
    Write-Host ""
    Write-Host "==============================================================" -ForegroundColor Cyan
    Write-Host "  MovieBox TV (Emulator) - One-Click PC Installer" -ForegroundColor Cyan
    Write-Host "==============================================================" -ForegroundColor Cyan

    $targetDir = Ensure-WritableInstallDir
    Write-Host "[1/3] Downloading MovieBox TV Emulator scripts to $targetDir ..." -ForegroundColor Cyan

    # Remove any legacy red web-app leftovers if present from an older install
    foreach ($legacy in @("Launch_Direct.ps1", "Launch_Direct_Silent.vbs", "MovieBox_Direct_Server.ps1", "2_Play_Without_Emulator_UltraLowSpec.bat", "public")) {
        $lp = Join-Path $targetDir $legacy
        if (Test-Path $lp) { Remove-Item $lp -Recurse -Force -ErrorAction SilentlyContinue }
    }

    $kitFiles = @(
        "Setup_LowSpec_Emulator.ps1",
        "Launch_MovieBoxTV.ps1",
        "Launch_MovieBoxTV_Emulator.bat",
        "Launch_MovieBoxTV_Silent.vbs",
        "Clear_MovieBox_History.bat",
        "Update_MovieBoxTV.bat",
        "Create_Desktop_Shortcuts.ps1",
        "moviebox_controller.py",
        "moviebox.ico"
    )

    foreach ($f in $kitFiles) {
        Download-RepoFile $f $targetDir
    }

    # Create Desktop & Start Menu shortcuts immediately so icon always appears right away
    $shortcutScript = Join-Path $targetDir "Create_Desktop_Shortcuts.ps1"
    & $shortcutScript -AppDir $targetDir -Mode Emulator -DesktopDir $DesktopDir

    Write-Host "[2/3] Configuring Built-In Android Emulator + Ad-Blocker + APK..." -ForegroundColor Cyan
    $setupScript = Join-Path $targetDir "Setup_LowSpec_Emulator.ps1"
    & $setupScript -KitDir $targetDir -RuntimeDir $targetDir -DesktopDir $DesktopDir -Auto -NoLaunch:$NoLaunch

    & $shortcutScript -AppDir $targetDir -Mode Emulator -DesktopDir $DesktopDir
    Write-Host "[3/3] Setup complete! Look for 'MovieBox TV' icon on Desktop & Start Menu." -ForegroundColor Green
    if (-not $NoLaunch) {
        Write-Host ""
        Start-Sleep -Seconds 3
    }
} catch {
    Write-Host ""
    Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    if (-not $NoLaunch) {
        Read-Host "Press Enter to close this window"
    }
    throw
}
