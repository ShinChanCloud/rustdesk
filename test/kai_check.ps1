# Runs a build on a clean PC, takes screenshots, and reproduces the stuck keyboard grab.
# The session goes to this same PC with the remote keyboard permission off, so keys cannot loop.
param([string]$App, [string]$Out, [string]$Title = "")
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Out | Out-Null
$rep = Join-Path $Out 'result.txt'
function Say($m) { "$(Get-Date -Format HH:mm:ss) $m" | ForEach-Object { [IO.File]::AppendAllText($rep, "$_`n"); Write-Host $_ } }
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class U {
 public delegate bool EP(IntPtr h, IntPtr l);
 [DllImport("user32")] static extern bool EnumWindows(EP f, IntPtr l); [DllImport("user32")] static extern bool EnumChildWindows(IntPtr h, EP f, IntPtr l);
 [DllImport("user32", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n); [DllImport("user32", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
 [DllImport("user32", CharSet=CharSet.Unicode)] public static extern bool SetWindowText(IntPtr h, string s); [DllImport("user32")] static extern bool IsWindowVisible(IntPtr h); [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
 [StructLayout(LayoutKind.Sequential)] public struct RC { public int l, t, r, b; } [DllImport("user32")] public static extern bool GetWindowRect(IntPtr h, out RC r);
 [DllImport("user32")] public static extern bool PostMessage(IntPtr h, int m, IntPtr w, IntPtr l); [DllImport("user32")] public static extern bool SetCursorPos(int x, int y);
 [DllImport("user32")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int t, bool r); [DllImport("user32")] public static extern bool SetProcessDPIAware(); [DllImport("user32")] public static extern bool ShowWindow(IntPtr h, int n);
 [DllImport("user32")] static extern void mouse_event(int f, int x, int y, int d, IntPtr e); [DllImport("user32")] static extern void keybd_event(byte v, byte s, int f, IntPtr e); [DllImport("user32")] static extern short GetAsyncKeyState(int v);
 public static string Cls(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); } public static string Txt(IntPtr h) { var s = new StringBuilder(256); GetWindowText(h, s, 256); return s.ToString(); }
 public static IntPtr Top(string c, string t) { IntPtr o = IntPtr.Zero; EnumWindows((h, l) => { if (IsWindowVisible(h) && (c == "" || Cls(h) == c) && (t == "" || Txt(h).Contains(t))) { o = h; return false; } return true; }, IntPtr.Zero); return o; }
 public static string All() { var s = new StringBuilder(); EnumWindows((h, l) => { if (IsWindowVisible(h) && Txt(h) != "") s.Append("[" + Cls(h) + " / " + Txt(h) + "] "); return true; }, IntPtr.Zero); return s.ToString(); }
 public static IntPtr View(IntPtr p) { IntPtr o = IntPtr.Zero; EnumChildWindows(p, (h, l) => { if (Cls(h) == "FLUTTERVIEW") { o = h; return false; } return true; }, IntPtr.Zero); return o; }
 public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(200); mouse_event(2, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(4, 0, 0, 0, IntPtr.Zero); }
 // true = the key press went through the hooks to Windows, false = somebody swallowed it
 public static bool Key(byte v) { GetAsyncKeyState(v); keybd_event(v, 0x30, 0, IntPtr.Zero); System.Threading.Thread.Sleep(60); bool d = (GetAsyncKeyState(v) & 0x8000) != 0; keybd_event(v, 0x30, 2, IntPtr.Zero); System.Threading.Thread.Sleep(60); return d; }
}
'@
[void][U]::SetProcessDPIAware()
function Shot($n) {
  $b = [Windows.Forms.SystemInformation]::VirtualScreen; $i = New-Object Drawing.Bitmap $b.Width, $b.Height
  $g = [Drawing.Graphics]::FromImage($i); $g.CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size); $i.Save("$Out\$n.png"); $g.Dispose(); $i.Dispose()
}
function Mid($h) { $r = New-Object U+RC; [void][U]::GetWindowRect($h, [ref]$r); @([int](($r.l + $r.r) / 2), [int](($r.t + $r.b) / 2)) }
function Wait-Top($c, $t, $sec) { for ($i = 0; $i -lt $sec; $i++) { $h = [U]::Top($c, $t); if ($h -ne [IntPtr]::Zero) { return $h }; Start-Sleep 1 }; return [IntPtr]::Zero }
function Count { if (Test-Path $keys) { @(Get-Content $keys).Count } else { 0 } }
function Test-Keys($name) {
  $a = Count; $through = 0; 1..3 | ForEach-Object { if ([U]::Key(0x42)) { $through++ } }; Start-Sleep -Milliseconds 700
  Say "$name | front=[$([U]::Txt([U]::GetForegroundWindow()))] | not swallowed $through/3 | other app received $((Count) - $a)/3"
}
function Set-Conf($theme) {
  $c = "$env:APPDATA\RustDesk\config"; New-Item -ItemType Directory -Force $c | Out-Null
  $u = New-Object Text.UTF8Encoding $false
  [IO.File]::WriteAllText("$c\RustDesk.toml", "id = '123456789'`npassword = '$pw'`nsalt = 'kaitst'`n", $u)
  [IO.File]::WriteAllText("$c\RustDesk2.toml", "[options]`ndirect-server = 'Y'`nverification-method = 'use-permanent-password'`napprove-mode = 'password'`nenable-keyboard = 'N'`n", $u)
  [IO.File]::WriteAllText("$c\RustDesk_local.toml", "[options]`ntheme = '$theme'`nlang = 'ja'`n", $u)
}
$pw = -join ((1..14) | ForEach-Object { [char](Get-Random -InputObject (97..122)) })
$keys = Join-Path $Out 'keys.txt'; $exe = Join-Path $App 'rustdesk.exe'
try { Set-DisplayResolution -Width 1920 -Height 1080 -Force } catch { Say "resolution: $_" }
Start-Sleep 2
foreach ($theme in 'dark', 'light') {
  Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2
  Set-Conf $theme
  Start-Process $exe -WorkingDirectory $App; $m = Wait-Top 'FLUTTER_RUNNER_WIN32_WINDOW' '' 40; Start-Sleep 12
  Say "$theme main window [$([U]::Txt($m))]"; Shot "1_home_$theme"
  $q = New-Object U+RC; [void][U]::GetWindowRect($m, [ref]$q); [U]::Click($q.l + 174, $q.t + 127); Start-Sleep 3; Shot "1_settings_$theme"
}
Say "windows: $([U]::All())"
if ($Title) { [void][U]::SetWindowText($m, $Title); Say "title set to $Title for the test" }
Start-Process $exe -ArgumentList '--connect', '127.0.0.1', '--password', $pw -WorkingDirectory $App
$rw = Wait-Top 'RustdeskMultiWindow' '' 40
if ($rw -eq [IntPtr]::Zero) { Shot '2_no_session'; Say 'NG no session window'; exit 1 }
Start-Sleep 12; [void][U]::MoveWindow($rw, 40, 40, 1300, 900, $true); Start-Sleep 3; Shot '2_session'
Say "windows: $([U]::All())"
Start-Process powershell -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$PSScriptRoot\kai_probe.ps1", '-File', $keys
$pb = Wait-Top '' 'KaiProbe' 30; Start-Sleep 2
# the console windows must not cover the remote window
while (($cw = [U]::Top('ConsoleWindowClass', '')) -ne [IntPtr]::Zero -and $n++ -lt 5) { [void][U]::ShowWindow($cw, 0); Start-Sleep -Milliseconds 300 }
$p = Mid $pb; $r = Mid $rw; $v = [U]::View($rw)
[U]::Click($p[0], $p[1]); Start-Sleep 1; Test-Keys 'T0 other app, never grabbed'
[U]::Click($r[0], $r[1]); Start-Sleep 2; Test-Keys 'T1 remote window in front'; Shot '3_remote_front'
[U]::Click($p[0], $p[1]); Start-Sleep 2; Test-Keys 'T2 back to the other app'
$l = [IntPtr]((450 -shl 16) -bor 650)
[void][U]::PostMessage($v, 0x201, [IntPtr]1, $l); Start-Sleep -Milliseconds 80; [void][U]::PostMessage($v, 0x202, [IntPtr]0, $l); Start-Sleep 2
Test-Keys 'T3 late click arrives behind the other app'; Shot '4_late_click'
Start-Sleep 5; Test-Keys 'T3b five seconds later'
[U]::Click($r[0], $r[1]); Start-Sleep 2; Test-Keys 'T4 remote window in front again'
[U]::Click($p[0], $p[1]); Start-Sleep 2; Test-Keys 'T5 back to the other app again'
Get-ChildItem "$env:APPDATA\RustDesk\log" -Recurse -File | ForEach-Object { Get-Content $_.FullName -Encoding UTF8 | Select-String '\[grab\]|panic' } | ForEach-Object { $_.Line } | Out-File "$Out\grab_log.txt" -Encoding utf8
Get-Process rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force
