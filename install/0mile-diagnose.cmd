@echo off
rem 0mile diagnose - finds out which program opens the PowerShell window. Changes nothing on this PC.
set "GM_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:GM_SELF); iex $s.Substring($s.IndexOf('#'+'PS#')+4)"
exit /b
#PS#
$ErrorActionPreference = 'Continue'
$Host.UI.RawUI.WindowTitle = '0mile 진단 (이 창은 진단용입니다)'
$out = Join-Path ([Environment]::GetFolderPath('Desktop')) '0mile-진단.txt'
$dir = Join-Path $env:LOCALAPPDATA '0mile'
function Mask($s) { if (-not $s) { return '' }; $s = [regex]::Replace([string]$s, '(github_pat_|ghp_)[A-Za-z0-9_]+', '$1***'); if ($s.Length -gt 320) { $s = $s.Substring(0, 320) + '...' }; return $s }
function Log($s) { Write-Host $s; Add-Content -Path $out -Value $s -Encoding UTF8 }
Set-Content -Path $out -Value ('0mile 진단 ' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')) -Encoding UTF8
Log ''
Log '[1] 설정 상태'
try { Log ('  윈도우: ' + (Get-CimInstance Win32_OperatingSystem).Caption + ' ' + [Environment]::OSVersion.Version) } catch {}
Log ('  창 없는 방식 표시(headless.txt): ' + (Test-Path (Join-Path $dir 'headless.txt')))
foreach ($f in 'hotkey.ps1', 'search.ps1', 'launch.ps1', 'hotkey.vbs', 'launch.vbs') { $p = Join-Path $dir $f; if (Test-Path $p) { Log ('  ' + $f + ' : ' + (Get-Item $p).LastWriteTime.ToString('MM-dd HH:mm')) } else { Log ('  ' + $f + ' : 없음') } }
try { Log ('  zeromile:// 실행 명령: ' + (Mask (Get-ItemProperty 'HKCU:\Software\Classes\zeromile\shell\open\command').'(default)')) } catch { Log '  zeromile:// 실행 명령: 없음' }
try {
  $sh = New-Object -ComObject WScript.Shell
  Get-ChildItem ([Environment]::GetFolderPath('Startup')) -Filter '*.lnk' | ForEach-Object { $l = $sh.CreateShortcut($_.FullName); Log ('  시작프로그램 ' + $_.Name + ' : ' + (Mask ($l.TargetPath + ' ' + $l.Arguments))) }
} catch {}
try { Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskName -like '*0mile*' -or $_.TaskName -like '*사진*' -or $_.TaskName -like '*album*' } | ForEach-Object { $a = $_.Actions | Select-Object -First 1; Log ('  예약 작업 ' + $_.TaskName + ' : ' + (Mask ($a.Execute + ' ' + $a.Arguments))) } } catch {}
$names = 'powershell.exe', 'pwsh.exe', 'cmd.exe', 'conhost.exe', 'wscript.exe', 'cscript.exe', 'python.exe', 'pythonw.exe', 'py.exe', 'curl.exe', 'cloudflared.exe', 'WindowsTerminal.exe', 'OpenConsole.exe', 'mshta.exe', 'schtasks.exe'
function Snap { $all = @{}; Get-CimInstance Win32_Process | ForEach-Object { $all[[int]$_.ProcessId] = $_ }; return $all }
function Line($p, $all) { $par = $all[[int]$p.ParentProcessId]; $pn = '?'; if ($par) { $pn = $par.Name + '(' + $par.ProcessId + ')' }; return ('  ' + (Get-Date).ToString('HH:mm:ss') + '  ' + $p.Name + '(' + $p.ProcessId + ')  부모=' + $pn + '  ' + (Mask $p.CommandLine)) }
Log ''
Log '[2] 지금 떠 있는 관련 프로그램'
$all = Snap
$seen = @{}
foreach ($p in $all.Values) { $seen[[int]$p.ProcessId] = 1; if ($names -contains $p.Name -and $p.ProcessId -ne $PID) { Log (Line $p $all) } }
Log ''
Log '[3] 지금부터 15분 동안 새로 켜지는 프로그램을 적습니다.'
Log '    이 창은 그대로 두고 평소처럼 쓰세요. 파워쉘 창이 뜨면 그 시각을 기억해 두세요.'
Log '    15분이 지나면 메모장으로 결과가 열립니다. (먼저 끝내려면 이 창을 닫고 바탕 화면의 0mile-진단.txt 를 여세요)'
$end = (Get-Date).AddMinutes(15)
while ((Get-Date) -lt $end) {
  Start-Sleep -Milliseconds 350
  try {
    $all = Snap
    foreach ($p in $all.Values) {
      $id = [int]$p.ProcessId
      if ($seen.ContainsKey($id)) { continue }
      $seen[$id] = 1
      if ($names -contains $p.Name) { Log (Line $p $all) }
    }
  } catch {}
}
Log ''
Log '끝. 이 파일(바탕 화면의 0mile-진단.txt) 내용을 보내 주세요.'
Start-Process notepad.exe $out
