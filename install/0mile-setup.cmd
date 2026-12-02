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
  function Stop-Helper($name) { Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*0mile\$name*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force } }
  function Test-Helper($name) { [bool](Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*0mile\$name*" }) }
  # stop the running helpers first so their files can be replaced
  try { Add-Type -Namespace ZmSetup -Name U -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string n); [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);'; [void][ZmSetup.U]::ShowWindow([ZmSetup.U]::FindWindow('Shell_TrayWnd', [NullString]::Value), 8) } catch {}   # bring the taskbar back if a stopped helper left it hidden
  Stop-Helper 'hotkey.ps1'; Stop-Helper 'search.ps1'; Start-Sleep -Milliseconds 600
  Remove-Item (Join-Path $dir 'headless.txt') -ErrorAction SilentlyContinue
  Get-ChildItem $dir -Filter '*.dll' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  [IO.File]::WriteAllText((Join-Path $dir 'hotkey.vbs'), $hv, [Text.Encoding]::ASCII)
  [IO.File]::WriteAllText((Join-Path $dir 'launch.vbs'), $lv, [Text.Encoding]::ASCII)
  # ---- windowless starter: a tiny program with no console of its own that starts PowerShell with "create no window".
  #      Nothing can flash on screen this way. It only accepts the fixed names below. If this PC will not build or run it, we fall back to VBScript.
  $runExe = Join-Path $dir '0mile-run.exe'
  $runSrc = @'
using System; using System.Diagnostics; using System.IO; using System.Text.RegularExpressions;
public static class ZmRun {
  [STAThread] public static int Main(string[] a) {
    try {
      if (a.Length < 1) return 1;
      string dir = Path.GetDirectoryName(System.Reflection.Assembly.GetExecutingAssembly().Location);
      string script, extra = "";
      if (a[0] == "hotkey") script = "hotkey.ps1";
      else if (a[0] == "search") script = "search.ps1";
      else {
        Match m = Regex.Match(a[0], "^zeromile:(//)?(mypc|kakao|split|unsplit|search)/?$");
        if (!m.Success) return 1;
        script = "launch.ps1"; extra = " zeromile://" + m.Groups[2].Value;
      }
      ProcessStartInfo si = new ProcessStartInfo();
      si.FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell\\v1.0\\powershell.exe");
      si.Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + Path.Combine(dir, script) + "\"" + extra;
      si.UseShellExecute = false; si.CreateNoWindow = true; si.WorkingDirectory = dir;
      Process.Start(si);
      return 0;
    } catch { return 1; }
  }
}
'@
  $exeOk = $false
  try {
    Remove-Item $runExe -Force -ErrorAction SilentlyContinue
    Add-Type -TypeDefinition $runSrc -OutputAssembly $runExe -OutputType WindowsApplication -ErrorAction Stop
    $exeOk = Test-Path $runExe
  } catch { $exeOk = $false }
  # ---- cursor point over every program (the Claude app too): a small see-through circle that follows the mouse. Clicks pass straight through it. ----
  $curExe = Join-Path $dir '0mile-cursor.exe'
  $curSrc = @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Runtime.InteropServices; using System.Windows.Forms;
public class ZmCursor : Form {
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hh, uint f);
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X; public int Y; }
  const int D = 24, HOLE = 12;
  System.Windows.Forms.Timer tm = new System.Windows.Forms.Timer();
  int lx = -9999, ly = -9999, n = 0;
  public ZmCursor() {
    FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; TopMost = true; StartPosition = FormStartPosition.Manual;
    AutoScaleMode = AutoScaleMode.None; BackColor = Color.FromArgb(255, 170, 0); Opacity = 0.55; Width = D; Height = D; Left = -200; Top = -200;
    // ring, not a filled dot: the pixels right under the pointer stay untouched, so color pickers (eyedropper) read the real color
    GraphicsPath g = new GraphicsPath(); g.AddEllipse(0, 0, D, D); Region rg = new Region(g);
    GraphicsPath hole = new GraphicsPath(); hole.AddEllipse(D / 2 - HOLE / 2, D / 2 - HOLE / 2, HOLE, HOLE); rg.Exclude(hole); Region = rg;
    tm.Interval = 15; tm.Tick += delegate { Step(); }; tm.Start();
  }
  protected override bool ShowWithoutActivation { get { return true; } }
  // layered + click-through + no taskbar button + topmost + never takes focus
  protected override CreateParams CreateParams { get { CreateParams c = base.CreateParams; c.ExStyle |= 0x80000 | 0x20 | 0x80 | 0x8 | 0x08000000; return c; } }
  void Step() {
    POINT p; if (!GetCursorPos(out p)) return;
    n++; if (p.X == lx && p.Y == ly && n % 66 != 0) return;   // still: only re-assert "on top" about once a second
    lx = p.X; ly = p.Y;
    SetWindowPos(Handle, (IntPtr)(-1), p.X - D / 2, p.Y - D / 2, D, D, 0x0010 | 0x0040);
  }
  [STAThread] public static void Main() {
    bool first; System.Threading.Mutex mx = new System.Threading.Mutex(true, "0mile-cursor", out first); if (!first) return;
    try { if (!SetProcessDpiAwarenessContext((IntPtr)(-4))) SetProcessDPIAware(); } catch { try { SetProcessDPIAware(); } catch { } }
    Application.Run(new ZmCursor()); GC.KeepAlive(mx);
  }
}
'@
  $curOk = $false
  try {
    Get-Process -Name '0mile-cursor' -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 300
    Remove-Item $curExe -Force -ErrorAction SilentlyContinue
    Add-Type -TypeDefinition $curSrc -OutputAssembly $curExe -OutputType WindowsApplication -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -ErrorAction Stop
    $curOk = Test-Path $curExe
    if ($curOk -and -not (Test-Path (Join-Path $dir 'cursor.off'))) { Start-Process -FilePath $curExe }
  } catch { $curOk = $false }

  # ---- shared: find windows, put Claude on the left half and 0mile on the right half ----
  $gm = @'
function Use-Cs($name, $src) {
  # load the compiled copy if there is one; compile once and keep it otherwise (the compiler is a console program: running it every time could flash a window)
  $dll = Join-Path $PSScriptRoot ($name + '.dll')
  if (Test-Path $dll) { try { Add-Type -Path $dll -ErrorAction Stop; return } catch {} }
  try { Add-Type -TypeDefinition $src -OutputAssembly $dll -ErrorAction Stop; Add-Type -Path $dll -ErrorAction Stop } catch { Add-Type -TypeDefinition $src }
}
$gmSrc = @"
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
  // ---- taskbar stays away while 0mile is being used ----
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string name);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string name);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  static bool tbHidden = false, tbAuto = false;
  // ABM_GETSTATE = 4
  public static bool IsAutoHide() { APPBARDATA d = new APPBARDATA(); d.cbSize = Marshal.SizeOf(typeof(APPBARDATA)); return (SHAppBarMessage(4, ref d).ToUInt64() & 1) != 0; }
  // SW_HIDE = 0, SW_SHOWNA = 8. Main taskbar and the ones on other monitors.
  public static void ShowTray(bool show) {
    IntPtr t = FindWindow("Shell_TrayWnd", null);
    if (t != IntPtr.Zero && IsWindowVisible(t) != show) ShowWindow(t, show ? 8 : 0);
    IntPtr s = IntPtr.Zero; int guard = 0;
    while ((s = FindWindowEx(IntPtr.Zero, s, "Shell_SecondaryTrayWnd", null)) != IntPtr.Zero && guard++ < 16) if (IsWindowVisible(s) != show) ShowWindow(s, show ? 8 : 0);
  }
  static bool IsClaude(IntPtr h) {
    try { uint pid; GetWindowThreadProcessId(h, out pid); return pid != 0 && System.Diagnostics.Process.GetProcessById((int)pid).ProcessName.ToLowerInvariant() == "claude"; } catch { return false; }
  }
  // called about once a second.
  //  - a 0mile window is open: the taskbar is put on auto-hide (so it takes no room)
  //  - 0mile or the Claude app is the window in front: the taskbar is hidden completely (it does not pop up at the screen edge)
  //  - another program is in front (or the Start menu): it shows again in its auto-hide way
  //  - no 0mile window: everything is put back
  public static void TaskbarTick(bool enabled) {
    IntPtr me = enabled ? Find("0mile") : IntPtr.Zero;
    if (me == IntPtr.Zero) {
      if (tbHidden) { ShowTray(true); tbHidden = false; }
      if (tbAuto) { TaskbarAutoHide(false); tbAuto = false; }
      return;
    }
    if (!IsAutoHide()) { TaskbarAutoHide(true); tbAuto = true; }
    IntPtr fg = GetForegroundWindow();
    bool front = fg == me || IsClaude(fg);
    if (!front && fg != IntPtr.Zero) { StringBuilder s = new StringBuilder(64); GetWindowText(fg, s, 64); front = s.ToString().StartsWith("0mile", StringComparison.Ordinal); }
    if (front) { ShowTray(false); tbHidden = true; }
    else if (tbHidden) { ShowTray(true); tbHidden = false; }
  }
  static void Place(IntPtr hw, int x, int y, int w, int h) {
    if (hw == IntPtr.Zero) return;
    ShowWindow(hw, 9);                                   // SW_RESTORE
    SetWindowPos(hw, IntPtr.Zero, x, y, w, h, 0x0044);   // SWP_NOZORDER | SWP_SHOWWINDOW
  }
  // left / right halves of the monitor that holds the right window (0mile)
  public delegate bool MonProc(IntPtr hMon, IntPtr hdc, ref RECT r, IntPtr data);
  [DllImport("user32.dll")] public static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonProc f, IntPtr data);
  [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
  // every monitor, left to right
  public static System.Collections.Generic.List<RECT> Monitors() {
    System.Collections.Generic.List<RECT> l = new System.Collections.Generic.List<RECT>();
    EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, delegate(IntPtr m, IntPtr d, ref RECT r, IntPtr x) { l.Add(r); return true; }, IntPtr.Zero);
    l.Sort(delegate(RECT a, RECT b) { return a.L != b.L ? a.L.CompareTo(b.L) : a.T.CompareTo(b.T); });
    return l;
  }
  // two or more monitors: Claude fills the left monitor and 0mile fills the one to its right.
  // one monitor: left / right halves of that monitor (as before).
  public static bool Split(IntPtr left, IntPtr right) {
    IntPtr anchor = right != IntPtr.Zero ? right : left;
    if (anchor == IntPtr.Zero) return false;
    IntPtr oldCtx = IntPtr.Zero;
    try { oldCtx = SetThreadDpiAwarenessContext((IntPtr)(-4)); } catch { }   // real pixels, so monitors with different scaling are placed correctly
    try {
      System.Collections.Generic.List<RECT> ms = new System.Collections.Generic.List<RECT>();
      try { ms = Monitors(); } catch { }
      if (ms.Count >= 2) {
        TaskbarAutoHide(true);
        RECT a = ms[0], b = ms[1];
        Place(left, a.L, a.T, a.R - a.L, a.B - a.T);
        Place(right, b.L, b.T, b.R - b.L, b.B - b.T);
        if (left != IntPtr.Zero) ShowWindow(left, 3);     // SW_MAXIMIZE on the monitor it was just moved to
        if (right != IntPtr.Zero) ShowWindow(right, 3);
        if (right != IntPtr.Zero) SetForegroundWindow(right);
        return true;
      }
      MONITORINFO mi = new MONITORINFO(); mi.cb = Marshal.SizeOf(typeof(MONITORINFO));
      if (!GetMonitorInfo(MonitorFromWindow(anchor, 2), ref mi)) return false;
      TaskbarAutoHide(true);
      int x = mi.rcMonitor.L, y = mi.rcMonitor.T, w = mi.rcMonitor.R - mi.rcMonitor.L, h = mi.rcMonitor.B - mi.rcMonitor.T, half = w / 2;
      Place(left, x, y, half, h);
      Place(right, x + half, y, w - half, h);
      if (right != IntPtr.Zero) SetForegroundWindow(right);
      return true;
    } finally { if (oldCtx != IntPtr.Zero) { try { SetThreadDpiAwarenessContext(oldCtx); } catch { } } }
  }
  public static void Unsplit(IntPtr w) {
    TaskbarAutoHide(false);
    if (w != IntPtr.Zero) ShowWindow(w, 3);              // SW_MAXIMIZE
  }
}
"@
Use-Cs 'gmwin' $gmSrc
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
  try { . (Join-Path $dir 'gm.ps1') } catch {}   # builds gmwin.dll now, while this window is open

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
try { if (Test-Path (Join-Path $PSScriptRoot '0mile-run.exe')) { Start-Process -FilePath (Join-Path $PSScriptRoot '0mile-run.exe') -ArgumentList 'search' } else { Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $PSScriptRoot 'search.ps1') + '"') -WindowStyle Hidden } } catch {}
$hkSrc = @"
using System; using System.Runtime.InteropServices;
public class GmHotkey {
  [StructLayout(LayoutKind.Sequential)] public struct MSG { public IntPtr hwnd; public uint message; public IntPtr wParam; public IntPtr lParam; public uint time; public int x; public int y; }
  [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint mods, uint vk);
  [DllImport("user32.dll")] public static extern int GetMessage(out MSG msg, IntPtr hWnd, uint min, uint max);
  [DllImport("user32.dll")] public static extern UIntPtr SetTimer(IntPtr hWnd, UIntPtr id, uint ms, IntPtr proc);
}
"@
Use-Cs 'gmhotkey' $hkSrc
# cursor point over every program (turned off from the 0mile page -> cursor.off)
try { $ce = Join-Path $PSScriptRoot '0mile-cursor.exe'; if ((Test-Path $ce) -and -not (Test-Path (Join-Path $PSScriptRoot 'cursor.off'))) { Start-Process -FilePath $ce } } catch {}
# MOD_SHIFT 0x4 + MOD_WIN 0x8 + MOD_NOREPEAT 0x4000, 'D' = 0x44
# id 1: Win+Shift+D (MOD_SHIFT 0x4 + MOD_WIN 0x8 + MOD_NOREPEAT 0x4000)   id 2: Win+D (MOD_WIN + MOD_NOREPEAT)   'D' = 0x44
# Win+D belongs to Windows ("show desktop") until Explorer is told to give it up (DisabledHotkeys) and restarted,
# so keep trying every 30 seconds until it is free.
$shiftOk = [GmHotkey]::RegisterHotKey([IntPtr]::Zero, 1, 0x400C, 0x44)
$winOk = [GmHotkey]::RegisterHotKey([IntPtr]::Zero, 2, 0x4008, 0x44)
if (-not $shiftOk -and -not $winOk) { exit 1 }
function Save-State { try { [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'hotkey.txt'), ("shift=$shiftOk win=$winOk")) } catch {} }
Save-State
try { [GmWin]::ShowTray($true) } catch {}   # in case an earlier run ended while the taskbar was hidden
$tbOff = Join-Path $PSScriptRoot 'taskbar.off'
$tick = 0
[void][GmHotkey]::SetTimer([IntPtr]::Zero, [UIntPtr]::Zero, 1000, [IntPtr]::Zero)
$m = New-Object GmHotkey+MSG
while ([GmHotkey]::GetMessage([ref]$m, [IntPtr]::Zero, 0, 0) -gt 0) {
  if ($m.message -eq 0x0113) {
    $tick++
    try { [GmWin]::TaskbarTick(-not (Test-Path $tbOff)) } catch {}
    if (-not $winOk -and $tick % 30 -eq 0) { $winOk = [GmHotkey]::RegisterHotKey([IntPtr]::Zero, 2, 0x4008, 0x44); if ($winOk) { Save-State } }
  }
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
  $sh = New-Object -ComObject WScript.Shell
  $lnk = $sh.CreateShortcut((Join-Path ([Environment]::GetFolderPath('Startup')) '0mile hotkey.lnk'))
  $lnk.WindowStyle = 7
  $lnk.Description = '0mile - Win+Shift+D'
  function Set-Starter {
    if ($exeOk) { $lnk.TargetPath = $runExe; $lnk.Arguments = 'hotkey' }
    elseif ($vbsOk) { $lnk.TargetPath = $wscript; $lnk.Arguments = "`"$dir\hotkey.vbs`"" }
    else { $lnk.TargetPath = $psExe; $lnk.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`"" }
    $lnk.Save()
    Start-Process -FilePath $lnk.TargetPath -ArgumentList $lnk.Arguments -WindowStyle Hidden
    Start-Sleep -Seconds 7
    return (Test-Helper 'hotkey.ps1')
  }
  $hotkeyOk = Set-Starter
  if (-not $hotkeyOk -and $exeOk) {
    # the windowless starter did not work on this PC (blocked by a security rule?): remove it and use the next way
    $script:exeOk = $false; $exeOk = $false
    Remove-Item $runExe -Force -ErrorAction SilentlyContinue
    $hotkeyOk = Set-Starter
  }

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
$state.seen  = [hashtable]::Synchronized(@{})
# fast walker: compiled code, every drive at the same time, file names kept in memory (re-read when older than 10 minutes)
$state.fast = $false
$cs = @"
using System;
using System.IO;
using System.Collections;
using System.Collections.Generic;
using System.Threading;
public static class ZmWalk {
  class Dr { public List<string> dirs = new List<string>(); public List<string[]> files = new List<string[]>(); public DateTime at; }
  static readonly Dictionary<string, Dr> cache = new Dictionary<string, Dr>();
  static readonly object G = new object();
  static readonly char SEP = Path.DirectorySeparatorChar;
  static readonly string[] skipTop = { "windows", "programdata", "\u0024recycle.bin", "system volume information", "\u0024windows.~bt", "\u0024winreagent", "recovery" };
  static readonly string[] skipAny = { "appdata", "node_modules", ".git" };
  const int CAPD = 300, CAPF = 500;
  public static int FreshMinutes = 10;

  static bool Alive(Hashtable st, int id) {
    try { return (int)st["id"] == id && !(bool)st["stop"]; } catch { return false; }
  }
  static void Add(Hashtable st, int id, string listName, string tag, string full, int cap) {
    lock (G) {
      if (!Alive(st, id)) return;
      ArrayList list = (ArrayList)st[listName];
      if (list.Count >= cap) return;
      string low = full.ToLowerInvariant();
      Hashtable seen = (Hashtable)st["seen"];
      if (seen.ContainsKey(tag + low)) return;
      seen[tag + low] = 1;
      ((Hashtable)st["shown"])[low] = 1;
      string t = full.TrimEnd(SEP);
      int i = t.LastIndexOf(SEP);
      Hashtable h = new Hashtable();
      h["n"] = i >= 0 ? t.Substring(i + 1) : t;
      h["p"] = i >= 0 ? t.Substring(0, i) : "";
      h["f"] = full; h["s"] = "";
      list.Add(h);
    }
  }
  static bool Full(Hashtable st) {
    return ((ArrayList)st["dirs"]).Count >= CAPD && ((ArrayList)st["files"]).Count >= CAPF;
  }
  static string Join(string dir, string n) { return dir[dir.Length - 1] == SEP ? dir + n : dir + SEP + n; }
  static void Count(Hashtable st, int id, int n) {
    lock (G) { if (Alive(st, id)) st["scanned"] = (int)st["scanned"] + n; }
  }

  // q == null: only build the name list (warm-up). Returns true when the whole drive was read.
  static bool Walk(string root, string q, Hashtable st, int id, Dr o) {
    Stack<string> stack = new Stack<string>();
    stack.Push(root);
    while (stack.Count > 0) {
      if (q != null && (!Alive(st, id) || Full(st))) return false;
      string dir = stack.Pop();
      FileSystemInfo[] es;
      try { es = new DirectoryInfo(dir).GetFileSystemInfos(); } catch { continue; }
      List<string> names = new List<string>();
      foreach (FileSystemInfo e in es) {
        string n; FileAttributes a;
        try { n = e.Name; a = e.Attributes; } catch { continue; }
        if ((a & FileAttributes.Directory) != 0) {
          string low = n.ToLowerInvariant();
          if (Array.IndexOf(skipAny, low) >= 0) continue;
          if (dir == root && Array.IndexOf(skipTop, low) >= 0) continue;
          if ((a & FileAttributes.ReparsePoint) != 0) continue;
          string sub = Join(dir, n);
          if (q != null && n.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0) Add(st, id, "dirs", "d|", sub, CAPD);
          stack.Push(sub);
        } else {
          names.Add(n);
          if (q != null && n.IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0) Add(st, id, "files", "f|", Join(dir, n), CAPF);
        }
      }
      o.dirs.Add(dir); o.files.Add(names.ToArray());
      if (q != null) Count(st, id, es.Length);
    }
    return true;
  }
  static void FromCache(Dr c, string q, Hashtable st, int id) {
    int n = 0;
    for (int i = 0; i < c.dirs.Count; i++) {
      if ((i & 1023) == 0 && (!Alive(st, id) || Full(st))) break;
      string dir = c.dirs[i];
      string t = dir.TrimEnd(SEP);
      int k = t.LastIndexOf(SEP);
      if (k >= 0 && t.IndexOf(q, k + 1, StringComparison.OrdinalIgnoreCase) >= 0) Add(st, id, "dirs", "d|", dir, CAPD);
      string[] fs = c.files[i];
      n += fs.Length + 1;
      for (int j = 0; j < fs.Length; j++)
        if (fs[j].IndexOf(q, StringComparison.OrdinalIgnoreCase) >= 0) Add(st, id, "files", "f|", Join(dir, fs[j]), CAPF);
    }
    Count(st, id, n);
  }
  static void One(string root, string q, Hashtable st, int id) {
    Dr c = null;
    lock (G) { cache.TryGetValue(root, out c); }
    if (c != null && q != null) {
      FromCache(c, q, st, id);                                             // instant answer from the remembered names
      if ((DateTime.UtcNow - c.at).TotalMinutes < FreshMinutes) return;    // fresh enough: no need to read the disk again
    }
    Dr o = new Dr();
    if (Walk(root, q, st, id, o)) { o.at = DateTime.UtcNow; lock (G) { cache[root] = o; } }
  }
  static List<string> Roots() {
    List<string> r = new List<string>();
    foreach (DriveInfo d in DriveInfo.GetDrives()) {
      try { if (d.DriveType == DriveType.Fixed && d.IsReady) r.Add(d.RootDirectory.FullName); } catch { }
    }
    return r;
  }
  static void Each(List<string> roots, string q, Hashtable st, int id, bool wait, ThreadPriority pr) {
    List<Thread> ts = new List<Thread>();
    foreach (string r0 in roots) {
      string root = r0;
      Thread t = new Thread(delegate() { try { One(root, q, st, id); } catch { } });
      t.IsBackground = true; t.Priority = pr; t.Start(); ts.Add(t);
    }
    if (wait) foreach (Thread t in ts) t.Join();
  }
  // every fixed drive at the same time; returns when all are finished or the search was replaced/stopped
  public static void Run(Hashtable st, string q, int id) { Each(Roots(), q, st, id, true, ThreadPriority.BelowNormal); }
  // read all names once in the background so the first search is already fast
  public static void Warm() { Each(Roots(), null, null, 0, false, ThreadPriority.Lowest); }
  public static void RunIn(string root, Hashtable st, string q, int id) { List<string> r = new List<string>(); r.Add(root); Each(r, q, st, id, true, ThreadPriority.Normal); }
  public static void WarmIn(string root) { One(root, null, null, 0); }
}
"@
function Use-Cs($name, $src) {
  # load the compiled copy if there is one; compile once and keep it otherwise (the compiler is a console program: running it every time could flash a window)
  $dll = Join-Path $PSScriptRoot ($name + '.dll')
  if (Test-Path $dll) { try { Add-Type -Path $dll -ErrorAction Stop; return } catch {} }
  try { Add-Type -TypeDefinition $src -OutputAssembly $dll -ErrorAction Stop; Add-Type -Path $dll -ErrorAction Stop } catch { Add-Type -TypeDefinition $src }
}
try { Use-Cs 'zmwalk' $cs; $state.fast = $true; [ZmWalk]::Warm() } catch {}
# bring another program's window to the front (used by the 0mile taskbar)
$fgSrc = @"
using System; using System.Runtime.InteropServices;
public static class ZmFg {
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool on);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  public static bool Go(IntPtr h) {
    if (!IsWindow(h)) return false;
    if (IsIconic(h)) ShowWindow(h, 9);
    uint pid; uint ft = GetWindowThreadProcessId(GetForegroundWindow(), out pid), me = GetCurrentThreadId();
    bool at = ft != 0 && ft != me && AttachThreadInput(me, ft, true);
    BringWindowToTop(h);
    bool ok = SetForegroundWindow(h);
    if (at) AttachThreadInput(me, ft, false);
    if (!ok) { keybd_event(0x12, 0, 0, UIntPtr.Zero); keybd_event(0x12, 0, 2, UIntPtr.Zero); ok = SetForegroundWindow(h); }   // Windows refused: tap Alt once and try again
    return ok;
  }
}
"@
$state.fg = $false
$state.apps = @{}
# file types the page may ask to open with their own program (documents, pictures, media - no programs, no scripts, no macro files)
$OpenExt = 'hwp', 'hwpx', 'hwt', 'hml', 'cell', 'show', 'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'odt', 'rtf', 'txt', 'csv', 'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp', 'mp4', 'mov', 'mp3', 'wav', 'm4a'
try { Get-ChildItem (Join-Path $PSScriptRoot 'open') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-14) } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue } catch {}   # old copies
# browsers that can hold installed web apps: where their data is and which program starts an app
$Browsers = @()
foreach ($b in @(
  @{ data = "$env:LOCALAPPDATA\Google\Chrome\User Data"; exes = @("$env:ProgramFiles\Google\Chrome\Application\chrome_proxy.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome_proxy.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome_proxy.exe", "$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") },
  @{ data = "$env:LOCALAPPDATA\Microsoft\Edge\User Data"; exes = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge_proxy.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge_proxy.exe", "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") },
  @{ data = "$env:LOCALAPPDATA\Naver\Naver Whale\User Data"; exes = @("$env:ProgramFiles\Naver\Naver Whale\Application\whale_proxy.exe", "${env:ProgramFiles(x86)}\Naver\Naver Whale\Application\whale_proxy.exe", "$env:LOCALAPPDATA\Naver\Naver Whale\Application\whale_proxy.exe", "$env:ProgramFiles\Naver\Naver Whale\Application\whale.exe", "${env:ProgramFiles(x86)}\Naver\Naver Whale\Application\whale.exe", "$env:LOCALAPPDATA\Naver\Naver Whale\Application\whale.exe") }
)) { $exe = $b.exes | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1; if ($exe) { $Browsers += @{ data = $b.data; exe = $exe } } }
try { Use-Cs 'zmfg' $fgSrc; $state.fg = $true } catch {}

$worker = {
  param($state, $q, $id)
  function Add-Found($list, $tag, $full, $snip, $cap) {
    if ($state.id -ne $id -or $list.Count -ge $cap) { return }
    $key = $tag + $full.ToLowerInvariant()
    if ($state.seen.ContainsKey($key)) { return }
    $state.seen[$key] = 1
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
      if ($path) { if ([string]$rs.Fields.Item(1).Value -eq 'Directory') { Add-Found $state.dirs 'd|' $path '' 300 } else { Add-Found $state.files 'f|' $path '' 500 } }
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
        Add-Found $state.hits 'h|' $path (($sum -replace '\s+', ' ').Trim()) 300
      }
      $rs.MoveNext()
    }
    $rs.Close(); $c.Close()
  } catch { $state.note = 'index' }
  # 2) every fixed drive, every folder: names only
  $skipTop = @('windows', 'programdata', '$recycle.bin', 'system volume information', '$windows.~bt', '$winreagent', 'recovery')
  $skipAny = @('appdata', 'node_modules', '.git')
  $fastDone = $false
  if ($state.fast) { try { [ZmWalk]::Run($state, $q, $id); $fastDone = $true } catch {} }
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if ($fastDone) { break }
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
        if ($n.IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Found $state.dirs 'd|' $sub '' 300 }
        $stack.Push($sub)
      }
      try { $fs = [IO.Directory]::GetFiles($dir) } catch { continue }
      $state.scanned = $state.scanned + $fs.Length
      foreach ($f in $fs) {
        if ([IO.Path]::GetFileName($f).IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) { Add-Found $state.files 'f|' $f '' 500 }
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
    $res.Headers.Add('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
    $res.Headers.Add('Access-Control-Allow-Headers', 'Content-Type')
    $res.Headers.Add('Vary', 'Origin')
    if ($req.HttpMethod -eq 'OPTIONS') { $res.StatusCode = 204 }
    elseif ($req.Headers['Origin'] -ne $Allowed) { $res.StatusCode = 403 }   # only the 0mile site may ask
    else {
      $path = $req.Url.AbsolutePath
      if ($path -eq '/ping') { Send-Json $res @{ ok = $true; v = 9; cur = [bool](Get-Process -Name '0mile-cursor' -ErrorAction SilentlyContinue); tb = -not (Test-Path (Join-Path $PSScriptRoot 'taskbar.off')) } }
      elseif ($path -eq '/open' -or $path -eq '/opened' -or $path -eq '/openget') {
        # open a file kept in 0mile with its own program (Hangul, PDF viewer ...): the page sends the file, it is saved under 0mile\open\<id>\ and started.
        # Only document / picture / media types are accepted - never programs or scripts. /opened and /openget let the page take the saved changes back.
        $id = Get-Param $req 'id'
        $nm = ((Get-Param $req 'name') -replace '[\\/:*?"<>|\x00-\x1f]', '_').Trim().TrimEnd('.')
        $ext = [IO.Path]::GetExtension($nm).TrimStart('.').ToLowerInvariant()
        if ($id -cmatch '^[A-Za-z0-9_-]{1,80}$' -and $nm.Length -ge 1 -and $nm.Length -le 150 -and ($OpenExt -contains $ext)) {
          $od = Join-Path (Join-Path $PSScriptRoot 'open') $id
          $fp = Join-Path $od $nm
          if ($path -eq '/open') {
            if ($req.HttpMethod -ne 'POST' -or $req.ContentLength64 -gt 314572800) { $res.StatusCode = 400 }
            else {
              New-Item -ItemType Directory -Force $od | Out-Null
              $wrote = $false
              try { $fs = [IO.File]::Create($fp); try { $req.InputStream.CopyTo($fs) } finally { $fs.Close() }; $wrote = $true } catch {}   # cannot write: it is already open in its program
              if (Test-Path $fp) { Start-Process -FilePath $fp; Send-Json $res @{ ok = $true; fresh = $wrote; m = [string](Get-Item $fp).LastWriteTimeUtc.Ticks } }
              else { Send-Json $res @{ ok = $false } }
            }
          }
          elseif (-not (Test-Path $fp)) { $res.StatusCode = 404 }
          elseif ($path -eq '/opened') { $gi = Get-Item $fp; Send-Json $res @{ m = [string]$gi.LastWriteTimeUtc.Ticks; size = $gi.Length } }
          else {
            try {
              $fs = [IO.File]::Open($fp, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
              try { $res.ContentType = 'application/octet-stream'; $res.ContentLength64 = $fs.Length; $fs.CopyTo($res.OutputStream) } finally { $fs.Close() }
            } catch { $res.StatusCode = 423 }
          }
        } else { $res.StatusCode = 400 }
      }
      elseif ($path -eq '/frame') {
        # can this address be shown inside the 0mile browser? Sites that send X-Frame-Options or "frame-ancestors" refuse to be embedded.
        $u = Get-Param $req 'u'
        $can = $true; $known = $false
        if ($u.Length -le 300 -and $u -cmatch '^https://[A-Za-z0-9.\-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~/%\-]*)?(\?[A-Za-z0-9._~/%&=+\-]*)?$') {
          try {
            $rq = [Net.HttpWebRequest]::Create($u); $rq.Method = 'GET'; $rq.Timeout = 3500; $rq.ReadWriteTimeout = 3500; $rq.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
            $rs = $rq.GetResponse()
            $x = [string]$rs.Headers['X-Frame-Options']; $c = [string]$rs.Headers['Content-Security-Policy']
            $rs.Close(); $known = $true
            if ($x -or $c -match 'frame-ancestors') { $can = $false }
          } catch {}
        }
        Send-Json $res @{ ok = $can; known = $known }
      }
      elseif ($path -eq '/wins') {
        # programs that have a window (one per program), for the 0mile taskbar
        if ($null -eq $icons) { $icons = @{}; $icond = New-Object System.Collections.ArrayList; try { Add-Type -AssemblyName System.Drawing } catch {} }
        $skip = 'TextInputHost', 'ShellExperienceHost', 'SearchHost', 'StartMenuExperienceHost', 'LockApp', '0mile-cursor', 'explorer_dummy'
        $w = @(Get-Process | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero -and $_.MainWindowTitle -and ($skip -notcontains $_.ProcessName) -and -not $_.MainWindowTitle.StartsWith('0mile') } | Select-Object -First 30 | ForEach-Object {
          # k = number of this program's icon (asked once through /icon), -1 when the icon cannot be read
          $k = -1
          try { $pth = [string]$_.Path; if ($pth) { if (-not $icons.ContainsKey($pth)) { $icons[$pth] = -1; $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($pth); if ($ico) { $bm = $ico.ToBitmap(); $ms = New-Object IO.MemoryStream; $bm.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); [void]$icond.Add([Convert]::ToBase64String($ms.ToArray())); $icons[$pth] = $icond.Count - 1; $ms.Dispose(); $bm.Dispose(); $ico.Dispose() } }; $k = [int]$icons[$pth] } } catch {}
          @{ h = [string]$_.MainWindowHandle.ToInt64(); t = [string]$_.MainWindowTitle; n = [string]$_.ProcessName; k = $k } })
        Send-Json $res @{ w = $w }
      }
      elseif ($path -eq '/icon') {
        $k = Get-Param $req 'k'
        if ($k -match '^[0-9]{1,5}$' -and [int]$k -lt $icond.Count) { Send-Json $res @{ i = [string]$icond[[int]$k] } } else { Send-Json $res @{ i = '' } }
      }
      elseif ($path -eq '/focus') {
        $h = Get-Param $req 'h'
        $ok = $false
        if ($state.fg -and $h -match '^[0-9]{1,19}$') { try { $ok = [ZmFg]::Go([IntPtr][long]$h) } catch {} }
        Send-Json $res @{ ok = [bool]$ok }
      }
      elseif ($path -eq '/taskbar') {
        $tf = Join-Path $PSScriptRoot 'taskbar.off'
        if ((Get-Param $req 'on') -eq '0') { [IO.File]::WriteAllText($tf, '1') } else { Remove-Item $tf -ErrorAction SilentlyContinue }
        Send-Json $res @{ ok = $true }
      }
      elseif ($path -eq '/cursor') {
        $ce = Join-Path $PSScriptRoot '0mile-cursor.exe'; $coff = Join-Path $PSScriptRoot 'cursor.off'
        if ((Get-Param $req 'on') -eq '0') { [IO.File]::WriteAllText($coff, '1'); Get-Process -Name '0mile-cursor' -ErrorAction SilentlyContinue | Stop-Process -Force }
        elseif (Test-Path $ce) { Remove-Item $coff -ErrorAction SilentlyContinue; Start-Process -FilePath $ce }
        Send-Json $res @{ ok = $true }
      }
      elseif ($path -eq '/app') {
        # open a web address as an app window (no tabs, no address bar). https only, plain characters only.
        $u = Get-Param $req 'u'
        if ($u.Length -le 300 -and $u -cmatch '^https://[A-Za-z0-9.\-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~/%\-]*)?(\?[A-Za-z0-9._~/%&=+\-]*)?(#[A-Za-z0-9._~/%&=+\-]*)?$') {
          # 1) is this site installed as an app (PWA) in Chrome, Edge or Whale on this PC? then start that installed app itself.
          #    The page sends the app ids it worked out from the site's address; an installed app has a folder named after its id.
          $hit = $state.apps[$u]
          if (-not $hit) {
            $ids = @((Get-Param $req 'ids') -split ',' | Where-Object { $_ -cmatch '^[a-p]{32}$' } | Select-Object -First 12)
            :find foreach ($b in $Browsers) {
              if (-not (Test-Path $b.data)) { continue }
              foreach ($pf in @(Get-ChildItem $b.data -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' })) {
                foreach ($id in $ids) {
                  if ((Test-Path (Join-Path $pf.FullName "Web Applications\_crx_$id")) -or (Test-Path (Join-Path $pf.FullName "Web Applications\Manifest Resources\$id"))) { $hit = @{ exe = $b.exe; profile = $pf.Name; id = $id }; break find }
                }
              }
            }
            if ($hit) { $state.apps[$u] = $hit }
          }
          if ($hit) { Start-Process -FilePath $hit.exe -ArgumentList ('--profile-directory="' + $hit.profile + '"'), ('--app-id=' + $hit.id) }
          else { Start-Process -FilePath '__BROWSER__' -ArgumentList ('--app=' + $u) }   # 2) not installed: an app-style window of the browser
          Send-Json $res @{ ok = $true; app = [bool]$hit }
        }
        else { $res.StatusCode = 400 }
      }
      elseif ($path -eq '/search') {
        $q = (Get-Param $req 'q').Trim()
        if ($q.Length -lt 1 -or $q.Length -gt 60) { $res.StatusCode = 400 }
        else {
          $state.id = $state.id + 1; $state.q = $q; $state.done = $false; $state.stop = $false; $state.scanned = 0; $state.note = ''
          $state.dirs.Clear(); $state.files.Clear(); $state.hits.Clear(); $state.shown.Clear(); $state.seen.Clear()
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
  $sbody = $sbody.Replace('__ORIGIN__', ([Uri]$url).GetLeftPart([UriPartial]::Authority)).Replace('__BROWSER__', $browser)
  [IO.File]::WriteAllText($search, $sbody, $utf8)
  Stop-Helper 'search.ps1'
  if ($exeOk) { Start-Process -FilePath $runExe -ArgumentList 'search' }
  else { Start-Process -FilePath $psExe -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $search + '"') -WindowStyle Hidden }   # start it now; from the next sign-in hotkey.ps1 starts it

  # ---- 2) zeromile:// -> split / unsplit / search helper / This PC / KakaoTalk (these only) ----
  $launch = Join-Path $dir 'launch.ps1'
  $lbody = @'
param([string]$u)
if ($u -match '^zeromile:(//)?(mypc|kakao|split|unsplit|search)/?$') { $name = $Matches[2] } else { exit }
if ($name -eq 'search') {
  if (Test-Path (Join-Path $PSScriptRoot '0mile-run.exe')) { Start-Process -FilePath (Join-Path $PSScriptRoot '0mile-run.exe') -ArgumentList 'search' } else { Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $PSScriptRoot 'search.ps1') + '"') -WindowStyle Hidden }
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
  if ($exeOk) { Set-ItemProperty -Path "$key\shell\open\command" -Name '(default)' -Value "`"$runExe`" `"%1`"" }
  elseif ($vbsOk) { Set-ItemProperty -Path "$key\shell\open\command" -Name '(default)' -Value "`"$wscript`" `"$dir\launch.vbs`" `"%1`"" }
  else { Set-ItemProperty -Path "$key\shell\open\command" -Name '(default)' -Value "`"$psExe`" -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$launch`" `"%1`"" }

  Write-Host ''
  $hk = ''; try { $hk = [IO.File]::ReadAllText((Join-Path $dir 'hotkey.txt')) } catch {}
  if ($hk -match 'win=True') { Write-Host '  [완료] 윈도우 + D : 왼쪽에 클로드, 오른쪽에 0mile 이 열립니다.' -ForegroundColor Green }
  elseif ($hotkeyOk) { Write-Host '  [대기] 윈도우 + D 는 로그아웃했다가 다시 로그인(또는 재부팅)하면 적용됩니다. 그 전까지는 윈도우 + Shift + D 를 쓰세요.' -ForegroundColor Yellow }
  else { Write-Host '  [실패] 단축키를 등록하지 못했습니다. 다른 프로그램이 이미 쓰고 있을 수 있습니다.' -ForegroundColor Yellow }
  Write-Host '  참고: 윈도우 + D 의 원래 기능(바탕 화면 보기)은 꺼집니다. 되돌리려면 레지스트리'
  Write-Host '        HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced 의 DisabledHotkeys 에서 D 를 지우고 다시 로그인하세요.'
  Write-Host '  [완료] 모니터가 두 대 이상이면 왼쪽 모니터에 클로드, 오른쪽 모니터에 0mile 을 가득 띄웁니다. 한 대면 지금처럼 반반입니다.' -ForegroundColor Green
  Write-Host '  [완료] 0mile 의 전체 화면 켜기 · 내컴퓨터 · 카카오톡 · 컴퓨터 전체 파일 찾기가 연결됐습니다.' -ForegroundColor Green
  Write-Host ''
  Write-Host '  [완료] 윈도우 연결은 로그인하면 스스로 켜집니다(화면에 「윈도우 연결됨」).' -ForegroundColor Green
  if ($exeOk) { Write-Host '  [완료] 파워쉘 창 없이 실행합니다 (창 없는 시작 프로그램 방식).' -ForegroundColor Green }
  elseif ($vbsOk) { Write-Host '  [참고] 창 없는 시작 프로그램을 이 PC 에서 쓸 수 없어 VBScript 숨김 방식으로 실행합니다.' -ForegroundColor Yellow }
  else { Write-Host '  [참고] 이 PC 는 두 방식이 모두 막혀 있어, 실행할 때 파워쉘 창이 잠깐 보일 수 있습니다.' -ForegroundColor Yellow }
  Start-Sleep -Seconds 2
  if ($curOk) { Write-Host '  [완료] 커서 포인트가 클로드를 포함한 모든 프로그램 위에서 보입니다. (끄기: 0mile 설명서의 「커서 포인트 끄기」)' -ForegroundColor Green } else { Write-Host '  [참고] 모든 프로그램 위 커서 포인트는 이 PC 에서 만들지 못했습니다. 0mile 화면 안에서만 보입니다.' -ForegroundColor Yellow }
  Write-Host '  [완료] 0mile(또는 클로드)을 쓰는 동안 윈도우 작업 표시줄이 뜨지 않습니다. 다른 프로그램으로 가면 다시 나옵니다. (끄기: 0mile 의 「배치」 창)' -ForegroundColor Green
  Write-Host '  [완료] 0mile 아래쪽 시작줄에 지금 열려 있는 윈도우 프로그램이 나오고, 누르면 그 창으로 넘어갑니다.' -ForegroundColor Green
  Write-Host '  [완료] 0mile 폴더의 파일을 「열기」로 한글 · PDF 등 원래 프로그램에서 바로 엽니다. 저장하면 0mile 에 다시 담깁니다.' -ForegroundColor Green
  Write-Host '  [완료] kwonyujin 폴더의 바로가기는 PC 에 설치된 앱(크롬 · 엣지 · 웨일에 설치한 것)이 있으면 그 앱으로, 없으면 앱 창으로 열립니다.' -ForegroundColor Green
  if (Test-Helper 'search.ps1') { Write-Host '  [완료] 파일 찾기 도우미: 모든 드라이브를 동시에 찾고, 파일 이름을 기억해 두 번째부터는 바로 찾습니다.' -ForegroundColor Green }
  Write-Host '  참고: 전체 화면을 켜면 작업 표시줄이 자동 숨김으로 바뀌고, 끄면 원래대로 돌아옵니다.'
  Write-Host '  지우려면: 시작프로그램 폴더(Win+R -> shell:startup)의 [0mile hotkey] 를 지우고,'
  Write-Host '            레지스트리 HKEY_CURRENT_USER\Software\Classes\zeromile 을 지우세요.'
} catch {
  Write-Host ''
  Write-Host ('  설정하지 못했습니다: ' + $_.Exception.Message) -ForegroundColor Red
}
Read-Host '엔터를 누르면 닫힙니다'
