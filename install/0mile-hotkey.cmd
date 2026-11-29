@echo off
rem 0mile hotkey setup - Win+Shift+D opens the 0mile platform. Run once; it starts with Windows afterwards.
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
  if ($m.message -eq 0x0312) { Start-Process -FilePath '__BROWSER__' -ArgumentList '--app=__URL__' }
}
'@
  $body = $body.Replace('__BROWSER__', $browser).Replace('__URL__', $url)
  [IO.File]::WriteAllText($script, $body, (New-Object Text.UTF8Encoding $true))
  # stop an older copy, then start now and at every sign-in
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*0mile\hotkey.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
  $sh = New-Object -ComObject WScript.Shell
  $lnk = $sh.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) '0mile hotkey.lnk'))
  $lnk.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $lnk.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`""
  $lnk.WindowStyle = 7
  $lnk.Description = '0mile - Win+Shift+D'
  $lnk.Save()
  $p = Start-Process -FilePath $lnk.TargetPath -ArgumentList $lnk.Arguments -WindowStyle Hidden -PassThru
  Start-Sleep -Milliseconds 1500
  if ($p.HasExited) { throw 'Win+Shift+D 를 등록하지 못했습니다. 다른 프로그램이 이미 쓰고 있을 수 있습니다.' }
  Write-Host ''
  Write-Host '  설정했습니다. 이제 윈도우 + Shift + D 를 누르면 0mile 이 열립니다.' -ForegroundColor Green
  Write-Host '  지우려면: 시작프로그램 폴더(Win+R -> shell:startup)의 [0mile hotkey] 를 지우고 다시 로그인하세요.'
} catch {
  Write-Host ''
  Write-Host ('  설정하지 못했습니다: ' + $_.Exception.Message) -ForegroundColor Red
}
Read-Host '엔터를 누르면 닫힙니다'
