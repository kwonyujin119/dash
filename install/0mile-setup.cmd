@echo off
rem 0mile Windows setup - run once.
rem   1) Win+D (and Win+Shift+D) opens 0mile on the right half and the Claude app on the left half
rem   2) lets the 0mile page arrange those two windows, open "This PC" and KakaoTalk, and search this computer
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

  # ---- can this PC run VBScript? (used to start PowerShell with no window at all) ----
  $wscript = "$env:SystemRoot\System32\wscript.exe"
  $vbsOk = $false
  try {
    $t = Join-Path $dir 'test.vbs'
    [IO.File]::WriteAllText($t, 'WScript.Echo "ok"', [Text.Encoding]::ASCII)
    $vbsOk = ((& "$env:SystemRoot\System32\cscript.exe" //nologo $t 2>$null) -join '') -match 'ok'
    Remove-Item $t -ErrorAction SilentlyContinue
  } catch {}
  $hv = @'
' 0mile: starts the Win+Shift+D listener with no window.
Dim d
d = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & d & "\hotkey.ps1""", 0, False
'@
  [IO.File]::WriteAllText((Join-Path $dir 'hotkey.vbs'), $hv, [Text.Encoding]::ASCII)
  $lv = @'
' 0mile: runs the zeromile:// launcher with no window. Only the five known names get through.
Option Explicit
Dim re, u, m, d
If WScript.Arguments.Count < 1 Then WScript.Quit
u = WScript.Arguments(0)
Set re = New RegExp
re.Pattern = "^zeromile:(//)?(mypc|kakao|split|unsplit|search)/?$"
If Not re.Test(u) Then WScript.Quit
Set m = re.Execute(u)
d = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File """ & d & "\launch.ps1"" zeromile://" & m(0).SubMatches(1), 0, False
'@
  [IO.File]::WriteAllText((Join-Path $dir 'launch.vbs'), $lv, [Text.Encoding]::ASCII)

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

  # ---- Win+D: ask Explorer to stop using it (takes effect after signing out and in again) ----
  $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
  $curKeys = [string](Get-ItemProperty -Path $adv -Name DisabledHotkeys -ErrorAction SilentlyContinue).DisabledHotkeys
  if ($curKeys -notmatch 'D') { Set-ItemProperty -Path $adv -Name DisabledHotkeys -Value ($curKeys + 'D') }
  Remove-Item (Join-Path $dir 'hotkey.txt') -ErrorAction SilentlyContinue

  # ---- 1) Win+D and Win+Shift+D ----
  $script = Join-Path $dir 'hotkey.ps1'
  $body = @'
. (Join-Path $PSScriptRoot 'gm.ps1')
# start the helper the 0mile page talks to (file search, "Windows connected" light). It quits by itself if one is already running.
try { Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $PSScriptRoot 'search.ps1') + '"') -WindowStyle Hidden } catch {}
Add-Type @"
using System; using System.Runtime.InteropServices;
public class GmHotkey {
  [StructLayout(LayoutKind.Sequential)] public struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
  [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint mods, uint vk);
  [DllImport("user32.dll")] public static extern int GetMessage(out MSG msg, IntPtr hWnd, uint min, uint max);
  [DllImport("user32.dll")] public static extern UIntPtr SetTimer(IntPtr hWnd, UIntPtr id, uint ms, IntPtr proc);
}
"@
# MOD_SHIFT 0x4 + MOD_WIN 0x8 + MOD_NOREPEAT 0x4000, 'D' = 0x44
# id 1: Win+Shift+D (MOD_SHIFT 0x4 + MOD_WIN 0x8 + MOD_NOREPEAT 0x4000)   id 2: Win+D (MOD_WIN + MOD_NOREPEAT)   'D' = 0x44
# Win+D belongs to Windows ("show desktop") until Explorer is told to give it up (DisabledHotkeys) and restarted,
# so keep trying every 30 seconds until it is free.
$shiftOk = [GmHotkey]::RegisterHotKey([IntPtr]::Zero, 1, 0x400C, 0x44)
$winOk = [GmHotkey]::RegisterHotKey([IntPtr]::Zero, 2, 0x4008, 0x44)
if (-not $shiftOk -and -not $winOk) { exit 1 }
function Save-State { try { [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'hotkey.txt'), ("shift=$shiftOk win=$winOk")) } catch {} }
Save-State
[void][GmHotkey]::SetTimer([IntPtr]::Zero, [UIntPtr]::Zero, 30000, [IntPtr]::Zero)
$m = New-Object GmHotkey+MSG
while ([GmHotkey]::GetMessage([ref]$m, [IntPtr]::Zero, 0, 0) -gt 0) {
  if ($m.message -eq 0x0113 -and -not $winOk) { $winOk = [GmHotkey]::RegisterHotKey([IntPtr]::Zero, 2, 0x4008, 0x44); if ($winOk) { Save-State } }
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
  if ($vbsOk) { $lnk.TargetPath = $wscript; $lnk.Arguments = "`"$dir\hotkey.vbs`"" }
  else { $lnk.TargetPath = $psExe; $lnk.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`"" }
  $lnk.WindowStyle = 7
  $lnk.Description = '0mile - Win+Shift+D'
  $lnk.Save()
  Start-Process -FilePath $lnk.TargetPath -ArgumentList $lnk.Arguments -WindowStyle Hidden
  Start-Sleep -Seconds 7
  $hotkeyOk = [bool](Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*0mile\hotkey.ps1*' })

  # ---- 3) whole-computer search helper: http://localhost:41041 (answers the 0mile site only) ----
  $search = Join-Path $dir 'search.ps1'
  $sbody = @'
$ErrorActionPreference = 'Stop'
$Port = 41041
$Allowed = '__ORIGIN__'
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
try { $listener.Start() } catch { exit 1 }   # already running

$state = [hashtable]::Synchronized(@{ id = 0; q = ''; done = $true; stop = $false; scanned = 0; note = '' })
$state.dirs  = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
$state.files = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
$state.hits  = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
$state.shown = [hashtable]::Synchronized(@{})

$worker = {
  param($state, $q, $id)
  $seen = @{}
  function Add-Found($list, $full, $snip, $cap) {
    if ($state.id -ne $id -or $list.Count -ge $cap) { return }
    $key = $list.GetHashCode().ToString() + '|' + $full.ToLowerInvariant()
    if ($seen.ContainsKey($key)) { return }
    $seen[$key] = 1
    $state.shown[$full.ToLowerInvariant()] = 1
    [void]$list.Add(@{ n = [IO.Path]::GetFileName($full.TrimEnd('\')); p = [IO.Path]::GetDirectoryName($full.TrimEnd('\')); f = $full; s = $snip })
  }
  # 1) Windows Search index: fast, and the only way to look inside files
  try {
    $c = New-Object -ComObject ADODB.Connection
    $c.Open("Provider=Search.CollectorWorkspace;Extended Properties='Application=Windows';")
    $safe = $q.Replace("'", "''").Replace('"', ' ')
    $like = $safe.Replace('[', '[[]').Replace('%', '[%]').Replace('_', '[_]')
    $rs = $c.Execute("SELECT TOP 400 System.ItemPathDisplay, System.ItemType FROM SystemIndex WHERE SCOPE='file:' AND System.FileName LIKE '%$like%'")
    while (-not $rs.EOF) {
      $path = [string]$rs.Fields.Item(0).Value
      if ($path) { if ([string]$rs.Fields.Item(1).Value -eq 'Directory') { Add-Found $state.dirs $path '' 300 } else { Add-Found $state.files $path '' 500 } }
      $rs.MoveNext()
    }
    $rs.Close()
    $rs = $c.Execute("SELECT TOP 300 System.ItemPathDisplay, System.Search.AutoSummary FROM SystemIndex WHERE SCOPE='file:' AND System.ItemType <> 'Directory' AND CONTAINS(System.Search.Contents, '""$safe*""')")
    while (-not $rs.EOF) {
      $path = [string]$rs.Fields.Item(0).Value
      $sum = [string]$rs.Fields.Item(1).Value
      if ($path) {
        $i = $sum.IndexOf($q, [StringComparison]::OrdinalIgnoreCase)
        if ($i -ge 0) { $a = [Math]::Max(0, $i - 40); $sum = $sum.Substring($a, [Math]::Min($sum.Length - $a, 140)) }
        elseif ($sum.Length -gt 140) { $sum = $sum.Substring(0, 140) }
        Add-Found $state.hits $path (($sum -replace '\s+', ' ').Trim()) 300
      }
      $rs.MoveNext()
    }
    $rs.Close(); $c.Close()
  } catch { $state.note = 'index' }
  # 2) every fixed drive, every folder: names only
  $skipTop = @('windows', 'programdata', '$recycle.bin', 'system volume information', '$windows.~bt', '$winreagent', 'recovery')
  $skipAny = @('appdata', 'node_modules', '.git')
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if ($d.DriveType -ne [IO.DriveType]::Fixed -or -not $d.IsReady) { continue }
    $root = $d.RootDirectory.FullName
    $stack = New-Object System.Collections.Stack
    $stack.Push($root)
    while ($stack.Count -gt 0) {
      if ($state.id -ne $id -or $state.stop) { break }
      if ($state.dirs.Count -ge 300 -and $state.files.Count -ge 500) { break }
      $dir = [string]$stack.Pop()
      try { $subs = [IO.Directory]::GetDirectories($dir) } catch { continue }
      foreach ($sub in $subs) {
        $n = [IO.Path]::GetFileName($sub)
        $low = $n.ToLowerInvariant()
        if ($skipAny -contains $low) { continue }
        if ($dir -eq $root -and $skipTop -contains $low) { continue }
        try { if (([IO.File]::GetAttributes($sub) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { continue } } catch { continue }
        $state.scanned = $state.scanned + 1
        if ($n.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Found $state.dirs $sub '' 300 }
        $stack.Push($sub)
      }
      try { $fs = [IO.Directory]::GetFiles($dir) } catch { continue }
      $state.scanned = $state.scanned + $fs.Length
      foreach ($f in $fs) {
        if ([IO.Path]::GetFileName($f).IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Found $state.files $f '' 500 }
      }
    }
  }
  if ($state.id -eq $id) { $state.done = $true }
}

function Get-Param($req, $name) {
  $m = [regex]::Match($req.RawUrl, '[?&]' + $name + '=([^&]*)')
  if ($m.Success) { return [Uri]::UnescapeDataString($m.Groups[1].Value.Replace('+', ' ')) }
  return ''
}
function Send-Json($res, $obj) {
  $bytes = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 5 -Compress))
  $res.ContentType = 'application/json; charset=utf-8'
  $res.ContentLength64 = $bytes.Length
  $res.OutputStream.Write($bytes, 0, $bytes.Length)
}

$last = Get-Date
while ($listener.IsListening) {
  $task = $listener.GetContextAsync()
  while (-not $task.Wait(1000)) {
  }
  $ctx = $task.Result
  $last = Get-Date
  $req = $ctx.Request
  $res = $ctx.Response
  try {
    $res.Headers.Add('Access-Control-Allow-Origin', $Allowed)
    $res.Headers.Add('Access-Control-Allow-Private-Network', 'true')
    $res.Headers.Add('Access-Control-Allow-Methods', 'GET, OPTIONS')
    $res.Headers.Add('Vary', 'Origin')
    if ($req.HttpMethod -eq 'OPTIONS') { $res.StatusCode = 204 }
    elseif ($req.Headers['Origin'] -ne $Allowed) { $res.StatusCode = 403 }   # only the 0mile site may ask
    else {
      $path = $req.Url.AbsolutePath
      if ($path -eq '/ping') { Send-Json $res @{ ok = $true } }
      elseif ($path -eq '/search') {
        $q = (Get-Param $req 'q').Trim()
        if ($q.Length -lt 1 -or $q.Length -gt 60) { $res.StatusCode = 400 }
        else {
          $state.id = $state.id + 1; $state.q = $q; $state.done = $false; $state.stop = $false; $state.scanned = 0; $state.note = ''
          $state.dirs.Clear(); $state.files.Clear(); $state.hits.Clear(); $state.shown.Clear()
          $ps = [PowerShell]::Create()
          [void]$ps.AddScript($worker.ToString()).AddArgument($state).AddArgument($q).AddArgument($state.id)
          [void]$ps.BeginInvoke()
          Send-Json $res @{ id = $state.id }
        }
      }
      elseif ($path -eq '/poll') {
        Send-Json $res @{ id = $state.id; q = $state.q; done = $state.done; scanned = $state.scanned; note = $state.note; dirs = @($state.dirs.ToArray()); files = @($state.files.ToArray()); hits = @($state.hits.ToArray()) }
      }
      elseif ($path -eq '/stop') { $state.stop = $true; $state.done = $true; Send-Json $res @{ ok = $true } }
      elseif ($path -eq '/reveal') {
        $p = Get-Param $req 'p'
        if ($state.shown.ContainsKey($p.ToLowerInvariant())) { Start-Process explorer.exe "/select,`"$p`""; Send-Json $res @{ ok = $true } }   # only paths this search returned
        else { $res.StatusCode = 404 }
      }
      else { $res.StatusCode = 404 }
    }
  } catch { try { $res.StatusCode = 500 } catch {} }
  try { $res.Close() } catch {}
}
'@
  $sbody = $sbody.Replace('__ORIGIN__', ([Uri]$url).GetLeftPart([UriPartial]::Authority))
  [IO.File]::WriteAllText($search, $sbody, $utf8)
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*0mile\search.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
  Start-Process -FilePath $psExe -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $search + '"') -WindowStyle Hidden   # start it now; from the next sign-in hotkey.ps1 starts it

  # ---- 2) zeromile:// -> split / unsplit / search helper / This PC / KakaoTalk (these only) ----
  $launch = Join-Path $dir 'launch.ps1'
  $lbody = @'
param([string]$u)
if ($u -match '^zeromile:(//)?(mypc|kakao|split|unsplit|search)/?$') { $name = $Matches[2] } else { exit }
if ($name -eq 'search') {
  Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $PSScriptRoot 'search.ps1') + '"') -WindowStyle Hidden
  exit
}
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
  if ($vbsOk) { Set-ItemProperty -Path "$key\shell\open\command" -Name '(default)' -Value "`"$wscript`" `"$dir\launch.vbs`" `"%1`"" }
  else { Set-ItemProperty -Path "$key\shell\open\command" -Name '(default)' -Value "`"$psExe`" -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$launch`" `"%1`"" }

  Write-Host ''
  $hk = ''; try { $hk = [IO.File]::ReadAllText((Join-Path $dir 'hotkey.txt')) } catch {}
  if ($hk -match 'win=True') { Write-Host '  [완료] 윈도우 + D : 왼쪽에 클로드, 오른쪽에 0mile 이 열립니다.' -ForegroundColor Green }
  elseif ($hotkeyOk) { Write-Host '  [대기] 윈도우 + D 는 로그아웃했다가 다시 로그인(또는 재부팅)하면 적용됩니다. 그 전까지는 윈도우 + Shift + D 를 쓰세요.' -ForegroundColor Yellow }
  else { Write-Host '  [실패] 단축키를 등록하지 못했습니다. 다른 프로그램이 이미 쓰고 있을 수 있습니다.' -ForegroundColor Yellow }
  Write-Host '  참고: 윈도우 + D 의 원래 기능(바탕 화면 보기)은 꺼집니다. 되돌리려면 레지스트리'
  Write-Host '        HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced 의 DisabledHotkeys 에서 D 를 지우고 다시 로그인하세요.'
  Write-Host '  [완료] 0mile 의 전체 화면 켜기 · 내컴퓨터 · 카카오톡 · 컴퓨터 전체 파일 찾기가 연결됐습니다.' -ForegroundColor Green
  Write-Host ''
  Write-Host '  [완료] 윈도우 연결은 로그인하면 스스로 켜집니다(화면에 「윈도우 연결됨」).' -ForegroundColor Green
  if ($vbsOk) { Write-Host '  [완료] 파워쉘 창이 보이지 않게 실행합니다.' -ForegroundColor Green } else { Write-Host '  [참고] 이 PC 는 VBScript 가 막혀 있어, 실행할 때 파워쉘 창이 잠깐 보일 수 있습니다.' -ForegroundColor Yellow }
  Write-Host '  참고: 전체 화면을 켜면 작업 표시줄이 자동 숨김으로 바뀌고, 끄면 원래대로 돌아옵니다.'
  Write-Host '  지우려면: 시작프로그램 폴더(Win+R -> shell:startup)의 [0mile hotkey] 를 지우고,'
  Write-Host '            레지스트리 HKEY_CURRENT_USER\Software\Classes\zeromile 을 지우세요.'
} catch {
  Write-Host ''
  Write-Host ('  설정하지 못했습니다: ' + $_.Exception.Message) -ForegroundColor Red
}
Read-Host '엔터를 누르면 닫힙니다'
