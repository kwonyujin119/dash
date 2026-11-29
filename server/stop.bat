@echo off
rem Stops the hidden 0mile server on this PC.
rem It comes back by itself within 10 minutes and at the next sign-in, unless you answer Y below.
cd /d "%~dp0"
set "GM_DIR=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$d=$env:GM_DIR.TrimEnd('\'); Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and $_.Name -ne 'powershell.exe' -and $_.CommandLine -and ( ($_.Name -eq 'cmd.exe' -and $_.CommandLine.Contains($d + '\start.bat')) -or $_.CommandLine.Contains('gm_server.py') -or ($_.Name -like 'cloudflared*' -and $_.CommandLine.Contains('127.0.0.1:4849')) ) } | Sort-Object { if ($_.Name -eq 'cmd.exe') { 0 } else { 1 } } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
echo.
echo The 0mile server is stopped.
echo.
set "ANS="
set /p ANS=Also turn OFF the automatic restart (every 10 minutes and at sign-in)? Y/N: 
if /i "%ANS%"=="Y" (
  schtasks /Delete /TN "0mile server watch" /F >nul 2>nul
  del "%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\0mile server.lnk" >nul 2>nul
  echo Automatic restart is OFF. Run 0mile-server.cmd again to turn it back on.
) else (
  echo It will start again by itself within 10 minutes.
)
pause
