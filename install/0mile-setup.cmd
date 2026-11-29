@echo off
rem 0mile Windows setup - run once.
rem   1) Win+Shift+D opens 0mile on the right half and the Claude app on the left half
rem   2) lets the 0mile page arrange those two windows, open "This PC" and KakaoTalk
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

  # ---- shared: find windows, put Claude on the left half and 0mile on the right half ----
  $gm = @'
Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices;
public class GmWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L; public int T; public int R; public int B; }
  [StructLayout(LayoutKind.Sequential)] public struct MONITORINFO { public int cb; public RECT rcMonitor; public RECT rcWork; public uint flags; }
  [StructLayout(LayoutKind.Sequential)] public struct APPBARDATA { public int cbSize; public IntPtr hWnd; public uint uCallbackMessage; public uint uEdge; public RECT rc; public IntPtr lParam; }
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint f);
  [DllImport("user32.dll")] public static extern IntPtr MonitorFromWindow(IntPtr h, uint f);
  [DllImport("user32.dll")] public static extern bool GetMonitorInfo(IntPtr m, ref MONITORINFO i);
  [DllImport("shell32.dll")] public static extern UIntPtr SHAppBarMessage(uint msg, ref APPBARDATA d);
  // first visible top-level window whose title starts with prefix
  public static IntPtr Find(string prefix) {
    IntPtr r = IntPtr.Zero;
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      if (!IsWindowVisible(h)) return true;
      StringBuilder s = new StringBuilder(300); GetWindowText(h, s, 300);
      if (s.ToString().StartsWith(prefix, StringComparison.Ordinal)) { r = h; return false; }
      return true;
    }, IntPtr.Zero);
    return r;
  }
  // ABM_SETSTATE = 10, ABS_AUTOHIDE = 1, ABS_ALWAYSONTOP = 2
  public static void TaskbarAutoHide(bool on) {
    APPBARDATA d = new APPBARDATA(); d.cbSize = Marshal.SizeOf(typeof(APPBARDATA)); d.lParam = (IntPtr)(on ? 1 : 2);
    SHAppBarMessage(10, ref d);
  }
  static void Place(IntPtr hw, int x, int y, int w, int h) {
    if (hw == IntPtr.Zero) return;
    ShowWindow(hw, 9);                                   // SW_RESTORE
    SetWindowPos(hw, IntPtr.Zero, x, y, w, h, 0x0044);   // SWP_NOZORDER | SWP_SHOWWINDOW
  }
  // left / right halves of the monitor that holds the right window (0mile)
  public static bool Split(IntPtr left, IntPtr right) {
    IntPtr anchor = right != IntPtr.Zero ? right : left;
    if (anchor == IntPtr.Zero) return false;
    MONITORINFO mi = new MONITORINFO(); mi.cb = Marshal.SizeOf(typeof(MONITORINFO));
    if (!GetMonitorInfo(MonitorFromWindow(anchor, 2), ref mi)) return false;
    TaskbarAutoHide(true);
    int x = mi.rcMonitor.L, y = mi.rcMonitor.T, w = mi.rcMonitor.R - mi.rcMonitor.L, h = mi.rcMonitor.B - mi.rcMonitor.T, half = w / 2;
    Place(left, x, y, half, h);
    Place(right, x + half, y, w - half, h);
    if (right != IntPtr.Zero) SetForegroundWindow(right);
    return true;
  }
  public static void Unsplit(IntPtr w) {
    TaskbarAutoHide(false);
    if (w != IntPtr.Zero) ShowWindow(w, 3);              // SW_MAXIMIZE
  }
}
"@
function Get-GmClaude {
  $p = Get-Process -Name 'claude' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
  if ($p) { return $p.MainWindowHandle }
  return [IntPtr]::Zero
}
function Get-GmSelf {
  $w = [GmWin]::Find('0mile')
  if ($w -eq [IntPtr]::Zero) { $w = [GmWin]::GetForegroundWindow() }
  return $w
}
function Invoke-GmSplit {
  $me = Get-GmSelf
  $c = Get-GmClaude
  if ($c -eq [IntPtr]::Zero) {
    try { Start-Process 'claude://' } catch {}
    for ($i = 0; $i -lt 40 -and $c -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 250; $c = Get-GmClaude }
  }
  [GmWin]::Split($c, $me) | Out-Null
}
function Invoke-GmUnsplit { [GmWin]::Unsplit((Get-GmSelf)) }
'@
  [IO.File]::WriteAllText((Join-Path $dir 'gm.ps1'), $gm, $utf8)

  # ---- 1) Win+Shift+D ----
  $script = Join-Path $dir 'hotkey.ps1'
  $body = @'
. (Join-Path $PSScriptRoot 'gm.ps1')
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
  if ($m.message -ne 0x0312) { continue }
  try {
    # already open: bring it forward. otherwise open it and wait for its window
    if ([GmWin]::Find('0mile') -eq [IntPtr]::Zero) {
      Start-Process -FilePath '__BROWSER__' -ArgumentList '--app=__URL__#split'
      for ($i = 0; $i -lt 40 -and [GmWin]::Find('0mile') -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 250 }
    }
    Invoke-GmSplit
  } catch {}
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
  Start-Sleep -Seconds 6
  $hotkeyOk = -not $p.HasExited

  # ---- 2) zeromile:// -> split / unsplit / This PC / KakaoTalk (these four only) ----
  $launch = Join-Path $dir 'launch.ps1'
  $lbody = @'
param([string]$u)
if ($u -match '^zeromile:(//)?(mypc|kakao|split|unsplit)/?$') { $name = $Matches[2] } else { exit }
if ($name -eq 'mypc') { Start-Process explorer.exe 'shell:MyComputerFolder'; exit }
if ($name -eq 'kakao') {
  $k = @(
    "${env:ProgramFiles(x86)}\Kakao\KakaoTalk\KakaoTalk.exe",
    "$env:ProgramFiles\Kakao\KakaoTalk\KakaoTalk.exe",
    "$env:LOCALAPPDATA\Kakao\KakaoTalk\KakaoTalk.exe"
  ) | Where-Object { Test-Path $_ } | Select-Object -First 1
  if ($k) { Start-Process $k }
  else { (New-Object -ComObject WScript.Shell).Popup('KakaoTalk is not installed in the usual place.', 6, '0mile', 48) | Out-Null }
  exit
}
. (Join-Path $PSScriptRoot 'gm.ps1')
if ($name -eq 'split') { Invoke-GmSplit } else { Invoke-GmUnsplit }
'@
  [IO.File]::WriteAllText($launch, $lbody, $utf8)
  $key = 'HKCU:\Software\Classes\zeromile'
  New-Item -Path "$key\shell\open\command" -Force | Out-Null
  Set-ItemProperty -Path $key -Name '(default)' -Value 'URL:0mile'
  New-ItemProperty -Path $key -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
  Set-ItemProperty -Path "$key\shell\open\command" -Name '(default)' -Value "`"$psExe`" -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$launch`" `"%1`""

  Write-Host ''
  if ($hotkeyOk) { Write-Host '  [완료] 윈도우 + Shift + D : 왼쪽에 클로드, 오른쪽에 0mile 이 열립니다.' -ForegroundColor Green }
  else { Write-Host '  [실패] 윈도우 + Shift + D 를 등록하지 못했습니다. 다른 프로그램이 이미 쓰고 있을 수 있습니다.' -ForegroundColor Yellow }
  Write-Host '  [완료] 0mile 의 전체 화면 켜기 · 내컴퓨터 · 카카오톡이 이 컴퓨터와 연결됐습니다.' -ForegroundColor Green
  Write-Host ''
  Write-Host '  참고: 전체 화면을 켜면 작업 표시줄이 자동 숨김으로 바뀌고, 끄면 원래대로 돌아옵니다.'
  Write-Host '  지우려면: 시작프로그램 폴더(Win+R -> shell:startup)의 [0mile hotkey] 를 지우고,'
  Write-Host '            레지스트리 HKEY_CURRENT_USER\Software\Classes\zeromile 을 지우세요.'
} catch {
  Write-Host ''
  Write-Host ('  설정하지 못했습니다: ' + $_.Exception.Message) -ForegroundColor Red
}
Read-Host '엔터를 누르면 닫힙니다'
