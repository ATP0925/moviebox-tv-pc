param(
    [string]$AppDir = $PSScriptRoot,
    [ValidateSet("Emulator", "Direct")]
    [string]$Mode = "Direct",
    [string]$DesktopDir = [Environment]::GetFolderPath("Desktop")
)

$wsh = New-Object -ComObject WScript.Shell
New-Item -ItemType Directory -Force -Path $DesktopDir | Out-Null
$ico = Join-Path $AppDir "moviebox.ico"

$vbsName = if ($Mode -eq "Emulator") { "Launch_MovieBoxTV_Silent.vbs" } else { "Launch_Direct_Silent.vbs" }
$vbsPath = Join-Path $AppDir $vbsName
if (-not (Test-Path $vbsPath)) {
    throw "Missing launcher script: $vbsPath"
}

$lnkPath = Join-Path $DesktopDir "MovieBox TV.lnk"
$lnk = $wsh.CreateShortcut($lnkPath)
$lnk.TargetPath = "$env:SystemRoot\System32\wscript.exe"
$lnk.Arguments = "`"$vbsPath`""
$lnk.WorkingDirectory = $AppDir
if (Test-Path $ico) { $lnk.IconLocation = "$ico,0" }
$lnk.Description = if ($Mode -eq "Emulator") { "MovieBox TV (Android Emulator Edition)" } else { "MovieBox TV (Official Direct Edition)" }
$lnk.Save()
Write-Host "[+] Desktop shortcut ready: $lnkPath" -ForegroundColor Green
