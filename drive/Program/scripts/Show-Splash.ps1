<#
    Show-Splash.ps1 - the RetroBat start video, with RetroBat loading behind it.
    ---------------------------------------------------------------------------
    Steven, 2026-11-30: "is there some way for retrobat to load behind the
    splashscreen and show a little loading circle in the corner while the
    splash is going, and then 'Ready' with an A button ... Pressing it before
    that could keep the splash going, but after will skip the rest."

    PLAY starts this instead of RetroBat.exe when RetroBat's intro is switched
    on (retrobat.ini [SplashScreen] EnableIntro=1). It:
      1. plays the video full screen (RetroBat's own pick: RandomVideo or
         FileName, from emulationstation\.emulationstation\video, or FilePath)
      2. starts RetroBat underneath with RetroBat's own intro switched off for
         this one start (put back as soon as RetroBat is up)
      3. bottom-right: a spinning circle and "Loading RetroBat" while it loads,
         then a green A and "Ready"
      4. A, Start or Enter once Ready: the video stops and RetroBat comes to the
         front. Before Ready a press just says "Almost ready". If the video ends
         first it waits on its last frame with the circle; if RetroBat is ready
         when the video ends, it goes straight in.
    Any video length works; there is nothing to trim.
    Log: _Wizard\Cache\logs\splash.log. ASCII ONLY, Windows PowerShell 5.1.
#>
param([string]$Root = '')
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
if ($Root -eq '') { $Root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent }
$Ws = Join-Path $Root '_Wizard'
$LogFile = Join-Path $Ws 'Cache\logs\splash.log'
function Write-SpLog([string]$m) { try { Add-Content -LiteralPath $LogFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m) } catch { } }
$rbExe = Join-Path $Root 'RetroBat.exe'
$ini = Join-Path $Root 'retrobat.ini'

function Start-RetroBatPlain { try { Start-Process -FilePath $rbExe -WorkingDirectory $Root } catch { Write-SpLog ('could not start RetroBat: ' + $_.Exception.Message) } }

# --- which video, the way RetroBat itself would pick -----------------------
function Get-IniValue([string]$Text, [string]$Key) { $m = [regex]::Match($Text, '(?m)^\s*' + $Key + '\s*=\s*"?([^"\r\n]*)"?'); if ($m.Success) { return $m.Groups[1].Value.Trim() } return '' }
$iniText = ''
try { $iniText = [System.IO.File]::ReadAllText($ini) } catch { }
$vdir = Get-IniValue $iniText 'FilePath'
if ($vdir -eq '' -or $vdir -eq 'default') { $vdir = Join-Path $Root 'emulationstation\.emulationstation\video' }
$vids = @(Get-ChildItem -LiteralPath $vdir -File -ErrorAction SilentlyContinue | Where-Object { @('.mp4', '.wmv', '.avi', '.mkv', '.webm') -contains $_.Extension.ToLower() })
$video = $null
if ((Get-IniValue $iniText 'RandomVideo') -eq '1' -and $vids.Count -gt 0) { $video = ($vids | Get-Random).FullName }
else { $fn = Get-IniValue $iniText 'FileName'; if ($fn -ne '') { $p = Join-Path $vdir $fn; if (Test-Path -LiteralPath $p) { $video = $p } } }
if ($null -eq $video -and $vids.Count -gt 0) { $video = $vids[0].FullName }
if ($null -eq $video) { Write-SpLog 'no video, starting RetroBat as usual'; Start-RetroBatPlain; exit 0 }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class SpPad {
  [StructLayout(LayoutKind.Sequential)] public struct GP { public ushort b; public byte lt; public byte rt; public short lx; public short ly; public short rx; public short ry; }
  [StructLayout(LayoutKind.Sequential)] public struct ST { public uint n; public GP g; }
  [DllImport("xinput1_4.dll")] static extern int XInputGetState(int i, out ST s);
  public static int Buttons() { int b = 0; for (int i = 0; i < 4; i++) { ST s; try { if (XInputGetState(i, out s) == 0) b |= s.g.b; } catch { } } return b; }
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
}
'@

# (2026-11-30, Steven: "retrobat finishes loading in the background and then
# both the intro video and retrobat make sounds at the same time") RetroBat's
# own sound is muted (Windows' per-program mute, like the volume mixer) from
# the moment it starts until you go in; then it is switched straight back on.
$spAudioCs = @'
using System; using System.Runtime.InteropServices;
public static class SpAudio {
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumerator { }
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDeviceEnumerator { [PreserveSig] int EnumAudioEndpoints(int f, int s, out IntPtr d); [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice dev); }
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IMMDevice { [PreserveSig] int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o); }
  [Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionManager2 { [PreserveSig] int GetAudioSessionControl(IntPtr a, int b, out IntPtr c); [PreserveSig] int GetSimpleAudioVolume(IntPtr a, int b, out IntPtr c); [PreserveSig] int GetSessionEnumerator(out IAudioSessionEnumerator e); }
  [Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionEnumerator { [PreserveSig] int GetCount(out int n); [PreserveSig] int GetSession(int i, out IAudioSessionControl2 s); }
  [Guid("bfb7ff88-7239-4fc9-8fa2-07c950be9c6d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface IAudioSessionControl2 {
    [PreserveSig] int GetState(out int s); [PreserveSig] int GetDisplayName(out IntPtr n); [PreserveSig] int SetDisplayName(IntPtr n, IntPtr g);
    [PreserveSig] int GetIconPath(out IntPtr p); [PreserveSig] int SetIconPath(IntPtr p, IntPtr g); [PreserveSig] int GetGroupingParam(out Guid g);
    [PreserveSig] int SetGroupingParam(IntPtr g, IntPtr c); [PreserveSig] int RegisterAudioSessionNotification(IntPtr n); [PreserveSig] int UnregisterAudioSessionNotification(IntPtr n);
    [PreserveSig] int GetSessionIdentifier(out IntPtr s); [PreserveSig] int GetSessionInstanceIdentifier(out IntPtr s); [PreserveSig] int GetProcessId(out uint pid);
  }
  [Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ISimpleAudioVolume { [PreserveSig] int SetMasterVolume(float v, ref Guid c); [PreserveSig] int GetMasterVolume(out float v); [PreserveSig] int SetMute(bool m, ref Guid c); [PreserveSig] int GetMute(out bool m); }
  // Mutes or unmutes every sound of one program (by process id) on the default speakers. Returns how many it touched.
  public static int SetMute(int pid, bool mute) { return Walk(pid, 0, mute, 0f); }
  // Sets one program's own volume (0 to 1), as the volume mixer would.
  public static int SetVolume(int pid, float v) { return Walk(pid, 1, false, Math.Max(0f, Math.Min(1f, v))); }
  // A program's own volume now (0 to 1), or -1 when it has no sound yet.
  public static float GetVolume(int pid) { lastVol = -1f; Walk(pid, 2, false, 0f); return lastVol; }
  static float lastVol = -1f;
  static int Walk(int pid, int what, bool mute, float vol) {
    int hit = 0;
    try {
      IMMDeviceEnumerator en = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
      IMMDevice dev; if (en.GetDefaultAudioEndpoint(0, 1, out dev) != 0) return 0;
      Guid iid = typeof(IAudioSessionManager2).GUID; object o;
      if (dev.Activate(ref iid, 23, IntPtr.Zero, out o) != 0) return 0;
      IAudioSessionEnumerator se; if (((IAudioSessionManager2)o).GetSessionEnumerator(out se) != 0) return 0;
      int n; se.GetCount(out n);
      for (int i = 0; i < n; i++) {
        IAudioSessionControl2 c; if (se.GetSession(i, out c) != 0 || c == null) continue;
        uint p; if (c.GetProcessId(out p) != 0) continue;
        if ((int)p != pid) continue;
        ISimpleAudioVolume v = c as ISimpleAudioVolume; if (v == null) continue;
        Guid z = Guid.Empty;
        if (what == 0) v.SetMute(mute, ref z);
        else if (what == 1) v.SetMasterVolume(vol, ref z);
        else { float f; if (v.GetMasterVolume(out f) == 0 && f > lastVol) lastVol = f; }
        hit++;
      }
    } catch { }
    return hit;
  }
}
'@
try { Add-Type -TypeDefinition $spAudioCs } catch { Write-SpLog ('mute helper: ' + $_.Exception.Message) }
$script:esPid = 0; $script:origVol = 1.0; $script:fadeIn = $false
function Set-EsMute([bool]$m) { if ($script:esPid -gt 0) { try { [void][SpAudio]::SetMute($script:esPid, $m) } catch { } } }
# (2026-11-30, Steven: "the retrobat music was in full fledged gang mode") going in, RetroBat's
# sound comes up from silence over about three seconds instead of all at once
function Start-EsFadeIn {
    if ($script:esPid -le 0) { return }
    try { [void][SpAudio]::SetVolume($script:esPid, 0); [void][SpAudio]::SetMute($script:esPid, $false); $script:fadeIn = $true } catch { Set-EsMute $false }
}
function Invoke-EsFadeIn {
    if (-not $script:fadeIn) { return }
    $script:fadeIn = $false
    for ($k = 1; $k -le 30; $k++) { try { [void][SpAudio]::SetVolume($script:esPid, [float]($script:origVol * $k / 30.0)) } catch { }; Start-Sleep -Milliseconds 100 }
}
function Restore-EsSound { Set-EsMute $false; if ($script:esPid -gt 0) { try { [void][SpAudio]::SetVolume($script:esPid, [float]$script:origVol) } catch { } } }
# RetroBat's window stays hidden while it loads (it used to flash up in front for a moment)
function Show-EsWindow { if ($script:esHandle -ne [IntPtr]::Zero) { try { [void][SpPad]::ShowWindow($script:esHandle, 9); [void][SpPad]::SetForegroundWindow($script:esHandle) } catch { } } }

# --- RetroBat's own intro off for this one start ---------------------------
$introWas = Get-IniValue $iniText 'EnableIntro'
function Set-Intro([string]$v) {
    try {
        $t = [System.IO.File]::ReadAllText($ini)
        $t2 = [regex]::Replace($t, '(?m)^(\s*EnableIntro\s*=\s*)\d', ('${1}' + $v))
        if ($t2 -ne $t) { [System.IO.File]::WriteAllText($ini, $t2, (New-Object System.Text.UTF8Encoding($false))) }
    } catch { Write-SpLog ('retrobat.ini: ' + $_.Exception.Message) }
}
$script:introRestored = $false
function Restore-Intro { if (-not $script:introRestored -and $introWas -eq '1') { Set-Intro '1'; $script:introRestored = $true } }

# --- the window -------------------------------------------------------------
$w = New-Object System.Windows.Window
$w.Title = 'RetroBat start video'
$w.WindowStyle = 'None'; $w.ResizeMode = 'NoResize'; $w.WindowState = 'Maximized'; $w.Topmost = $true
$w.Background = [System.Windows.Media.Brushes]::Black; $w.ShowInTaskbar = $false; $w.Cursor = [System.Windows.Input.Cursors]::None
$grid = New-Object System.Windows.Controls.Grid
$me = New-Object System.Windows.Controls.MediaElement
$me.LoadedBehavior = 'Manual'; $me.UnloadedBehavior = 'Manual'; $me.Stretch = 'Uniform'
$me.Source = New-Object System.Uri($video)
[void]$grid.Children.Add($me)

$badge = New-Object System.Windows.Controls.Border
$badge.HorizontalAlignment = 'Right'; $badge.VerticalAlignment = 'Bottom'; $badge.Margin = '0,0,44,40'
$badge.CornerRadius = '22'; $badge.Padding = '16,10,22,10'
$badge.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(150, 10, 10, 16))
$row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
# the spinning circle: a three-quarter ring
$ring = New-Object System.Windows.Shapes.Ellipse
$ring.Width = 26; $ring.Height = 26; $ring.StrokeThickness = 3.5; $ring.Margin = '0,0,12,0'
$ring.Stroke = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(255, 210, 122))
$ring.StrokeDashArray = [System.Windows.Media.DoubleCollection]::Parse('5 2.2')
$ring.RenderTransformOrigin = '0.5,0.5'
$rot = New-Object System.Windows.Media.RotateTransform; $ring.RenderTransform = $rot
$spin = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 360, (New-Object System.Windows.Duration ([TimeSpan]::FromSeconds(1.1))))
$spin.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
$rot.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $spin)
# the A button, shown when ready
$abtn = New-Object System.Windows.Controls.Border
$abtn.Width = 30; $abtn.Height = 30; $abtn.CornerRadius = '15'; $abtn.Margin = '0,0,12,0'; $abtn.Visibility = 'Collapsed'
$abtn.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(82, 178, 72))
$at = New-Object System.Windows.Controls.TextBlock; $at.Text = 'A'; $at.FontSize = 17; $at.FontWeight = 'Bold'; $at.Foreground = [System.Windows.Media.Brushes]::White
$at.HorizontalAlignment = 'Center'; $at.VerticalAlignment = 'Center'; $abtn.Child = $at
$label = New-Object System.Windows.Controls.TextBlock
$label.Text = 'Loading RetroBat'; $label.FontSize = 20; $label.VerticalAlignment = 'Center'; $label.FontFamily = New-Object System.Windows.Media.FontFamily('Segoe UI Semibold')
$label.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(236, 232, 255))
[void]$row.Children.Add($ring); [void]$row.Children.Add($abtn); [void]$row.Children.Add($label)
$badge.Child = $row; $badge.Opacity = 0
[void]$grid.Children.Add($badge)
$w.Content = $grid

# --- state --------------------------------------------------------------------
$script:ready = $false; $script:ended = $false; $script:done = $false
$script:esHandle = [IntPtr]::Zero; $script:calm = 0; $script:lastCpu = $null; $script:handleAt = $null
$script:started = Get-Date; $script:prevPad = 0; $script:nudgeUntil = [DateTime]::MinValue

# --- (2026-12-05) asking RetroBat itself whether it has finished loading ------
#  Steven: "the intro says it's ready, then I click A, and it opens and it's
#  still loading." The old rule called RetroBat ready once it had used little
#  CPU for 1.5 s, but loading game lists from the USB drive is mostly WAITING
#  on the drive, which looks calm. RetroBat's EmulationStation has a small
#  built-in web server on this computer only (http://127.0.0.1:1234) that
#  starts after the systems and game lists are loaded, and /isIdle says
#  "true" once nothing is still busy. So: Ready = that answer. The question
#  is asked in the background (HttpClient task, checked on later ticks) so
#  the video never stutters. If the server never answers (switched off in a
#  future RetroBat), the old CPU rule takes over after 25 s, made stricter
#  (3 s calm), and 60 s is the cap either way. Original:
#  Show-Splash.ps1.before-readycheck.
$script:http = $null; $script:httpTask = $null; $script:httpSeen = $false
try {
    Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
    $script:http = New-Object System.Net.Http.HttpClient
    $script:http.Timeout = [TimeSpan]::FromSeconds(2)
} catch { $script:http = $null }
# $true once RetroBat says it is idle. Never waits.
function Test-EsIdle {
    if ($null -eq $script:http) { return $false }
    $t = $script:httpTask
    if ($null -eq $t) {
        try { $script:httpTask = $script:http.GetStringAsync('http://127.0.0.1:1234/isIdle') } catch { $script:httpTask = $null }
        return $false
    }
    if (-not $t.IsCompleted) { return $false }
    $script:httpTask = $null
    if ($t.Status -ne 'RanToCompletion') { return $false }
    $script:httpSeen = $true
    return ([string]$t.Result -match 'true')
}

function Enter-RetroBat([string]$Why) {
    if ($script:done) { return }
    $script:done = $true
    Write-SpLog ('into RetroBat (' + $Why + ')')
    try { $me.Stop() } catch { }
    Start-EsFadeIn
    Restore-Intro
    Show-EsWindow
    $w.Topmost = $false
    try { $w.Close() } catch { }
    Show-EsWindow
}
function Set-Ready {
    if ($script:ready) { return }
    $script:ready = $true
    Write-SpLog ('RetroBat ready after {0:N1} s' -f ((Get-Date) - $script:started).TotalSeconds)
    Restore-Intro
    $ring.Visibility = 'Collapsed'; $abtn.Visibility = 'Visible'; $label.Text = 'Ready'
    if ($script:ended) { Enter-RetroBat 'video over, ready' }
}
# A press: in when ready; before that, a short "almost ready"
function Invoke-Press {
    if ($script:ready) { Enter-RetroBat 'pressed'; return }
    $label.Text = 'Almost ready...'; $script:nudgeUntil = (Get-Date).AddSeconds(1.5)
}

$me.Add_MediaEnded({
    $script:ended = $true
    if ($script:ready) { Enter-RetroBat 'video over, ready' }
    else { try { $me.Pause() } catch { } }   # wait on the last frame, the circle keeps going
})
$me.Add_MediaFailed({ Write-SpLog ('video failed: ' + $_.ErrorException.Message); $script:ended = $true })
$w.Add_KeyDown({ param($s, $e) if (@('Return', 'Space', 'Escape') -contains [string]$e.Key) { Invoke-Press } })
$w.Add_MouseLeftButtonUp({ Invoke-Press })

# every quarter second: the pad, RetroBat's window, and staying in front
$tick = New-Object System.Windows.Threading.DispatcherTimer
$tick.Interval = [TimeSpan]::FromMilliseconds(100)
$script:tickN = 0
$tick.Add_Tick({
    if ($script:done) { $tick.Stop(); return }
    $b = [SpPad]::Buttons(); $new = $b -band (-bnot $script:prevPad); $script:prevPad = $b
    if (($new -band 0x1000) -ne 0 -or ($new -band 0x0010) -ne 0) { Invoke-Press }   # A or Start
    if (-not $script:ready -and $script:nudgeUntil -ne [DateTime]::MinValue -and (Get-Date) -gt $script:nudgeUntil) { $label.Text = 'Loading RetroBat'; $script:nudgeUntil = [DateTime]::MinValue }
    $script:tickN++
    # until RetroBat's window has been caught and hidden: every tick (a tenth of a second), so it never shows through
    $early = ($script:esHandle -eq [IntPtr]::Zero)
    if (-not $early -and $script:tickN % 5 -ne 0) { return }
    $w.Topmost = $false; $w.Topmost = $true
    $es = Get-Process -Name 'emulationstation' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $es) {
        if ($script:esPid -ne $es.Id) { $script:esPid = $es.Id }
        if ($script:origVol -eq 1.0) { try { $v = [SpAudio]::GetVolume($es.Id); if ($v -gt 0.01) { $script:origVol = [double]$v } } catch { } }
        Set-EsMute $true
    }
    if ($script:ready) { return }
    if ($early -and $script:tickN % 5 -ne 0 -and $null -eq $es) { return }
    if ($null -eq $es) {
        if (((Get-Date) - $script:started).TotalSeconds -gt 120) { Write-SpLog 'RetroBat never appeared'; Restore-Intro; Enter-RetroBat 'gave up waiting' }
        return
    }
    if ($script:esHandle -eq [IntPtr]::Zero) {
        try { $es.Refresh() } catch { }
        if ($es.MainWindowHandle -ne [IntPtr]::Zero) {
            $script:esHandle = $es.MainWindowHandle; $script:handleAt = Get-Date; Restore-Intro
            try { [void][SpPad]::ShowWindow($script:esHandle, 0) } catch { }   # hidden until you go in
        }
        return
    }
    # its window is up: ready when RetroBat itself says it is idle (see Test-EsIdle)
    $since = ((Get-Date) - $script:handleAt).TotalSeconds
    if (Test-EsIdle) { Write-SpLog 'RetroBat says it is done loading'; Set-Ready; return }
    # no answer at all from its web server: the old rule, stricter, after 25 s
    $cpu = $null; try { $es.Refresh(); $cpu = $es.TotalProcessorTime.TotalSeconds } catch { }
    if ($null -ne $cpu -and $null -ne $script:lastCpu) {
        if (($cpu - $script:lastCpu) -lt 0.12) { $script:calm++ } else { $script:calm = 0 }
    }
    $script:lastCpu = $cpu
    if (-not $script:httpSeen -and $since -gt 25 -and $script:calm -ge 6) { Write-SpLog 'no answer from RetroBat, went by how busy it was'; Set-Ready; return }
    if ($since -gt 60) { Write-SpLog 'waited 60 s, calling it ready'; Set-Ready }
})

$w.Add_ContentRendered({
    $me.Play()
    $fade = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, (New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(600))))
    $fade.BeginTime = [TimeSpan]::FromSeconds(1)
    $badge.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fade)
    # RetroBat starts underneath, with its own intro off for this start only
    if ($introWas -eq '1') { Set-Intro '0' }
    Start-RetroBatPlain
    Write-SpLog ('playing ' + [System.IO.Path]::GetFileName($video) + ', RetroBat starting underneath')
    $script:prevPad = [SpPad]::Buttons()
    $tick.Start()
})
$w.Add_Closed({ if (-not $script:fadeIn) { Restore-EsSound }; Show-EsWindow; Restore-Intro })

try {
    $app = New-Object System.Windows.Application
    $app.ShutdownMode = 'OnMainWindowClose'
    [void]$app.Run($w)
} catch {
    Write-SpLog ('splash failed: ' + $_.Exception.Message)
    Restore-EsSound; Show-EsWindow
    Restore-Intro
    if (-not (Get-Process -Name 'emulationstation', 'retrobat' -ErrorAction SilentlyContinue)) { Start-RetroBatPlain }
}
# after the window: RetroBat's sound rises gently, then everything is put back the way it was
Invoke-EsFadeIn
Restore-EsSound
Show-EsWindow
Restore-Intro

# (2026-12-04) RetroBat's menu only reads the controller while its window is
# the one in front. Check that it really is, take it back if not, and write
# down what was in front instead, so a menu that ignores the controller can
# be traced.
function Get-FgName {
    try { $fp = [uint32]0; [void][SpPad]::GetWindowThreadProcessId([SpPad]::GetForegroundWindow(), [ref]$fp); return (Get-Process -Id $fp -ErrorAction Stop).ProcessName } catch { return '?' }
}
if ($script:esHandle -ne [IntPtr]::Zero) {
    for ($fi = 1; $fi -le 3; $fi++) {
        Start-Sleep -Milliseconds 700
        if ([SpPad]::GetForegroundWindow() -eq $script:esHandle) { Write-SpLog ('RetroBat is in front (check ' + $fi + ')'); break }
        $was = Get-FgName
        [SpPad]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [SpPad]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
        [void][SpPad]::SetForegroundWindow($script:esHandle)
        Write-SpLog ('RetroBat was NOT in front (' + $was + ' was); brought it forward (check ' + $fi + ')')
    }
}
