param(
    [string]$InstallDir = $(if ($env:MOVIEBOX_INSTALL_DIR) { $env:MOVIEBOX_INSTALL_DIR } else { "" }),
    [string]$DesktopDir = $(if ($env:MOVIEBOX_TEST_DESKTOP) { $env:MOVIEBOX_TEST_DESKTOP } else { [Environment]::GetFolderPath("Desktop") }),
    [bool]$NoLaunch = ($env:MOVIEBOX_NO_LAUNCH -eq "1")
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor 3072

$RepoRaw = "https://raw.githubusercontent.com/ATP0925/moviebox-tv-pc/main"

function Ensure-WritableInstallDir {
    if (-not [string]::IsNullOrWhiteSpace($InstallDir)) {
        New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
        return $InstallDir
    }
    foreach ($candidate in @("C:\MovieBoxTV", (Join-Path $env:LOCALAPPDATA "MovieBoxTV"))) {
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
    try {
        Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 45
        if ((Test-Path $dest) -and ((Get-Item $dest).Length -gt 0)) { return }
    } catch {}
    & curl.exe -fL --retry 2 --connect-timeout 20 "$url" -o "$dest"
    if ($LASTEXITCODE -ne 0) {
        & curl.exe -fLk --retry 2 --connect-timeout 20 "$url" -o "$dest"
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to download $FileName from $url"
        }
    }
}

Write-Host ""
Write-Host "==============================================================" -ForegroundColor Cyan
Write-Host "  MovieBox TV (Emulator) - One-Click PC Installer" -ForegroundColor Cyan
Write-Host "==============================================================" -ForegroundColor Cyan

$targetDir = Ensure-WritableInstallDir
Write-Host "[1/3] Downloading MovieBox TV Emulator scripts to $targetDir ..." -ForegroundColor Cyan

$kitFiles = @(
    "Setup_LowSpec_Emulator.ps1",
    "Launch_MovieBoxTV_Emulator.bat",
    "Launch_MovieBoxTV_Silent.vbs",
    "Clear_MovieBox_History.bat",
    "Create_Desktop_Shortcuts.ps1",
    "moviebox_controller.py",
    "moviebox.ico"
)

foreach ($f in $kitFiles) {
    Download-RepoFile $f $targetDir
}

Write-Host "[2/3] Configuring Low-Spec Android Runtime + MovieBox APK..." -ForegroundColor Cyan
$setupScript = Join-Path $targetDir "Setup_LowSpec_Emulator.ps1"
& $setupScript -KitDir $targetDir -RuntimeDir $targetDir -DesktopDir $DesktopDir -Auto -NoLaunch:$NoLaunch

Write-Host "[3/3] Setup complete! Desktop shortcut 'MovieBox TV' is ready." -ForegroundColor Green
