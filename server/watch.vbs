' 0mile server watchdog.
' Runs at sign-in and every 10 minutes (scheduled task "0mile server watch").
' If the server does not answer on this PC, it starts start.bat WITHOUT any window.
' Server messages go to data\server.log. Stop it with stop.bat.
Option Explicit
Dim sh, fso, dir, ok, http
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
ok = False
On Error Resume Next
Set http = CreateObject("MSXML2.ServerXMLHTTP.6.0")
http.setTimeouts 2000, 2000, 3000, 3000
http.open "GET", "http://127.0.0.1:4849/api/gm/ping", False
http.send
If Err.Number = 0 Then
  If http.status = 200 And InStr(http.responseText, "gongmile") > 0 Then ok = True
End If
Err.Clear
On Error GoTo 0
If Not ok Then
  If Not fso.FolderExists(dir & "\data") Then fso.CreateFolder dir & "\data"
  sh.CurrentDirectory = dir
  sh.Run "cmd /c """"" & dir & "\start.bat"" > """ & dir & "\data\server.log"" 2>&1""", 0, False
End If
