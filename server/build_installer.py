# -*- coding: utf-8 -*-
"""install/0mile-server.cmd 를 다시 만든다: 서버 파일들을 한 파일에 담아, 받아서 실행하면 풀고 켜는 설치 파일.
서버 파일(gm_server.py · *.bat · README.md)을 고친 뒤 실행:  python3 server/build_installer.py"""
import base64, os

HERE = os.path.dirname(os.path.abspath(__file__))
NAMES = ['gm_server.py', 'start.bat', 'set-code.bat', 'github-token-setup.bat', 'README.md']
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

  # start with Windows (20 seconds after sign-in)
  $startup = Join-Path ([Environment]::GetFolderPath('Startup')) '공마일 서버 자동시작.bat'
  $bat = "@echo off`r`nrem 공마일 서버 자동 시작 (끄기: 이 파일 삭제)`r`ntimeout /t 20 /nobreak >nul`r`nstart `"`" /min `"$srv\start.bat`"`r`n"
  [IO.File]::WriteAllText($startup, $bat, [Text.Encoding]::GetEncoding(949))

  $was = Test-GmServer
  if (-not $was) { Start-Process -FilePath (Join-Path $srv 'start.bat') -WorkingDirectory $srv }
  Write-Host ''
  Write-Host "  서버 파일: $srv"
  Write-Host "  자료 폴더: $root  (갤러리 · 폴더 · 메모장)"
  Write-Host '  서버가 켜지는지 확인하는 중...'
  $ok = $was
  for ($i = 0; $i -lt 20 -and -not $ok; $i++) { Start-Sleep -Seconds 2; $ok = Test-GmServer }
  Write-Host ''
  if ($ok) { Write-Host '  [정상] 서버 정상 작동 중' -ForegroundColor Green }
  else { Write-Host '  [확인 필요] 서버가 응답하지 않습니다. 새로 뜬 검은 창의 [ERROR] 줄을 확인하세요.' -ForegroundColor Red }
  if ($was) { Write-Host '  서버가 이미 켜져 있었습니다. 새 서버 파일은 10분 안에 자동으로 적용되거나, 서버 창을 닫고 server\start.bat 을 다시 실행하면 바로 적용됩니다.' -ForegroundColor Yellow }
  else { Write-Host '  새로 뜬 검은 창이 서버입니다. 닫지 말고 두세요(최소화는 됩니다). 그 창에 접속코드가 나옵니다.' }
  Write-Host ''
  Write-Host '  다음: 공마일 화면 → 왼쪽 메뉴 [공마일DB] → 접속코드 입력'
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
