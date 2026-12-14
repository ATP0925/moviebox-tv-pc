Set WshShell = CreateObject("WScript.Shell")
Set FSO = CreateObject("Scripting.FileSystemObject")
ScriptDir = FSO.GetParentFolderName(WScript.ScriptFullName)
LaunchBat = FSO.BuildPath(ScriptDir, "Launch_MovieBoxTV_Emulator.bat")
WshShell.Run Chr(34) & LaunchBat & Chr(34) & " --silent", 0, False
