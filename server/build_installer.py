# -*- coding: utf-8 -*-
"""install/0mile-server.cmd 를 다시 만든다: 서버 파일들을 한 파일에 담아, 받아서 실행하면 풀고 켜는 설치 파일.
서버 파일(gm_server.py · *.bat · README.md)을 고친 뒤 실행:  python3 server/build_installer.py"""
import base64, os

HERE = os.path.dirname(os.path.abspath(__file__))
NAMES = ['gm_server.py', 'start.bat', 'watch.vbs', 'stop.bat', 'set-code.bat', 'github-token-setup.bat', 'README.md']
lines = []
for n in NAMES:
    v = base64.b64encode(open(os.path.join(HERE, n), 'rb').read()).decode()
    lines.append("  $files['%s'] = @'" % n)
    lines += [v[i:i + 120] for i in range(0, len(v), 120)]
    lines.append("'@")
TEMPLATE = r'''@echo off
rem 0mile PC server setup - run once on the PC that keeps the data (D:\1. 공마일DB).
rem Unpacks the server files, starts the server, and makes it start with Windows.
set "GM_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:GM_SELF); iex $s.Substring($s.IndexOf('#'+'PS#')+4)"
exit /b
#PS#
$ErrorActionPreference = 'Stop'
function Test-GmServer {
  try { $r = Invoke-WebRequest -Uri 'http://localhost:4849/api/gm/ping' -UseBasicParsing -TimeoutSec 3; return ($r.Content -like '*gongmile*') } catch { return $false }
}
try {
  $files = @{}
__FILES__
  $py = $null
  foreach ($c in @('py', 'python')) { if (Get-Command $c -ErrorAction SilentlyContinue) { $py = $c; break } }
  if (-not $py) { throw '파이썬을 찾지 못했습니다. https://www.python.org/downloads/ 에서 Python 3 을 설치하고(설치할 때 "Add python.exe to PATH" 체크) 이 파일을 다시 실행하세요.' }
  $root = if (Test-Path 'D:\') { 'D:\1. 공마일DB' } else { Join-Path $env:LOCALAPPDATA '0mile\공마일DB' }
  $srv = Join-Path $root 'server'
  New-Item -ItemType Directory -Force $srv | Out-Null
  foreach ($n in $files.Keys) { [IO.File]::WriteAllBytes((Join-Path $srv $n), [Convert]::FromBase64String(($files[$n] -replace '\s', ''))) }

  # stop a server that is already running (visible window from an earlier install), so the hidden one can take over
  $was = Test-GmServer
  Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID -and $_.Name -ne 'powershell.exe' -and $_.CommandLine -and ( ($_.Name -eq 'cmd.exe' -and $_.CommandLine.Contains("$srv\start.bat")) -or $_.CommandLine.Contains('gm_server.py') -or ($_.Name -like 'cloudflared*' -and $_.CommandLine.Contains('127.0.0.1:4849')) ) } |
    Sort-Object { if ($_.Name -eq 'cmd.exe') { 0 } else { 1 } } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 2

  # start at sign-in, without a window (replaces the old visible auto-start file)
  $startupDir = [Environment]::GetFolderPath('Startup')
  Remove-Item (Join-Path $startupDir '공마일 서버 자동시작.bat') -ErrorAction SilentlyContinue
  $sh = New-Object -ComObject WScript.Shell
  $lnk = $sh.CreateShortcut((Join-Path $startupDir '0mile server.lnk'))
  $lnk.TargetPath = "$env:SystemRoot\System32\wscript.exe"
  $lnk.Arguments = "`"$srv\watch.vbs`""
  $lnk.WorkingDirectory = $srv
  $lnk.Description = '0mile server (hidden)'
  $lnk.Save()

  # every 10 minutes: if the server is not answering, start it again (no window)
  $taskOk = $true
  try {
    $act = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\wscript.exe" -Argument "`"$srv\watch.vbs`"" -WorkingDirectory $srv
    $trg = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName '0mile server watch' -Action $act -Trigger $trg -Settings $set -Force | Out-Null
  } catch { $taskOk = $false; $taskErr = $_.Exception.Message }

  # start now, hidden
  Start-Process -FilePath "$env:SystemRoot\System32\wscript.exe" -ArgumentList "`"$srv\watch.vbs`"" -WorkingDirectory $srv
  Write-Host ''
  Write-Host "  서버 파일: $srv"
  Write-Host "  자료 폴더: $root  (갤러리 · 폴더 · 메모장)"
  Write-Host '  서버를 창 없이 켜는 중... (처음에는 1분쯤 걸릴 수 있습니다)'
  $ok = $false
  for ($i = 0; $i -lt 40 -and -not $ok; $i++) { Start-Sleep -Seconds 2; $ok = Test-GmServer }
  Write-Host ''
  if ($ok) { Write-Host '  [정상] 서버 정상 작동 중 (창 없이 뒤에서 돕니다)' -ForegroundColor Green }
  else { Write-Host "  [확인 필요] 서버가 응답하지 않습니다. $srv\data\server.log 를 메모장으로 열어 [ERROR] 줄을 확인하세요." -ForegroundColor Red }
  Write-Host '  [완료] 윈도우에 로그인하면 바로 켜집니다.' -ForegroundColor Green
  if ($taskOk) { Write-Host '  [완료] 10분마다 확인해서 꺼져 있으면 다시 켭니다.' -ForegroundColor Green }
  else { Write-Host ('  [확인 필요] 10분마다 확인하는 예약을 만들지 못했습니다: ' + $taskErr) -ForegroundColor Yellow }
  Write-Host ''
  Write-Host "  접속코드: $srv\data\접속코드.txt 에 있습니다 (처음 설치했을 때만 만들어집니다)."
  Write-Host "  서버 끄기: $srv\stop.bat"
  Write-Host "  폰에서도 쓰려면: $srv\github-token-setup.bat 을 한 번 실행해 GitHub 토큰을 넣으세요."
} catch {
  Write-Host ''
  Write-Host ('  설치하지 못했습니다: ' + $_.Exception.Message) -ForegroundColor Red
}
Read-Host '엔터를 누르면 닫힙니다'
'''
out = TEMPLATE.replace('__FILES__', '\n'.join(lines)).replace('\r\n', '\n').replace('\n', '\r\n')
dst = os.path.join(os.path.dirname(HERE), 'install', '0mile-server.cmd')
with open(dst, 'w', encoding='utf-8', newline='') as f:
    f.write(out)
print('wrote', dst, len(out))
