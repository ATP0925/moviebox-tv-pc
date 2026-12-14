Set WshShell = CreateObject("WScript.Shell")
Set FSO = CreateObject("Scripting.FileSystemObject")
ScriptDir = FSO.GetParentFolderName(WScript.ScriptFullName)
LaunchPs1 = FSO.BuildPath(ScriptDir, "Launch_MovieBoxTV.ps1")
WshShell.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File " & Chr(34) & LaunchPs1 & Chr(34) & " -Silent", 0, False
