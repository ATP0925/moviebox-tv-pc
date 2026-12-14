param(
    [string]$AppDir = $PSScriptRoot,
    [ValidateSet("Emulator", "Direct")]
    [string]$Mode = "Emulator",
    [string]$DesktopDir = [Environment]::GetFolderPath("Desktop")
)

$ErrorActionPreference = "Continue"
$wsh = New-Object -ComObject WScript.Shell
$ico = Join-Path $AppDir "moviebox.ico"

$vbsName = if ($Mode -eq "Emulator") { "Launch_MovieBoxTV_Silent.vbs" } else { "Launch_Direct_Silent.vbs" }
$vbsPath = Join-Path $AppDir $vbsName
if (-not (Test-Path $vbsPath)) {
    throw "Missing launcher script: $vbsPath"
}

function Save-Shortcut($Path, $Target, $ArgStr, $WorkDir, $Desc) {
    try {
        $parent = Split-Path $Path -Parent
        if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        if (Test-Path $Path) { Remove-Item $Path -Force -ErrorAction SilentlyContinue }
        $lnk = $wsh.CreateShortcut($Path)
        $lnk.TargetPath = $Target
        if ($ArgStr) { $lnk.Arguments = $ArgStr }
        $lnk.WorkingDirectory = $WorkDir
        if (Test-Path $ico) { $lnk.IconLocation = "$ico,0" }
        $lnk.Description = $Desc
        $lnk.Save()
        if (Test-Path $Path) {
            Write-Host "[+] Shortcut ready: $Path" -ForegroundColor Green
            return $true
        }
    } catch {
        Write-Host "[!] Could not create shortcut at $Path : $($_.Exception.Message)" -ForegroundColor Yellow
    }
    return $false
}

$desc = if ($Mode -eq "Emulator") { "MovieBox TV (Android Emulator Edition)" } else { "MovieBox TV (Official Direct Edition)" }
$wscriptExe = "$env:SystemRoot\System32\wscript.exe"
$createdAny = $false

# 1. Active Desktop (OneDrive\Desktop or User\Desktop)
if (Save-Shortcut (Join-Path $DesktopDir "MovieBox TV.lnk") $wscriptExe "`"$vbsPath`"" $AppDir $desc) {
    $createdAny = $true
}

# 2. Standard UserProfile Desktop (when different from redirected OneDrive Desktop)
$localDesk = Join-Path $env:USERPROFILE "Desktop"
$isCustomTestDir = ($DesktopDir -ne [Environment]::GetFolderPath("Desktop"))
if (-not $isCustomTestDir) {
    if ((Test-Path $localDesk) -and ($localDesk.TrimEnd('\') -ine $DesktopDir.TrimEnd('\'))) {
        if (Save-Shortcut (Join-Path $localDesk "MovieBox TV.lnk") $wscriptExe "`"$vbsPath`"" $AppDir $desc) {
            $createdAny = $true
        }
    }

    # 3. Fallback to Public Desktop only if both User Desktop paths failed
    if (-not $createdAny -and (Test-Path "$env:PUBLIC\Desktop")) {
        if (Save-Shortcut (Join-Path "$env:PUBLIC\Desktop" "MovieBox TV.lnk") $wscriptExe "`"$vbsPath`"" $AppDir $desc) {
            $createdAny = $true
        }
    }

    # 4. Windows Start Menu shortcuts (MovieBox TV + Update + Clear History)
    $startPrograms = Join-Path ([Environment]::GetFolderPath("Programs")) "MovieBox TV"
    Save-Shortcut (Join-Path $startPrograms "MovieBox TV.lnk") $wscriptExe "`"$vbsPath`"" $AppDir $desc | Out-Null
    $updBat = Join-Path $AppDir "Update_MovieBoxTV.bat"
    if (Test-Path $updBat) {
        Save-Shortcut (Join-Path $startPrograms "Update MovieBox TV.lnk") $updBat "" $AppDir "Update MovieBox TV Scripts & Ad-Block" | Out-Null
    }
    $clrBat = Join-Path $AppDir "Clear_MovieBox_History.bat"
    if (Test-Path $clrBat) {
        Save-Shortcut (Join-Path $startPrograms "Clear MovieBox History.lnk") $clrBat "" $AppDir "Clear MovieBox Watch History & Cache" | Out-Null
    }
}

# 5. Notify Windows Explorer Shell so the new icon shows up immediately without F5
try {
    $sig = '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int wEventId, int uFlags, IntPtr dwItem1, IntPtr dwItem2);'
    $shell32 = Add-Type -MemberDefinition $sig -Name "Shell32Refresh" -Namespace "Win32" -PassThru
    $shell32::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)
} catch {}

if (-not $createdAny) {
    throw "Failed to create Desktop shortcut in $DesktopDir"
}
