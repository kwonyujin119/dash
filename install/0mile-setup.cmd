@echo off
rem 0mile Windows setup - run once.
rem   1) Win+Shift+D opens 0mile full screen (starts with Windows afterwards)
rem   2) lets the 0mile page open "This PC" and KakaoTalk on this computer
set "GM_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=[IO.File]::ReadAllText($env:GM_SELF); iex $s.Substring($s.IndexOf('#'+'PS#')+4)"
exit /b
#PS#
$ErrorActionPreference = 'Stop'
$url = 'https://kwonyujin119.github.io/dash/'
try {
  $cands = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
  )
  $browser = $cands | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
  if (-not $browser) { throw '크롬이나 엣지를 찾지 못했습니다.' }
  $dir = Join-Path $env:LOCALAPPDATA '0mile'
  New-Item -ItemType Directory -Force $dir | Out-Null
  $psExe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $utf8 = New-Object Text.UTF8Encoding $true

  # ---- 1) Win+Shift+D ----
  $script = Join-Path $dir 'hotkey.ps1'
  $body = @'
Add-Type @"
using System; using System.Runtime.InteropServices;
public class GmHotkey {
  [StructLayout(LayoutKind.Sequential)] public struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
  [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint mods, uint vk);
  [DllImport("user32.dll")] public static extern int GetMessage(out MSG msg, IntPtr hWnd, uint min, uint max);
}
"@
# MOD_SHIFT 0x4 + MOD_WIN 0x8 + MOD_NOREPEAT 0x4000, 'D' = 0x44
if (-not [GmHotkey]::RegisterHotKey([IntPtr]::Zero, 1, 0x400C, 0x44)) { exit 1 }
$m = New-Object GmHotkey+MSG
while ([GmHotkey]::GetMessage([ref]$m, [IntPtr]::Zero, 0, 0) -gt 0) {
  if ($m.message -eq 0x0312) { Start-Process -FilePath '__BROWSER__' -ArgumentList '--app=__URL__', '--start-fullscreen' }
}
'@
  $body = $body.Replace('__BROWSER__', $browser).Replace('__URL__', $url)
  [IO.File]::WriteAllText($script, $body, $utf8)
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*0mile\hotkey.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
  $sh = New-Object -ComObject WScript.Shell
  $lnk = $sh.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) '0mile hotkey.lnk'))
  $lnk.TargetPath = $psExe
  $lnk.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`""
  $lnk.WindowStyle = 7
  $lnk.Description = '0mile - Win+Shift+D'
  $lnk.Save()
  $p = Start-Process -FilePath $psExe -ArgumentList $lnk.Arguments -WindowStyle Hidden -PassThru
  Start-Sleep -Milliseconds 1500
  $hotkeyOk = -not $p.HasExited

  # ---- 2) zeromile:// -> This PC / KakaoTalk (these two only) ----
  $launch = Join-Path $dir 'launch.ps1'
  $lbody = @'
param([string]$u)
if ($u -match '^zeromile:(//)?(mypc|kakao)/?$') { $name = $Matches[2] } else { exit }
if ($name -eq 'mypc') { Start-Process explorer.exe 'shell:MyComputerFolder'; exit }
$k = @(
  "${env:ProgramFiles(x86)}\Kakao\KakaoTalk\KakaoTalk.exe",
  "$env:ProgramFiles\Kakao\KakaoTalk\KakaoTalk.exe",
  "$env:LOCALAPPDATA\Kakao\KakaoTalk\KakaoTalk.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($k) { Start-Process $k }
else { (New-Object -ComObject WScript.Shell).Popup('KakaoTalk is not installed in the usual place.', 6, '0mile', 48) | Out-Null }
'@
  [IO.File]::WriteAllText($launch, $lbody, $utf8)
  $key = 'HKCU:\Software\Classes\zeromile'
  New-Item -Path "$key\shell\open\command" -Force | Out-Null
  Set-ItemProperty -Path $key -Name '(default)' -Value 'URL:0mile'
  New-ItemProperty -Path $key -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
  Set-ItemProperty -Path "$key\shell\open\command" -Name '(default)' -Value "`"$psExe`" -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$launch`" `"%1`""

  Write-Host ''
  if ($hotkeyOk) { Write-Host '  [완료] 윈도우 + Shift + D 를 누르면 0mile 이 전체 화면으로 열립니다.' -ForegroundColor Green }
  else { Write-Host '  [실패] 윈도우 + Shift + D 를 등록하지 못했습니다. 다른 프로그램이 이미 쓰고 있을 수 있습니다.' -ForegroundColor Yellow }
  Write-Host '  [완료] 0mile 의 내컴퓨터 · 카카오톡 아이콘이 이 컴퓨터와 연결됐습니다.' -ForegroundColor Green
  Write-Host ''
  Write-Host '  지우려면: 시작프로그램 폴더(Win+R -> shell:startup)의 [0mile hotkey] 를 지우고,'
  Write-Host '            레지스트리 HKEY_CURRENT_USER\Software\Classes\zeromile 을 지우세요.'
} catch {
  Write-Host ''
  Write-Host ('  설정하지 못했습니다: ' + $_.Exception.Message) -ForegroundColor Red
}
Read-Host '엔터를 누르면 닫힙니다'
