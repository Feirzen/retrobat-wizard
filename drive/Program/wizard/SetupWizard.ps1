<#
    SetupWizard.ps1
    ---------------------------------------------------------------------------
    The front end. Two ways in, both .bat files at the DRIVE ROOT:

        PLAY.bat                         runs this with -Play: silent checks,
                                         a window only if something needs a
                                         decision, then RetroBat launches
        Steven the Setup Wizard.bat      opens the full window on purpose

    Tabs: Play, Health, Profiles, Saves, Features, Help. Saves (added 2026-08-29)
    is a window over Backups\Saves\ and shares scripts\SaveIndex.ps1 with the
    Buttons\Browse My Saves.bat button. Features (added 2026-08-31) is a
    window over _Wizard\Settings\features.ini and shares scripts\Features.ps1
    with the Buttons\Show My Features.bat button.

    The window is a convenience layer over the engines that already exist -
    it reads _Wizard\Cache\status.json (written by Check-DriveHealth.ps1)
    and the profile system, and its Fix buttons run the same scripts the
    Buttons run. If this window ever breaks, everything
    still works from those buttons.

    THE PLAY FLOW (-Play):
      1. RetroBat already running?            -> do nothing, it is on screen
      2. RetroBat's version changed since     -> "Putting your settings back"
         last launch (a RetroBat update)?        runs the six repair steps
      3. New computer with no profile?        -> offer the detected tier
         Profile applied for another machine? -> offer to switch
      4. Anything RED in the health check?    -> say so, offer Fix / Play anyway
      5. Launch RetroBat.
    When nothing needs a decision, no window appears at all.

    Everything is logged to _Wizard\Cache\logs\wizard.log, because the
    .bat launches this with a hidden console - without the log, a failure
    here would be invisible (the exact silent-failure trap the customization
    record warns about).

    Help (added 2026-09-02, Phase 7) is a window over scripts\HelpText.ps1,
    which is also what Buttons\Show Help.bat prints. The Play tab
    was rebuilt at the same time: the drive's own logo and name at the top,
    an 8-bit Play button in the middle, and ONE summary light instead of
    seven. The seven did not go anywhere - they are the Health tab, which is
    unchanged. Seven lights on the front page was seven things to read
    before pressing a button.

    Every run also rebuilds the two icon shortcuts at the top level of the
    drive, through scripts\Shortcuts.ps1. Nothing is shipped and no drive
    letter is stored: they are built pointing at wherever the drive is right
    now. See that file for why.

    RULES HONOURED: no drive letters (everything derives from this file's
    location), no $PSScriptRoot inside param(), Windows PowerShell 5.1 only.
#>

[CmdletBinding()]
param(
    [switch]$Play,
    [switch]$Setup,
    # -Pad: opened by SELECT + START on a controller (PadWatch.ps1). Opens
    # full screen with the controller hints showing. Added 2026-09-23.
    [switch]$Pad,
    # -Tab: open on this tab (the helper's Join opens 'netplay'). 2026-10-12.
    [string]$Tab = '',
    # -EditKeys: only the controller-keys editor for this one game (its file
    # name), from the "how this game plays" screen. 2026-10-25.
    [string]$EditKeys = ''
)

$ErrorActionPreference = 'Stop'

# --- locate RetroBat (wizard lives in <RetroBat>\_Wizard\Program\wizard) --
$WizardDir = $PSScriptRoot
$Ws        = Split-Path (Split-Path $WizardDir -Parent) -Parent     # RetroBat\_Wizard
$Root      = Split-Path $Ws -Parent
$ScriptsDir = Join-Path $Ws 'Program\scripts'
$LogPath    = Join-Path $Ws 'Cache\logs\wizard.log'

function Log([string]$msg) {
    try {
        $line = "{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
        [System.IO.File]::AppendAllText($LogPath, $line + [Environment]::NewLine)
    } catch { }
}

# --- 3.2: the rooms always exist, and the one-time move is finished ---------
#  Cache\ may be emptied by anybody at any time, so the rooms (and the log
#  folder this file writes to) are made again at every start. If anything of
#  the old _ClaudeWorkspace layout is still around (a move cut short, a drive
#  whose files were copied over by hand, an old folder beside this one), the
#  move runs now, from a copy in TEMP, before anything else reads a file.
foreach ($room in @('Program', 'Settings', 'People', 'Backups', 'Buttons', 'Apps', 'Owner', 'Cache', 'Cache\logs')) {
    try { $rp = Join-Path $Ws $room; if (-not (Test-Path -LiteralPath $rp)) { [void](New-Item -ItemType Directory -Path $rp -Force) } } catch { }
}
try {
    $legacyLeft = Test-Path -LiteralPath (Join-Path $Root '_ClaudeWorkspace')
    foreach ($lg in @('scripts', 'wizard', 'profile', 'social', 'machine', 'SaveBackups', 'update', 'update-restore', 'archive', 'Maintenance Steps', 'features.ini')) {
        if (Test-Path -LiteralPath (Join-Path $Ws $lg)) { $legacyLeft = $true }
    }
    if ($legacyLeft) {
        Log 'start: parts of the old _ClaudeWorkspace layout are still here, finishing the move'
        $mvTmp = Join-Path $env:TEMP 'RetroBatWizardMove'
        if (-not (Test-Path -LiteralPath $mvTmp)) { [void](New-Item -ItemType Directory -Path $mvTmp -Force) }
        Copy-Item -LiteralPath (Join-Path $ScriptsDir 'Move-ToWizardLayout.ps1') -Destination $mvTmp -Force
        Copy-Item -LiteralPath (Join-Path $ScriptsDir 'Paths.ps1') -Destination $mvTmp -Force
        $mvPs = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $mv = Start-Process -FilePath $mvPs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $mvTmp 'Move-ToWizardLayout.ps1') + '"'), '-Root', ('"' + $Root + '"')) -WorkingDirectory $mvTmp -WindowStyle Hidden -Wait -PassThru
        Log ('start: move finished with code ' + $mv.ExitCode)
    }
} catch { Log ('start: the layout check failed - ' + $_.Exception.Message) }

try {

if (-not (Test-Path (Join-Path $Root 'retrobat.ini'))) {
    Log "FATAL: retrobat.ini not found above $WizardDir"
    exit 1
}

Add-Type -AssemblyName PresentationFramework

# (2026-11-30, Steven: "change the taskbar logo from the powershell logo to the
# wizard logo") Our own name in the taskbar, so Windows stops filing the wizard
# under PowerShell; each window then shows wizard.ico (Set-WizardIcon).
try {
    Add-Type -Namespace RBWiz -Name Shell -MemberDefinition '[System.Runtime.InteropServices.DllImport("shell32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);'
    [void][RBWiz.Shell]::SetCurrentProcessExplicitAppUserModelID('HomeBox.RetroBatWizard')
} catch { }
# (2026-11-30, Steven: "when I have a popup open and click away, the popup insists
# on staying on top ... I'd love for it to go back with the wizard") A box that
# belongs to the open wizard window goes behind other programs with it. With no
# wizard window up (starting, or PLAY with the wizard in the taskbar) it still
# opens in front of everything.
# (2026-12-21, Steven: "come up in front at first, but then let me minimize it or
# pull other windows in front of it") A box on its own now lets go once it is
# drawn, and can be minimised; its taskbar button brings it back.
function Set-DialogOwner($w) {
    try {
        $m = $script:win
        if ($null -ne $m -and $m -ne $w -and $m.IsVisible -and [string]$m.WindowState -ne 'Minimized') {
            $w.Owner = $m; $w.Topmost = $false
            try { Set-WizardIcon $w } catch { }
        }
        else {
            try { Set-WizardIcon $w } catch { }
            $w.Add_ContentRendered({
                param($s2, $e2)
                try {
                    [void]$s2.Activate()
                    $s2.Topmost = $false
                    if ([string]$s2.ResizeMode -eq 'NoResize' -and [string]$s2.WindowStyle -ne 'None') { $s2.ResizeMode = 'CanMinimize' }
                } catch { }
            })
        }
    } catch { }
}
$script:wizIcon = $null
function Set-WizardIcon($w) {
    try {
        if ($null -eq $script:wizIcon) {
            $ip = Join-Path $WizardDir 'wizard.ico'
            if (Test-Path -LiteralPath $ip) { $script:wizIcon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($ip))) }
        }
        if ($null -ne $script:wizIcon -and $null -ne $w) { $w.Icon = $script:wizIcon }
    } catch { }
}

# ===========================================================================
#  THE LOADING SPLASH
# ===========================================================================
#  Every way into this drive - PLAY, the wizard icon, SETUP RETROBAT - starts
#  a PowerShell script through a hidden console, and PowerShell itself takes
#  about a second to start before a single line of this file runs. For that
#  second a click looks like it did nothing, which is exactly the complaint
#  this answers.
#
#  So this is deliberately the FIRST thing after WPF loads, before any file is
#  read, any profile resolved or any check run. It shows the drive's own
#  wordmark on a small borderless window, the way Word shows its logo, and
#  Close-Splash takes it away again the moment there is something real to look
#  at.
#
#  IT CAN NEVER BE THE PROBLEM. Every part is wrapped: no wordmark.png means
#  the name as text, a failure anywhere means no splash at all, and
#  Close-Splash is safe to call as many times as you like from anywhere. A
#  drive that cannot draw its own logo still plays games.
#
#  It is Topmost only while it comes up. Once painted it lets go, so other
#  windows can go in front, and its taskbar button can minimise it
#  (2026-12-21, Steven: it was "always getting in the way").
# ---------------------------------------------------------------------------
# The theme is read FIRST (v3, 2026-10-14) so even the loading splash is
# light or dark to match (Steven: "the launch loading image should match the
# theme"). The full explanation is at "LIGHT, DARK, OR FOLLOW WINDOWS" below.
try { . (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\Theme.ps1') } catch { }
function Get-SplashColour([string]$hex) {
    try {
        if (Get-Command Convert-ThemeHex -ErrorAction SilentlyContinue) { $hex = Convert-ThemeHex $hex }
        return [System.Windows.Media.ColorConverter]::ConvertFromString($hex)
    } catch { return [System.Windows.Media.Colors]::Black }
}
$script:splash = $null

function Show-Splash {
    if ($null -ne $script:splash) { return }
    try {
        $w = New-Object System.Windows.Window
        $w.WindowStyle = 'None'
        $w.ResizeMode  = 'CanMinimize'
        $w.AllowsTransparency = $true
        $w.Background  = [System.Windows.Media.Brushes]::Transparent
        $w.ShowInTaskbar = $true
        $w.Title = 'RetroBat Wizard'
        Set-WizardIcon $w
        $w.Topmost = $true
        $w.WindowStartupLocation = 'CenterScreen'
        $w.SizeToContent = 'WidthAndHeight'

        $b = New-Object System.Windows.Controls.Border
        $b.Background = New-Object System.Windows.Media.SolidColorBrush((Get-SplashColour '#FF1B1B22'))
        $b.BorderBrush = New-Object System.Windows.Media.SolidColorBrush((Get-SplashColour '#FFB8902E'))
        $b.BorderThickness = New-Object System.Windows.Thickness(2)
        $b.Padding = New-Object System.Windows.Thickness(34, 26, 34, 22)

        $stack = New-Object System.Windows.Controls.StackPanel
        $stack.HorizontalAlignment = 'Center'

        $shown = $false
        $markPath = Join-Path $WizardDir 'wordmark.png'
        if (Test-Path -LiteralPath $markPath) {
            try {
                $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
                $bmp.BeginInit()
                $bmp.UriSource = New-Object System.Uri($markPath)
                # OnLoad like every picture here: without it WPF holds the file
                # open, and a drive with an open file on it will not eject.
                $bmp.CacheOption = 'OnLoad'
                $bmp.EndInit()
                $img = New-Object System.Windows.Controls.Image
                $img.Source = $bmp
                $img.Stretch = 'None'
                [System.Windows.Media.RenderOptions]::SetBitmapScalingMode(
                    $img, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
                [void]$stack.Children.Add($img)
                $shown = $true
            }
            catch { }
        }
        if (-not $shown) {
            $t = New-Object System.Windows.Controls.TextBlock
            $t.Text = 'Loading...'
            $t.FontSize = 22
            $t.FontWeight = 'Bold'
            $t.HorizontalAlignment = 'Center'
            $t.Foreground = New-Object System.Windows.Media.SolidColorBrush((Get-SplashColour '#FFE8E8EC'))
            [void]$stack.Children.Add($t)
        }

        $sub = New-Object System.Windows.Controls.TextBlock
        $sub.Text = 'Loading...'
        $script:splashSub = $sub   # (2026-12-07) PLAY shows each fix-up step here
        $sub.FontSize = 13
        $sub.Margin = New-Object System.Windows.Thickness(0, 14, 0, 0)
        $sub.HorizontalAlignment = 'Center'
        $sub.Foreground = New-Object System.Windows.Media.SolidColorBrush((Get-SplashColour '#FF9AA0AA'))
        [void]$stack.Children.Add($sub)

        $b.Child = $stack
        $w.Content = $b
        $w.Show()
        # Paint it NOW. Without this the window exists but stays blank until
        # the thread next goes idle, which is after all the slow work - the
        # one thing this must not do.
        $w.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)
        $w.Topmost = $false
        $script:splash = $w
    }
    catch { $script:splash = $null }
}

# Safe to call from anywhere, as often as you like, including twice.
function Close-Splash {
    if ($null -eq $script:splash) { return }
    try { $script:splash.Close() } catch { }
    $script:splash = $null; $script:splashSub = $null
}

Show-Splash

# --- wizard config and state -----------------------------------------------
# --- the on/off switches ---------------------------------------------------
#  Loaded once, guarded. If Features.ps1 is missing the window still opens
#  and the Features tab simply says so - it never takes the whole wizard
#  down, and every feature stays ON, which is what this drive did before the
#  switches existed.
$script:featuresOk = $false
$featuresLib = Join-Path $ScriptsDir 'Features.ps1'
if (Test-Path -LiteralPath $featuresLib) {
    try { . $featuresLib; $script:featuresOk = $true }
    catch { Log "could not load Features.ps1: $_" }
}
else { Log 'Features.ps1 not found - the Features tab will be empty' }

# --- the Help page, and the drive-root shortcuts ---------------------------
#  Both are loaded the same guarded way as Features.ps1 above: if the file
#  is missing the window still opens, the Help tab simply says where to read
#  instead, and no shortcuts get built. Neither can take the wizard down.
$script:helpOk = $false
$helpLib = Join-Path $ScriptsDir 'HelpText.ps1'
if (Test-Path -LiteralPath $helpLib) {
    try { . $helpLib; $script:helpOk = $true }
    catch { Log "could not load HelpText.ps1: $_" }
}
else { Log 'HelpText.ps1 not found - the Help tab will point at the docs' }

# --- box art for games with none (3.3) --------------------------------------
$script:autoArtOk = $false
$autoArtLib = Join-Path $ScriptsDir 'AutoArt.ps1'
if (Test-Path -LiteralPath $autoArtLib) {
    try { . $autoArtLib; $script:autoArtOk = $true }
    catch { Log "could not load AutoArt.ps1: $_" }
}

$script:shortcutsOk = $false
$shortcutLib = Join-Path $ScriptsDir 'Shortcuts.ps1'
if (Test-Path -LiteralPath $shortcutLib) {
    try { . $shortcutLib; $script:shortcutsOk = $true }
    catch { Log "could not load Shortcuts.ps1: $_" }
}
else { Log 'Shortcuts.ps1 not found - the drive-root icons will not be built' }

$script:localSetupOk = $false
$localLib = Join-Path $ScriptsDir 'LocalSetup.ps1'
if (Test-Path -LiteralPath $localLib) {
    try { . $localLib; $script:localSetupOk = $true }
    catch { Log "could not load LocalSetup.ps1: $_" }
}
else { Log 'LocalSetup.ps1 not found - the Set up this computer button will be hidden' }

# --- the SELECT + START controller shortcut (2026-09-23) --------------------
#  scripts\PadShortcut.ps1 turns it on or off for THIS computer. Guarded like
#  everything above: a missing file just means no switch and no question.
#  (The part that lets a controller drive this window, PadInput.ps1, loads
#  later, after the window is on screen - see Start-PadNav.)
$script:padShortcutOk = $false
$padLib = Join-Path $ScriptsDir 'PadShortcut.ps1'
if (Test-Path -LiteralPath $padLib) {
    try { . $padLib; $script:padShortcutOk = $true }
    catch { Log "could not load PadShortcut.ps1: $_" }
}
$script:padLaunch = [bool]$Pad

# --- the Steam system ------------------------------------------------------
#  Two files, loaded together or not at all: the engine is no use without a
#  window and the window is no use without the engine. Guarded the same way
#  as everything above, so a missing pair means the Steam section simply does
#  not appear on the Machine tab and the wizard is otherwise untouched.
$script:steamOk = $false
$steamLib   = Join-Path $ScriptsDir 'SteamEngine.ps1'
$steamUiLib = Join-Path $ScriptsDir 'SteamUI.ps1'
if ((Test-Path -LiteralPath $steamLib) -and (Test-Path -LiteralPath $steamUiLib)) {
    try { . $steamLib; . $steamUiLib; $script:steamOk = $true }
    catch { Log "could not load the Steam scripts: $_" }
}
else { Log 'SteamEngine.ps1 or SteamUI.ps1 not found - the Steam section will be hidden' }

# --- the game shortcut maker -----------------------------------------------
#  Same guarded pair as the Steam scripts: engine plus window, both or
#  neither, and a failure only costs the one button on the Help tab.
$script:shortcutMakerOk = $false
$scMakerLib = Join-Path $ScriptsDir 'ShortcutMaker.ps1'
$scMakerUi  = Join-Path $ScriptsDir 'ShortcutMakerUI.ps1'
if ((Test-Path -LiteralPath $scMakerLib) -and (Test-Path -LiteralPath $scMakerUi)) {
    try { . $scMakerLib; . $scMakerUi; $script:shortcutMakerOk = $true }
    catch { Log "could not load the shortcut maker: $_" }
}
else { Log 'ShortcutMaker.ps1 or ShortcutMakerUI.ps1 not found - the game shortcut button will be hidden' }

# --- one-time renames, and the updater (2026-10-10) -------------------------
#  Migrations.ps1 holds every one-time change to the SHAPE of the drive (the
#  first: profiles\ became machine\). The updater runs it with a journal before
#  installing an update; this is the safety net for a drive whose files were
#  copied over by hand. It runs in every mode, PLAY included, before anything
#  reads those folders. It is a rename the drive does to itself once, not a
#  thing put on the computer, and on a drive that is already in shape it
#  checks two paths and does nothing.
$migLib = Join-Path $ScriptsDir 'Migrations.ps1'
if (Test-Path -LiteralPath $migLib) {
    try { . $migLib; [void]@(Invoke-DriveMigrations -Ws $Ws -Logger { param($m) Log $m }) }
    catch { Log "migrations: $_" }
}

#  UpdateEngine.ps1 is the updater. Guarded like everything above: without it
#  there is simply no update bar and no update buttons.
$script:updateOk = $false
$script:updLib = Join-Path $ScriptsDir 'UpdateEngine.ps1'
if (Test-Path -LiteralPath $script:updLib) {
    try { . $script:updLib; $script:updateOk = $true }
    catch { Log "could not load UpdateEngine.ps1: $_" }
}
else { Log 'UpdateEngine.ps1 not found - updates are switched off' }

#  SocialEngine.ps1 is the Profile tab: who is using the drive, friends, and
#  what they are playing. Guarded the same way: without it the tab says so.
$script:socialOk = $false
$script:socialLib = Join-Path $ScriptsDir 'SocialEngine.ps1'
if (Test-Path -LiteralPath $script:socialLib) {
    try { . $script:socialLib; $script:socialOk = $true }
    catch { Log "could not load SocialEngine.ps1: $_" }
}
else { Log 'SocialEngine.ps1 not found - the Profile tab will be empty' }

#  AdminEngine.ps1 is the Admin tab, shown only to people on the admins list
#  in the private repo (Steven, 2026-10-10). It needs SocialEngine.ps1.
$script:adminOk = $false
$adminLib = Join-Path $ScriptsDir 'AdminEngine.ps1'
if ($script:socialOk -and (Test-Path -LiteralPath $adminLib)) {
    try { . $adminLib; $script:adminOk = $true }
    catch { Log "could not load AdminEngine.ps1: $_" }
}
#  AdminUI.ps1 is the Admin page itself. With AdminEngine.ps1 it is the admin
#  tools, a download of their own (2026-10-17): an ordinary setup has
#  neither, and an admin without them gets a "Get the admin tools" button.
$script:adminUiOk = $false
$adminUiLib = Join-Path $ScriptsDir 'AdminUI.ps1'
if ($script:adminOk -and (Test-Path -LiteralPath $adminUiLib)) {
    try { . $adminUiLib; $script:adminUiOk = $true }
    catch { Log "could not load AdminUI.ps1: $_" }
}

#  FamilyFilter.ps1: the family-friendly filter (2026-10-25). Without it,
#  every game simply shows.
$script:familyOk = $false
$ffLib = Join-Path $ScriptsDir 'FamilyFilter.ps1'
if (Test-Path -LiteralPath $ffLib) { try { . $ffLib; $script:familyOk = $true } catch { Log "could not load FamilyFilter.ps1: $_" } }
# LogoGlow.ps1 (2026-11-28): a faint white glow on logos that vanish on black
$script:glowOk = $false
$lgLib = Join-Path $ScriptsDir 'LogoGlow.ps1'
if (Test-Path -LiteralPath $lgLib) { try { . $lgLib; $script:glowOk = $true } catch { Log "could not load LogoGlow.ps1: $_" } }
# LogoBackground.ps1 (2026-12-05): takes the plain block of colour off logos (Flashpoint's)
$script:logoBgOk = $false
$lbLib = Join-Path $ScriptsDir 'LogoBackground.ps1'
if (Test-Path -LiteralPath $lbLib) { try { . $lbLib; $script:logoBgOk = $true } catch { Log "could not load LogoBackground.ps1: $_" } }
function Test-FamilyOn { if (-not $script:familyOk) { return $false }; try { return (Test-FfOn $Ws) } catch { return $false } }

#  GameLibrary.ps1 is the Games tab: add a game, the online library.
$script:gamesOk = $false
$gamesLib = Join-Path $ScriptsDir 'GameLibrary.ps1'
if (Test-Path -LiteralPath $gamesLib) {
    try { . $gamesLib; $script:gamesOk = $true }
    catch { Log "could not load GameLibrary.ps1: $_" }
}
else { Log 'GameLibrary.ps1 not found - the Games tab will be empty' }

#  FirstRunDefaults.ps1: the RetroBat settings a new setup starts with
#  (2026-10-17). Only the first-run setup uses it.
$script:frdOk = $false
$frdLib = Join-Path $ScriptsDir 'FirstRunDefaults.ps1'
if (Test-Path -LiteralPath $frdLib) {
    try { . $frdLib; $script:frdOk = $true }
    catch { Log "could not load FirstRunDefaults.ps1: $_" }
}

#  NetplayEngine.ps1 is the Netplay tab.
$script:netplayOk = $false
$netplayLib = Join-Path $ScriptsDir 'NetplayEngine.ps1'
if (Test-Path -LiteralPath $netplayLib) {
    try { . $netplayLib; $script:netplayOk = $true }
    catch { Log "could not load NetplayEngine.ps1: $_" }
}
else { Log 'NetplayEngine.ps1 not found - the Netplay tab will be empty' }

#  BugReport.ps1 needs SocialEngine.ps1 (same token, same way to GitHub).
$script:bugOk = $false
$script:bugLib = Join-Path $ScriptsDir 'BugReport.ps1'
if ($script:socialOk -and (Test-Path -LiteralPath $script:bugLib)) {
    try { . $script:bugLib; $script:bugOk = $true }
    catch { Log "could not load BugReport.ps1: $_" }
}

# --- the drive letter ------------------------------------------------------
#  A CONVENIENCE ONLY. Nothing on this drive may depend on being R:, and
#  nothing does - every script still works out where it is from its own
#  location. This exists for the stray letter that creeps into an emulator's
#  own config file, not as a foundation.
$script:driveLetterOk = $false
$driveLetterLib = Join-Path $ScriptsDir 'DriveLetter.ps1'
if (Test-Path -LiteralPath $driveLetterLib) {
    try { . $driveLetterLib; $script:driveLetterOk = $true }
    catch { Log "could not load DriveLetter.ps1: $_" }
}
else { Log 'DriveLetter.ps1 not found - the drive letter offer will be hidden' }

function Read-KeyValues([string]$Path) {
    $out = @{}
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
            $t = $line.Trim()
            if ($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')) { continue }
            $eq = $t.IndexOf('=')
            if ($eq -lt 1) { continue }
            $out[$t.Substring(0, $eq).Trim()] = $t.Substring($eq + 1).Trim()
        }
    }
    return $out
}

$cfg = Read-KeyValues (Join-Path $Ws 'Settings\wizard.ini')
$WizardName    = if ($cfg['name'])    { $cfg['name'] }    else { 'Setup Wizard' }
# The version lives in _Wizard\version.txt since 2026-10-10, because
# an update replaces that file and must never touch wizard.ini, which is the
# owner's (it holds the drive's name). A drive from before then still has a
# version line in wizard.ini, which is read only when version.txt is missing.
$WizardVersion = ''
$verFile = Join-Path $Ws 'version.txt'
if (Test-Path -LiteralPath $verFile) {
    foreach ($vl in [System.IO.File]::ReadAllLines($verFile)) {
        $vt = $vl.Trim()
        if ($vt -ne '' -and -not $vt.StartsWith(';') -and -not $vt.StartsWith('#')) { $WizardVersion = $vt; break }
    }
}
if ($WizardVersion -eq '') { $WizardVersion = if ($cfg['version']) { $cfg['version'] } else { '?' } }

$StatePath = Join-Path $Ws 'Settings\state.ini'

function Get-RetroBatVersion {
    $vf = Join-Path $Root 'system\version.info'
    if (Test-Path -LiteralPath $vf) { return ([System.IO.File]::ReadAllText($vf)).Trim() }
    return ''
}

# --- colours and small UI helpers ------------------------------------------
$ColBg     = '#FF1B1B22'; $ColPanel = '#FF23232C'; $ColText = '#FFE8E8EC'
$ColDim    = '#FF9AA0AA'
$StatusColour = @{ ok = '#FF2FA84F'; warn = '#FFE5B83B'; bad = '#FFE0524D'; unknown = '#FF777777' }

# ===========================================================================
#  LIGHT, DARK, OR FOLLOW WINDOWS (v3, 2026-10-13) - scripts\Theme.ps1
# ===========================================================================
#  One shared file so every window on the drive matches. If it is missing,
#  everything simply stays dark, exactly as the wizard always looked.
$script:WizTheme = 'dark'
try { . (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\Theme.ps1') } catch { }
if (-not (Get-Command Convert-ThemeHex -ErrorAction SilentlyContinue)) {
    function Convert-ThemeHex([string]$hex) { return $hex }
    function Convert-ThemeXaml([string]$Xaml) { return $Xaml }
    function Get-WizThemeMode { return 'dark' }
    function Set-WizThemeMode([string]$Mode) { }
}

# ===========================================================================
#  THE SHARED LOOK (v3 polish, 2026-10-14)
# ===========================================================================
#  Steven: text boxes "charcoal and gold instead of drab grey", "nicer scroll
#  bars (oval floating) everywhere", Saves "golden". These are IMPLICIT
#  styles - they dress every TextBox, PasswordBox, ScrollBar, list row and
#  plain Button without anything having to ask for them - and they live in
#  the WPF application's resources, so the little question boxes match the
#  main window. A button or box that names its own Style keeps it.
#  Passed through Convert-ThemeXaml like the window, so light mode works.
#  If any of it fails to load, every control simply keeps the stock look.
$script:SharedStylesXaml = @'
<ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
  <Style TargetType="TextBox">
    <Setter Property="Background" Value="#FF1A1820"/>
    <Setter Property="Foreground" Value="#FFF0EBDD"/>
    <Setter Property="BorderBrush" Value="#FF8A6D24"/>
    <Setter Property="BorderThickness" Value="2"/>
    <Setter Property="CaretBrush" Value="#FFE5B83B"/>
    <Setter Property="SelectionBrush" Value="#FFE5B83B"/>
    <Setter Property="Padding" Value="6,4"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="TextBox">
          <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                  BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="3" SnapsToDevicePixels="True">
            <ScrollViewer x:Name="PART_ContentHost" Padding="{TemplateBinding Padding}" Focusable="False"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#FFB8902E"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#FFE5B83B"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.5"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="PasswordBox">
    <Setter Property="Background" Value="#FF1A1820"/>
    <Setter Property="Foreground" Value="#FFF0EBDD"/>
    <Setter Property="BorderBrush" Value="#FF8A6D24"/>
    <Setter Property="BorderThickness" Value="2"/>
    <Setter Property="CaretBrush" Value="#FFE5B83B"/>
    <Setter Property="SelectionBrush" Value="#FFE5B83B"/>
    <Setter Property="Padding" Value="6,4"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="PasswordBox">
          <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                  BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="3" SnapsToDevicePixels="True">
            <ScrollViewer x:Name="PART_ContentHost" Padding="{TemplateBinding Padding}" Focusable="False"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#FFB8902E"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#FFE5B83B"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style x:Key="GoldThumb" TargetType="Thumb">
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Thumb">
          <Border x:Name="T" CornerRadius="4" Background="#B3B8902E" Margin="2"/>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="#FFE5B83B"/></Trigger>
            <Trigger Property="IsDragging" Value="True"><Setter TargetName="T" Property="Background" Value="#FFF2CF6A"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style x:Key="ClearRepeat" TargetType="RepeatButton">
    <Setter Property="Focusable" Value="False"/>
    <Setter Property="IsTabStop" Value="False"/>
    <Setter Property="Template">
      <Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="ScrollBar">
    <Setter Property="Background" Value="Transparent"/>
    <Setter Property="Width" Value="11"/>
    <Setter Property="MinWidth" Value="11"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="ScrollBar">
          <Grid Background="Transparent">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ClearRepeat}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
              <Track.Thumb><Thumb Style="{StaticResource GoldThumb}" MinHeight="24"/></Track.Thumb>
              <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ClearRepeat}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
            </Track>
          </Grid>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
    <Style.Triggers>
      <Trigger Property="Orientation" Value="Horizontal">
        <Setter Property="Width" Value="Auto"/>
        <Setter Property="MinWidth" Value="0"/>
        <Setter Property="Height" Value="11"/>
        <Setter Property="MinHeight" Value="11"/>
        <Setter Property="Template">
          <Setter.Value>
            <ControlTemplate TargetType="ScrollBar">
              <Grid Background="Transparent">
                <Track x:Name="PART_Track">
                  <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ClearRepeat}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                  <Track.Thumb><Thumb Style="{StaticResource GoldThumb}" MinWidth="24"/></Track.Thumb>
                  <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ClearRepeat}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
                </Track>
              </Grid>
            </ControlTemplate>
          </Setter.Value>
        </Setter>
      </Trigger>
    </Style.Triggers>
  </Style>
  <Style TargetType="ListBoxItem">
    <Setter Property="Padding" Value="8,5"/>
    <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="ListBoxItem">
          <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="Transparent" BorderThickness="3,0,0,0"
                  Padding="{TemplateBinding Padding}" SnapsToDevicePixels="True">
            <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#FF2C2A36"/></Trigger>
            <Trigger Property="IsSelected" Value="True">
              <Setter TargetName="Bd" Property="Background" Value="#FF3A3222"/>
              <Setter TargetName="Bd" Property="BorderBrush" Value="#FFE5B83B"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <Style TargetType="Button">
    <Setter Property="Background" Value="#FF2A2733"/>
    <Setter Property="Foreground" Value="#FFEDE6D6"/>
    <Setter Property="BorderBrush" Value="#FF6B5526"/>
    <Setter Property="BorderThickness" Value="2"/>
    <Setter Property="Padding" Value="10,4"/>
    <Setter Property="Cursor" Value="Hand"/>
    <Setter Property="HorizontalContentAlignment" Value="Center"/>
    <Setter Property="VerticalContentAlignment" Value="Center"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                  BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="3" Padding="{TemplateBinding Padding}"
                  SnapsToDevicePixels="True">
            <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Setter TargetName="Bd" Property="BorderBrush" Value="#FFE5B83B"/>
              <Setter TargetName="Bd" Property="Background" Value="#FF34303F"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#FFE5B83B"/></Trigger>
            <Trigger Property="IsPressed" Value="True">
              <Setter TargetName="Bd" Property="Background" Value="#FF3D3424"/>
              <Setter TargetName="Bd" Property="RenderTransform"><Setter.Value><TranslateTransform Y="1"/></Setter.Value></Setter>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Bd" Property="Opacity" Value="0.45"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
  <!-- Fold-up sections: a gold arrow that turns, no grey circle
       (Steven, 2026-10-14). -->
  <Style TargetType="Expander">
    <Setter Property="Foreground" Value="#FFE8E8EC"/>
    <Setter Property="Template">
      <Setter.Value>
        <ControlTemplate TargetType="Expander">
          <DockPanel>
            <ToggleButton x:Name="Hd" DockPanel.Dock="Top" Cursor="Hand" HorizontalAlignment="Stretch" Foreground="{TemplateBinding Foreground}"
                          Content="{TemplateBinding Header}" ContentTemplate="{TemplateBinding HeaderTemplate}"
                          IsChecked="{Binding IsExpanded, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
              <ToggleButton.Template>
                <ControlTemplate TargetType="ToggleButton">
                  <Border x:Name="B" Background="Transparent" Padding="4,4" CornerRadius="3">
                    <StackPanel Orientation="Horizontal">
                      <TextBlock x:Name="Arrow" Text="&#x203A;" Foreground="#FFE5B83B" FontSize="20" FontWeight="Bold" Width="14"
                                 VerticalAlignment="Center" TextAlignment="Center" RenderTransformOrigin="0.5,0.5" Margin="0,-4,8,0"/>
                      <ContentPresenter VerticalAlignment="Center"/>
                    </StackPanel>
                  </Border>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsChecked" Value="True">
                      <Setter TargetName="Arrow" Property="RenderTransform"><Setter.Value><RotateTransform Angle="90"/></Setter.Value></Setter>
                    </Trigger>
                    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#FF2C2A36"/></Trigger>
                    <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="Background" Value="#FF2C2A36"/></Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </ToggleButton.Template>
            </ToggleButton>
            <ContentPresenter x:Name="Body" Visibility="Collapsed" Margin="0,4,0,0"/>
          </DockPanel>
          <ControlTemplate.Triggers>
            <Trigger Property="IsExpanded" Value="True"><Setter TargetName="Body" Property="Visibility" Value="Visible"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value>
    </Setter>
  </Style>
</ResourceDictionary>
'@

function Initialize-SharedStyles {
    if ($script:sharedStylesDone) { return }
    $script:sharedStylesDone = $true
    try {
        $app = [System.Windows.Application]::Current
        if ($null -eq $app) {
            $app = New-Object System.Windows.Application
            # Never let the application object close anything by itself; the
            # wizard decides when it is finished, exactly as before.
            $app.ShutdownMode = 'OnExplicitShutdown'
        }
        $dict = [System.Windows.Markup.XamlReader]::Parse((Convert-ThemeXaml $script:SharedStylesXaml))
        [void]$app.Resources.MergedDictionaries.Add($dict)
        Log 'new look: shared styles ready'
    }
    catch { Log ('new look: shared styles could not load, stock look kept - ' + $_.Exception.Message) }
}
Initialize-SharedStyles

function New-Brush([string]$hex) {
    (New-Object System.Windows.Media.BrushConverter).ConvertFromString((Convert-ThemeHex $hex))
}

function New-Text([string]$text, [string]$colour, [double]$size, [bool]$bold = $false) {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $text; $tb.Foreground = (New-Brush $colour); $tb.FontSize = $size
    $tb.TextWrapping = 'Wrap'
    if ($bold) { $tb.FontWeight = 'Bold' }
    return $tb
}

# A small dark dialog with custom buttons. Returns the clicked label, or ''
# if the window was just closed.
function Show-Choice([string]$Title, [string]$Message, [string[]]$Buttons) {
    # Nothing should ever have to be read from behind the loading splash.
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    # Wider for four choices, so their labels fit on one row.
    $w.Title = $Title; $w.Width = $(if (@($Buttons).Count -ge 4) { 680 } else { 480 }); $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = '22'
    $msg = New-Text $Message $ColText 15
    $msg.Margin = '0,0,0,18'
    [void]$sp.Children.Add($msg)
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'
    # The clicked label lands in a script-scope variable. Event handler
    # scriptblocks cannot be trusted to see function locals or closures
    # reliably in Windows PowerShell, so everything they touch is either the
    # sender ($args[0]) or script scope.
    $script:choiceResult = ''
    $script:choiceWin    = $w
    foreach ($label in $Buttons) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $label; $b.Margin = '8,0,0,0'; $b.Padding = '16,7'
        $b.FontSize = 14; $b.Tag = $label
        $b.Add_Click({ param($s, $e) $script:choiceResult = [string]$s.Tag; $script:choiceWin.Close() })
        [void]$row.Children.Add($b)
    }
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    [void]$w.ShowDialog()
    return $script:choiceResult
}

# ===========================================================================
#  WHERE THIS COMPUTER'S BUTTONS GO - two switches, not a row of buttons
# ===========================================================================
#  This used to be a Show-Choice with "Start Menu" and "Start Menu and
#  desktop" as separate buttons, which made four possible answers reachable
#  through three buttons and left "desktop only" unreachable entirely.
#
#  Two switches say the same thing honestly: each place is on or off, all
#  four combinations exist, and turning both off is a real answer that means
#  "take them away again". The line underneath says out loud what pressing
#  Save is about to do, because "both off" is the one combination somebody
#  could tick by accident.
#
#  Returns a hashtable: Ok ($false if cancelled) and Places, an array of
#  'start' and/or 'desktop'.
# ---------------------------------------------------------------------------
function Show-PlaceToggles([string]$Title, [string]$Message, [string[]]$Current, [switch]$AllowBack) {
    $script:placeBack = $false
    Close-Splash

    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $Title; $w.Width = 500; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w

    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = '22'
    $msg = New-Text $Message $ColText 15
    $msg.Margin = '0,0,0,16'
    [void]$sp.Children.Add($msg)

    $cbStart = New-Object System.Windows.Controls.CheckBox
    $cbStart.Content = 'Start Menu'
    $cbStart.Foreground = (New-Brush $ColText); $cbStart.FontSize = 15
    $cbStart.IsChecked = ([string[]]$Current -contains 'start')

    $cbDesk = New-Object System.Windows.Controls.CheckBox
    $cbDesk.Content = 'Desktop'
    $cbDesk.Foreground = (New-Brush $ColText); $cbDesk.FontSize = 15
    $cbDesk.Margin = '0,10,0,0'
    $cbDesk.IsChecked = ([string[]]$Current -contains 'desktop')

    [void]$sp.Children.Add($cbStart)
    [void]$sp.Children.Add($cbDesk)

    $note = New-Text '' $ColDim 13
    $note.Margin = '0,14,0,0'; $note.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($note)

    # Script scope for the same reason Show-Choice uses it: an event handler
    # in Windows PowerShell cannot be relied on to see a function's locals.
    $script:placeStart = $cbStart
    $script:placeDesk  = $cbDesk
    $script:placeNote  = $note
    $script:placeOk    = $false
    $script:placeWin   = $w

    $cbStart.Add_Click({ Update-PlaceNote })
    $cbDesk.Add_Click({ Update-PlaceNote })
    Update-PlaceNote

    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'
    $row.Margin = '0,18,0,0'
    $cancel = New-Object System.Windows.Controls.Button
    $cancel.Content = 'Cancel'; $cancel.Padding = '16,7'; $cancel.FontSize = 14
    $cancel.Add_Click({ $script:placeOk = $false; $script:placeWin.Close() })
    $save = New-Object System.Windows.Controls.Button
    $save.Content = 'Save'; $save.Padding = '16,7'; $save.FontSize = 14; $save.Margin = '8,0,0,0'
    $save.Add_Click({ $script:placeOk = $true; $script:placeWin.Close() })
    if ($AllowBack) {
        $bk = New-Object System.Windows.Controls.Button
        $bk.Content = '< Back'; $bk.Padding = '16,7'; $bk.FontSize = 14; $bk.Margin = '0,0,8,0'
        $bk.Add_Click({ $script:placeOk = $false; $script:placeBack = $true; $script:placeWin.Close() })
        [void]$row.Children.Add($bk)
    }
    [void]$row.Children.Add($cancel)
    [void]$row.Children.Add($save)
    [void]$sp.Children.Add($row)

    $w.Content = $sp
    [void]$w.ShowDialog()

    $places = @()
    if ($script:placeStart.IsChecked) { $places += 'start' }
    if ($script:placeDesk.IsChecked)  { $places += 'desktop' }
    return @{ Ok = $script:placeOk; Places = $places; Back = [bool]$script:placeBack }
}

# Says out loud what Save is about to do. Top level, not a closure, because
# the two Add_Click handlers above have to be able to find it.
function Update-PlaceNote {
    if ($null -eq $script:placeNote) { return }
    $st = [bool]$script:placeStart.IsChecked
    $dk = [bool]$script:placeDesk.IsChecked
    if     ($st -and $dk) { $script:placeNote.Text = 'Save puts Play, this wizard and a Controllers button in both places.' }
    elseif ($st)          { $script:placeNote.Text = 'Save puts Play, this wizard and a Controllers button on the Start Menu only.' }
    elseif ($dk)          { $script:placeNote.Text = 'Save puts Play, this wizard and a Controllers button on the desktop only.' }
    else                  { $script:placeNote.Text = 'Both switched off: Save takes this computer''s buttons away again. The drive itself is untouched and still works.' }
}


# A list to pick from, with a way out to typing it yourself. Show-Choice is a
# row of buttons, which is right for three options and useless for fifty.
#
# Returns the chosen item, a single '?' for "let me type it instead", or an
# empty string for cancel. Everything the handlers touch is either the sender
# or script scope, for the same reason Show-Choice does it that way.
function Show-ListPick([string]$Title, [string]$Message, [string[]]$Items) {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $Title; $w.Width = 540; $w.Height = 480
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w

    $dp = New-Object System.Windows.Controls.DockPanel
    $dp.Margin = '20'

    $msg = New-Text $Message $ColText 14
    $msg.Margin = '0,0,0,12'
    [System.Windows.Controls.DockPanel]::SetDock($msg, 'Top')
    [void]$dp.Children.Add($msg)

    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,14,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom')

    $script:pickResult = ''
    $script:pickWin    = $w

    $lb = New-Object System.Windows.Controls.ListBox
    $lb.FontSize = 13
    foreach ($i in @($Items)) { [void]$lb.Items.Add([string]$i) }
    if ($lb.Items.Count -gt 0) { $lb.SelectedIndex = 0 }
    $script:pickList = $lb
    $lb.Add_MouseDoubleClick({
        $sel = $script:pickList.SelectedItem
        if ($null -ne $sel) { $script:pickResult = [string]$sel; $script:pickWin.Close() }
    })

    foreach ($pair in @(@('Use this name', 'ok'), @('Type it myself', '?'), @('Cancel', 'x'))) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $pair[0]; $b.Margin = '8,0,0,0'; $b.Padding = '16,7'; $b.FontSize = 14
        $b.Tag = $pair[1]
        $b.Add_Click({
            param($s, $e)
            $t = [string]$s.Tag
            if ($t -eq 'ok') {
                $sel = $script:pickList.SelectedItem
                if ($null -eq $sel) { $script:pickResult = '' } else { $script:pickResult = [string]$sel }
            }
            elseif ($t -eq '?') { $script:pickResult = '?' }
            else                { $script:pickResult = '' }
            $script:pickWin.Close()
        })
        [void]$row.Children.Add($b)
    }

    [void]$dp.Children.Add($row)
    # Added last, with no Dock set, so it fills whatever is left over.
    [void]$dp.Children.Add($lb)

    $w.Content = $dp
    [void]$w.ShowDialog()
    return $script:pickResult
}

# A list of tick boxes (Admin tab, Remove games, 2026-10-11). $Ticked says
# which start ticked. Returns the ticked positions (an empty list when none),
# or $null for Cancel. Script scope for the handlers, as above.
function Show-CheckPick([string]$Title, [string]$Message, [string[]]$Items, [bool[]]$Ticked, [string]$OkText) {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $Title; $w.Width = 560; $w.Height = 500
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel
    $dp.Margin = '20'
    $msg = New-Text $Message $ColText 14
    $msg.Margin = '0,0,0,12'
    [System.Windows.Controls.DockPanel]::SetDock($msg, 'Top')
    [void]$dp.Children.Add($msg)
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,14,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom')
    $script:checkOk = $false
    $script:checkWin = $w
    $list = New-Object System.Windows.Controls.StackPanel
    $script:checkBoxes = @()
    $i = 0
    foreach ($it in @($Items)) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = [string]$it; $cb.Foreground = (New-Brush $ColText); $cb.FontSize = 14; $cb.Margin = '0,4,0,4'
        $cb.IsChecked = ($null -ne $Ticked -and $i -lt $Ticked.Count -and $Ticked[$i])
        [void]$list.Children.Add($cb)
        $script:checkBoxes += $cb
        $i++
    }
    $sv = New-Object System.Windows.Controls.ScrollViewer
    $sv.VerticalScrollBarVisibility = 'Auto'; $sv.Content = $list
    foreach ($pair in @(@('Cancel', 'x'), @($OkText, 'ok'))) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $pair[0]; $b.Margin = '8,0,0,0'; $b.Padding = '16,7'; $b.FontSize = 14
        $b.Tag = $pair[1]
        $b.Add_Click({ param($s, $e) $script:checkOk = ([string]$s.Tag -eq 'ok'); $script:checkWin.Close() })
        [void]$row.Children.Add($b)
    }
    [void]$dp.Children.Add($row)
    [void]$dp.Children.Add($sv)
    $w.Content = $dp
    [void]$w.ShowDialog()
    if (-not $script:checkOk) { return $null }
    $picked = New-Object System.Collections.ArrayList
    for ($k = 0; $k -lt $script:checkBoxes.Count; $k++) { if ($script:checkBoxes[$k].IsChecked) { [void]$picked.Add($k) } }
    return ,([int[]]$picked.ToArray())
}

# --- engines ----------------------------------------------------------------
. (Join-Path $ScriptsDir 'ProfileEngine.ps1')
# The saves engine, shared with Buttons\Browse My Saves.bat so that button
# and this window can never disagree about what counts as a game.
. (Join-Path $ScriptsDir 'SaveIndex.ps1')
# The save-state rules (the sweep, "Jump in here", the auto-save timer), shared
# with the game-end hook and the watcher. 2026-10-11.
$script:saveStatesOk = $false
if (Test-Path -LiteralPath (Join-Path $ScriptsDir 'SaveStates.ps1')) {
    try { . (Join-Path $ScriptsDir 'SaveStates.ps1'); $script:saveStatesOk = $true } catch { }
}
# Works out what a game code really is, and finds its box art, from the game
# files and gamelist.xml files already on this drive.
. (Join-Path $ScriptsDir 'GameNames.ps1')
# The hand-checked game lists (player counts, controllers, collections).
# Guarded like the Steam pair: if either file is missing, the Controllers
# row on the Machine tab simply does not appear and PLAY skips that step.
$script:gameInfoOk = $false
try {
    $pcLibTop = Join-Path $ScriptsDir 'PlayerCounts.ps1'
    $giLibTop = Join-Path $ScriptsDir 'GameInfo.ps1'
    if (Test-Path -LiteralPath $pcLibTop) { . $pcLibTop }
    if (Test-Path -LiteralPath $giLibTop) { . $giLibTop; $script:gameInfoOk = $true }
}
catch { Log "could not load the game list scripts: $_" }

function Test-RetroBatRunning {
    $p = Get-Process -Name 'emulationstation', 'RetroBat', 'BatGui' -ErrorAction SilentlyContinue
    return ($null -ne $p)
}
# (2026-11-30, Steven: "unlock any settings that can be edited no issue while
# RetroBat is running ... lock settings if they can't be touched") Most of the
# wizard is RetroBat's own settings, which RetroBat rewrites as it closes: those
# still wait. These two let the rest through:
#   Test-ProgramRunning  one emulator's own files (Cemu, Dolphin, RPCS3), only that emulator matters
#   Test-GameRunning     saves: only a game that is running can write over them
function Test-ProgramRunning([string[]]$Names) { return ($null -ne (Get-Process -Name $Names -ErrorAction SilentlyContinue)) }
function Test-GameRunning {
    # RetroBat starts every game through emulatorLauncher, which stays open while it plays
    if (Test-ProgramRunning @('emulatorLauncher', 'retroarch', 'Dolphin', 'Cemu', 'rpcs3', 'pcsx2-qt', 'pcsx2', 'xemu', 'xenia', 'xenia_canary', 'azahar', 'citra-qt', 'melonDS', 'duckstation-qt-x64-ReleaseLTCG', 'PPSSPPWindows64', 'flycast', 'ryujinx')) { return $true }
    try { $rg = Get-SsRunningGame; if ($null -ne $rg -and $rg.Running) { return $true } } catch { }
    return $false
}

# ---------------------------------------------------------------------------
#  Opening one of our other windows (2026-11-30). Steven: "I need to know if
#  something is loading or just broken, or just missed the button press."
#  So the button says "Opening..." straight away and stays that way until the
#  window is really up. If PowerShell refuses the script (or it stops before
#  its window appears) the reason is shown, not swallowed: its error output
#  goes to Cache\logs\start-<name>.txt and comes up in a box.
# ---------------------------------------------------------------------------
$script:openWatch = @()
function Start-ScriptWindow([string]$Script, [string]$Title, $Button) {
    $name = [System.IO.Path]::GetFileNameWithoutExtension($Script)
    $err = Join-Path $Ws ('Cache\logs\start-' + $name + '.txt')
    try { if (Test-Path -LiteralPath $err) { Remove-Item -LiteralPath $err -Force -ErrorAction SilentlyContinue } } catch { }
    if (-not (Test-Path -LiteralPath $Script)) { [void](Show-Choice $WizardName ("Could not find {0}.`n`nRun RUN THIS AFTER AN UPDATE.bat, or check that the drive is plugged in." -f $Script) @('OK')); return }
    # already open? bring nobody a second copy
    $have = @(Get-Process -Name powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq $Title })
    if ($have.Count -gt 0) { Log ("{0}: already open" -f $Title); try { [void][RBWiz.Win]::Front($have[0].MainWindowHandle) } catch { }; return }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = (Join-Path $env:SystemRoot 'System32\cmd.exe')
    $psi.Arguments = ('/d /c ""{0}" -NoProfile -ExecutionPolicy Bypass -STA -File "{1}" 2>"{2}""' -f $ps, $Script, $err)
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    try { $proc = [System.Diagnostics.Process]::Start($psi) } catch { [void](Show-Choice $WizardName ('Could not start it: ' + $_.Exception.Message) @('OK')); return }
    Log ("{0}: opening" -f $Title)
    $old = $null
    if ($null -ne $Button) { $old = $Button.Content; $Button.Content = 'Opening...'; $Button.IsEnabled = $false }
    $script:openWatch += [pscustomobject]@{ Proc = $proc; Title = $Title; Err = $err; Button = $Button; Old = $old; Since = [DateTime]::UtcNow; Slow = $false }
    if ($null -eq $script:openTimer) {
        $script:openTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:openTimer.Interval = [TimeSpan]::FromMilliseconds(400)
        $script:openTimer.Add_Tick({ Update-OpenWatch })
    }
    $script:openTimer.Start()
}
function Update-OpenWatch {
    $keep = @()
    foreach ($o in @($script:openWatch)) {
        $done = $false; $msg = ''
        try {
            $up = @(Get-Process -Name powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq $o.Title })
            if ($up.Count -gt 0) { $done = $true; Log ("{0}: open" -f $o.Title) }
            elseif ($o.Proc.HasExited) {
                $done = $true
                $txt = ''; try { if (Test-Path -LiteralPath $o.Err) { $txt = ([System.IO.File]::ReadAllText($o.Err)).Trim() } } catch { }
                if ($txt -ne '') {
                    if ($txt.Length -gt 900) { $txt = $txt.Substring(0, 900) + ' ...' }
                    $msg = ("{0} could not open. PowerShell said:`n`n{1}`n`n(Saved in _Wizard\Cache\logs\{2}. Send Claude a screenshot of this.)" -f $o.Title, $txt, (Split-Path $o.Err -Leaf))
                    Log ("{0}: could not open - {1}" -f $o.Title, ($txt -replace '\s+', ' '))
                } else { Log ("{0}: closed" -f $o.Title) }
            }
            elseif (-not $o.Slow -and ([DateTime]::UtcNow - $o.Since).TotalSeconds -gt 25) {
                $o.Slow = $true
                if ($null -ne $o.Button) { $o.Button.Content = 'Still opening (the first time can take a minute)...' }
            }
            elseif (([DateTime]::UtcNow - $o.Since).TotalSeconds -gt 180) { $done = $true; Log ("{0}: gave up waiting for its window" -f $o.Title) }
        } catch { $done = $true }
        if ($done) {
            if ($null -ne $o.Button) { try { $o.Button.Content = $o.Old; $o.Button.IsEnabled = $true } catch { } }
            if ($msg -ne '') { [void](Show-Choice $WizardName $msg @('OK')) }
        } else { $keep += $o }
    }
    $script:openWatch = $keep
    if ($keep.Count -eq 0 -and $null -ne $script:openTimer) { $script:openTimer.Stop() }
}
try {
    Add-Type -Namespace RBWiz -Name Win -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool SetForegroundWindow(System.IntPtr h);
[System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool ShowWindow(System.IntPtr h, int c);
public static bool Front(System.IntPtr h) { ShowWindow(h, 9); return SetForegroundWindow(h); }
'@
} catch { }

# Runs another of our scripts, captures everything it prints into the log,
# returns its exit code.
function Invoke-Step([string]$ScriptName, [string]$FriendlyName, [hashtable]$NamedArgs = @{}) {
    $p = Join-Path $ScriptsDir $ScriptName
    if (-not (Test-Path -LiteralPath $p)) { Log "step '$FriendlyName': $ScriptName not found"; return 1 }
    Log "step '$FriendlyName' starting"
    $global:LASTEXITCODE = 0
    # Hashtable splatting: an ARRAY splat would hand "-Quiet" over as a
    # positional argument instead of a switch, which is exactly the
    # "positional parameter cannot be found" error seen on 2026-08-27.
    #
    # The try/catch matters: these scripts inherit $ErrorActionPreference
    # = 'Stop', so one of them throwing would otherwise sail straight past
    # this function and kill the whole wizard in the middle of a repair. A
    # step that dies is a failed step, not a dead window.
    $out  = ''
    $code = 0
    if ((Get-Command Test-CanWorkInBackground -ErrorAction SilentlyContinue) -and (Test-CanWorkInBackground)) {
        # 2026-10-12: with the window open the step runs beside it, so the
        # window keeps moving (see "STAYING ALIVE WHILE WORKING").
        Enter-Working $FriendlyName
        try {
            $r = Invoke-InBackground $script:StepRunner @($p, $NamedArgs)
            if ($null -eq $r) { $code = 1; Log ("step '$FriendlyName' gave no answer") }
            else {
                $out = [string]$r.Out; $code = $r.Code
                if ([string]$r.Err -ne '') { Log ("step '$FriendlyName' threw: {0}" -f $r.Err) }
            }
        }
        catch {
            $code = 1
            Log ("step '$FriendlyName' could not run beside the window: {0}" -f $_.Exception.Message)
        }
        finally { Exit-Working }
        if ($null -eq $code) { $code = 0 }
        Log ("step '$FriendlyName' finished, exit code {0}" -f $code)
        if ($out) { Log ($out.TrimEnd()) }
        return $code
    }
    try {
        $out  = & $p @NamedArgs *>&1 | Out-String
        $code = $LASTEXITCODE
    }
    catch {
        $code = 1
        Log ("step '$FriendlyName' threw: {0}" -f $_.Exception.Message)
    }
    if ($null -eq $code) { $code = 0 }
    Log ("step '$FriendlyName' finished, exit code {0}" -f $code)
    if ($out) { Log ($out.TrimEnd()) }
    return $code
}

function Invoke-Health {
    [void](Invoke-Step 'Check-DriveHealth.ps1' 'health check' @{ Quiet = $true })
    $sp = Join-Path $Ws 'Cache\status.json'
    if (Test-Path -LiteralPath $sp) {
        $hs = (Get-Content -LiteralPath $sp -Raw | ConvertFrom-Json)
        $script:healthLast = $hs; $script:healthAt = [DateTime]::UtcNow   # PLAY uses this one if it is fresh
        return $hs
    }
    return $null
}

# --- RetroBat update auto-repair -------------------------------------------
# The six steps of RUN THIS AFTER AN UPDATE, run quietly with a progress
# window. Only triggered when system\version.info changes between launches.
function Invoke-UpdateRepair([string]$newVersion) {
    # This has a progress window of its own, which says more than the splash.
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $WizardName; $w.Width = 470; $w.Height = 150
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    $head = New-Text ("RetroBat updated to {0}." -f $newVersion) $ColText 15 $true
    $line = New-Text 'Putting your settings back...' $ColDim 14
    $line.Margin = '0,10,0,0'
    [void]$sp.Children.Add($head); [void]$sp.Children.Add($line)
    $w.Content = $sp
    $w.Show()
    function Update-Line([string]$t) {
        $line.Text = $t
        $w.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)
    }

    $steps = @(
        @('Restore-ProtectedFiles.ps1',  'putting protected files back'),
        @('Fix-Portability.ps1',         'fixing drive letters'),
        @('Apply-Settings.ps1',          'applying your settings'),
        @('Restore-CkauBookTheme.ps1',   'restoring theme collections'),
        @('Decompress-3DS.ps1',          'checking for new 3DS games'),
        @('Fix-VideoVolume.ps1',         'levelling video volume')
    )
    $failed = @()
    $n = 0
    foreach ($s in $steps) {
        $n++
        Update-Line ("Step {0} of {1}: {2}..." -f $n, $steps.Count, $s[1])
        $code = Invoke-Step $s[0] $s[1]
        if ($code -ne 0) { $failed += $s[1] }
    }
    $w.Close()
    return $failed
}

# --- profile helpers --------------------------------------------------------
function Set-ProfileTier([string]$ProfileFile, [string]$Tier) {
    $lines = @([System.IO.File]::ReadAllLines($ProfileFile))
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $t = $lines[$i].Trim()
        # skip comments: these files are full of explanation, and a commented
        # example line mentioning "tier =" must not be mistaken for the setting
        if ($t.StartsWith(';') -or $t.StartsWith('#')) { continue }
        if ($t -match '^\s*tier\s*=') { $lines[$i] = "tier    = $Tier"; break }
    }
    [System.IO.File]::WriteAllLines($ProfileFile, $lines, (New-Object System.Text.UTF8Encoding($false)))
}

# Handles the "new computer" and "wrong machine's profile" questions.
# Returns $true if settings were (re)applied.
function Resolve-ProfileQuestions {
    $mp = $null
    try { $mp = Resolve-MachineProfile -Root $Root -NoWrite } catch { Log "profile resolve failed: $_" }
    if ($null -eq $mp -or -not $mp.Ok) { return $false }

    if ($mp.Created) {
        $pick = Show-Choice $WizardName ("New computer: {0}`nGraphics card: {1}`n`nSuggesting the {2} tier." -f $mp.Machine, $mp.Gpu, $mp.Tier.ToUpper()) @("Use $($mp.Tier)", 'Pick another', 'Skip for now')
        if ($pick -eq 'Skip for now' -or $pick -eq '') { Log 'new computer: skipped'; return $false }
        $tier = $mp.Tier
        if ($pick -eq 'Pick another') {
            $t2 = Show-Choice $WizardName 'Pick a tier for this computer. Low favours smoothness, High favours picture quality. Settings > This computer changes it later.' @('Low', 'Medium', 'High')
            if ($t2 -eq '') { return $false }
            $tier = $t2.ToLower()
        }
        # Apply once (this creates the profile with the detected tier), then
        # correct the tier if the user picked a different one and re-apply.
        [void](Invoke-Step 'Apply-Settings.ps1' 'applying settings (new computer)')
        if ($tier -ne $mp.Tier) {
            $mp2 = $null
            try { $mp2 = Resolve-MachineProfile -Root $Root -NoWrite } catch { }
            if ($mp2 -and $mp2.ProfileFile -and (Test-Path -LiteralPath $mp2.ProfileFile)) {
                Set-ProfileTier $mp2.ProfileFile $tier
                Log "tier changed to $tier by user choice"
                [void](Invoke-Step 'Apply-Settings.ps1' 'applying settings (chosen tier)')
            }
        }
        return $true
    }

    # existing machine: is the drive still carrying another machine's settings?
    $activePath = Join-Path $Ws 'Settings\computers\active.txt'
    if (Test-Path -LiteralPath $activePath) {
        $activeText = [System.IO.File]::ReadAllText($activePath)
        if ($activeText -match 'machine\s*=\s*(.+)') {
            $activeMachine = $Matches[1].Trim()
            if ($activeMachine -and ($activeMachine -ine $mp.Machine)) {
                $pick = Show-Choice $WizardName ("You are on {0}, but the settings in this setup were applied for {1}." -f $mp.Machine, $activeMachine) @("Switch to $($mp.ProfileName)", "Keep $activeMachine's settings")
                if ($pick -like 'Switch*') {
                    [void](Invoke-Step 'Apply-Settings.ps1' 'switching machine')
                    return $true
                }
            }
        }
    }
    return $false
}

# --- the Play flow ----------------------------------------------------------
# ===========================================================================
#  WHO'S PLAYING?                                                (2026-10-12)
# ===========================================================================
#  Steven: "an optional window, just like Steam, where you can select which
#  profile to log in as when you hit PLAY ... without needing a password
#  after you've already put it in before, except maybe after a month or two
#  ... continue without logging in, and a little incognito toggle ... Maybe
#  you can toggle it off so it just stays logged in always."
#
#  Shown by PLAY when the drive knows at least one profile and the switch
#  (profile\picker.ini, also on the Profile tab) is on. Everybody who has
#  logged in here gets a tile. Picking somebody else puts the current person
#  away and brings theirs back (Enter-SocialPerson), with their own
#  switches, favourites and hidden games. A password is asked only when it
#  has not been typed on this drive for 60 days. Incognito lasts this
#  session only. Closing the window cancels PLAY.
#
#  Returns 'play' (carry on), 'cancel' (do not start), or 'wizard' (somebody
#  new: open the Profile tab instead).
# ---------------------------------------------------------------------------
function Show-WhoIsPlaying {
    if (-not $script:socialOk) { return 'play' }
    try { if (-not (Get-SocialAskWho $Ws)) { return 'play' } } catch { return 'play' }
    $cur = $null
    try { $cur = Read-SocialProfile $Ws } catch { }
    if ($null -eq $cur) { return 'play' }   # nobody has ever chosen on this drive yet
    # keep the login list's picture in step with the profile's (it keeps the trust date)
    if (-not $cur.Guest) { try { Add-SocialLogin $Ws $cur } catch { } }
    $people = @()
    try { $people = @(Get-SocialLogins $Ws) } catch { }
    if (-not $cur.Guest -and @($people | Where-Object { $_.Id -eq $cur.Id }).Count -eq 0) {
        $people = @([pscustomobject]@{ Id = $cur.Id; Username = $cur.Username; Avatar = $cur.Avatar; Trusted = '' }) + $people
    }
    if ($people.Count -eq 0) { return 'play' }

    Close-Splash
    $script:whoAnswer = 'cancel'
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = "Who's playing?"; $w.Width = 700; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.ResizeMode = 'NoResize'
    $w.Topmost = $true; Set-DialogOwner $w
    $script:whoWin = $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '28,22,28,22'
    $t = New-Text "Who's playing?" $ColText 26 $true; $t.HorizontalAlignment = 'Center'
    [void]$sp.Children.Add($t)

    $wp = New-Object System.Windows.Controls.WrapPanel; $wp.HorizontalAlignment = 'Center'; $wp.Margin = '0,18,0,6'
    $first = $null
    foreach ($p in $people) {
        if ([string]$p.Avatar -like 'custom:*' -and -not ((-not $cur.Guest) -and $cur.Id -eq $p.Id)) { try { [void](Get-SocialAvatarFile $Ws $p) } catch { } }
        $b = New-Object System.Windows.Controls.Button
        $b.Width = 132; $b.Height = 150; $b.Margin = '8'; $b.Tag = $p.Id; $b.Cursor = 'Hand'
        $here = (-not $cur.Guest) -and $cur.Id -eq $p.Id
        $b.Background = (New-Brush $(if ($here) { '#FF2A3A2E' } else { '#FF262636' }))
        $b.BorderBrush = (New-Brush $(if ($here) { $ColOnline } else { '#FF3A3A50' })); $b.BorderThickness = '2'
        $bs = New-Object System.Windows.Controls.StackPanel; $bs.HorizontalAlignment = 'Center'
        # The picture: the profile's own (2026-10-12 fix, Steven: "it's still
        # using a gameboy instead of the wizard image I chose"). The login list
        # can hold an old picture, so the person's own profile wins: the live
        # one for whoever is logged in, their put-away copy for anyone else.
        $face = $p
        try {
            if ($here) { $face = $cur }
            else { $pc = Read-SocialPersonCopy $Ws $p.Id; if ($null -ne $pc) { $face = $pc } }
        } catch { }
        $av = New-SocialAvatar $face 80 $here; $av.Margin = '0,4,0,8'; $av.HorizontalAlignment = 'Center'
        if ($null -eq $av.Source -and [string]$face.Avatar -like 'custom:*') {
            try {
                $own = Join-Path (Get-SocialPersonDir $Ws $p.Id) 'avatar.png'
                $bmp = Get-PixelBitmap $own
                if ($null -ne $bmp) { $av.Source = $bmp }
            } catch { }
        }
        [void]$bs.Children.Add($av)
        $n = New-Text $p.Username $ColText 15 $true; $n.HorizontalAlignment = 'Center'; $n.TextWrapping = 'NoWrap'; $n.TextTrimming = 'CharacterEllipsis'; $n.MaxWidth = 120
        [void]$bs.Children.Add($n)
        if ($here) { $h = New-Text 'logged in' $ColOnline 11; $h.HorizontalAlignment = 'Center'; [void]$bs.Children.Add($h) }
        $b.Content = $bs
        $b.Add_Click({ param($s2, $e2) Invoke-WhoPick ([string]$s2.Tag) })
        [void]$wp.Children.Add($b)
        if ($null -eq $first -or $here) { $first = $b }
    }
    [void]$sp.Children.Add($wp)

    $script:whoIncog = New-Object System.Windows.Controls.CheckBox
    $script:whoIncog.Content = 'Incognito: show me as offline this time'
    $script:whoIncog.Foreground = (New-Brush $ColText); $script:whoIncog.FontSize = 14; $script:whoIncog.HorizontalAlignment = 'Center'; $script:whoIncog.Margin = '0,8,0,0'
    $script:whoIncog.ToolTip = 'You still log in as yourself. Friends see you as offline until you close RetroBat and the wizard.'
    [void]$sp.Children.Add($script:whoIncog)

    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Center'; $row.Margin = '0,18,0,0'
    $g = New-Object System.Windows.Controls.Button; $g.Content = 'Continue without logging in'; $g.Padding = '14,7'; $g.FontSize = 14; $g.Margin = '0,0,10,0'
    $g.Add_Click({ Invoke-WhoGuest })
    $o = New-Object System.Windows.Controls.Button; $o.Content = 'Someone else...'; $o.Padding = '14,7'; $o.FontSize = 14
    $o.ToolTip = 'Log in or make a profile on the wizard''s Social page'
    $o.Add_Click({ $script:whoAnswer = 'wizard'; $script:whoWin.Close() })
    [void]$row.Children.Add($g); [void]$row.Children.Add($o)
    [void]$sp.Children.Add($row)

    $ask = New-Object System.Windows.Controls.CheckBox
    $ask.Content = 'Ask every time I press PLAY'; $ask.IsChecked = $true
    $ask.Foreground = (New-Brush $ColDim); $ask.FontSize = 12; $ask.HorizontalAlignment = 'Center'; $ask.Margin = '0,16,0,0'
    $ask.ToolTip = 'Off: PLAY goes straight in as whoever is logged in. Turn it back on from the Social page.'
    $ask.Add_Click({ param($s2, $e2) try { Set-SocialAskWho $Ws ([bool]$s2.IsChecked); Log ("who's playing: ask = {0}" -f [bool]$s2.IsChecked) } catch { } })
    [void]$sp.Children.Add($ask)

    $w.Content = $sp
    $w.Add_Loaded({ try { $script:whoWin.Topmost = $false; $script:whoWin.Activate() } catch { } })
    if ($null -ne $first) { try { [void]$first.Focus() } catch { } }
    [void]$w.ShowDialog()
    Log ("who's playing: {0}" -f $script:whoAnswer)
    return $script:whoAnswer
}

function Invoke-WhoPick([string]$Id) {
    $cur = Read-SocialProfile $Ws
    $incog = [bool]$script:whoIncog.IsChecked
    if ($null -ne $cur -and -not $cur.Guest -and $cur.Id -eq $Id) {
        try { Set-SocialIncognito $Ws $incog } catch { }
        $script:whoAnswer = 'play'; $script:whoWin.Close(); return
    }
    # what this drive knows, and what is online (when there is internet)
    $saved = $null
    try { $saved = Read-SocialPersonCopy $Ws $Id } catch { }
    $rec = $null
    $old = [System.Windows.Input.Mouse]::OverrideCursor
    [System.Windows.Input.Mouse]::OverrideCursor = [System.Windows.Input.Cursors]::Wait
    try {
        $all = Get-SocialPlayers $Ws
        if ($all.Ok) { $rec = @($all.Players | Where-Object { $null -ne $_ -and $_.Id -eq $Id }) | Select-Object -First 1 }
    } catch { }
    finally { [System.Windows.Input.Mouse]::OverrideCursor = $old }
    if ($null -eq $saved -and $null -eq $rec) {
        [void](Show-Choice "Who's playing?" "That profile has not been used on this setup since this switcher arrived, so it needs the internet once to log in, and GitHub could not be reached.`n`nTry again when you are online, or pick someone else." @('OK'))
        return
    }
    $hash = $(if ($null -ne $rec) { [string]$rec.Pw } else { [string]$saved.Pw })
    $name = $(if ($null -ne $rec) { $rec.Username } else { $saved.Username })
    $typed = $false
    if ($hash -ne '' -and -not (Test-SocialLoginTrusted $Ws $Id)) {
        $pw = Show-PasswordDialog "Who's playing?" ("Password for {0}:`n`nAsked every 60 days on this setup." -f $name) $false
        if ($null -eq $pw) { return }
        if ((Get-SocialPasswordHash $Id $pw) -ne $hash) { [void](Show-Choice "Who's playing?" 'That password is not right.' @('OK')); return }
        $typed = $true
    }
    $prof = Enter-SocialPerson $Id $rec $typed
    if ($null -eq $prof) { [void](Show-Choice "Who's playing?" 'That did not work. Details are in wizard.log.' @('OK')); return }
    try { Set-SocialIncognito $Ws $incog } catch { }
    Log ("who's playing: switched to {0}{1}" -f $prof.Username, $(if ($incog) { ' (incognito)' } else { '' }))
    $script:whoAnswer = 'play'
    $script:whoWin.Close()
}

# Guest for this session: the person is put away (their own copy waits in
# profile\people\) and nothing about anybody is sent.
function Invoke-WhoGuest {
    try {
        $cur = Read-SocialProfile $Ws
        if ($null -ne $cur -and -not $cur.Guest) {
            try {
                $gone = [pscustomobject]@{ State = 'offline'; InGame = $false; Game = ''; Console = ''; Since = '' }
                [void](Publish-SocialRecord $Ws $cur $gone $WizardVersion)
            } catch { }
            try { Add-SocialLogin $Ws $cur } catch { }
            [void](Save-SocialPersonCopy $Ws)
            Clear-SocialInvite $Ws
        }
        Set-SocialIncognito $Ws $false
        [void](Save-SocialProfile ([pscustomobject]@{ Guest = $true }))
        Log "who's playing: continuing without logging in"
    } catch { Log ("who's playing: guest - {0}" -f $_.Exception.Message) }
    $script:whoAnswer = 'play'
    $script:whoWin.Close()
}

# PLAY started with the wizard kept open for work in the background: bring
# that same window back instead of opening a second one.
function Show-WizardBack([string]$Area) {
    if (-not $script:playKeptOpen -or $null -eq $script:win) { return $false }
    try { $script:afterWork = ''; $script:win.WindowState = 'Normal'; [void]$script:win.Activate(); Show-Area $Area } catch { }
    return $true
}

# ===========================================================================
#  GETTING THE GAMES READY, WITHOUT THE WAIT                    (2026-12-07)
# ===========================================================================
#  Steven: "each time i've pressed PLAY it ... freezes for like 5-10 seconds
#  ... just do the health checks ... and only fix anything if anything is
#  off" / "make sure it happens and wont cause issues when it crashes" /
#  "The more we can show whats happening behind the scenes in a good looking
#  way, the better."
#
#  The six fix-ups PLAY used to run right here, in this window (so it froze),
#  every single time - Steam shelf, game lists, family filter, logo
#  backgrounds, logo outlines, logo sizes - now live in
#  scripts\GamePrep.ps1 and run in their own hidden window
#  (scripts\Run-GamePrep.ps1):
#    * after playing: PLAY leaves a small helper that waits for RetroBat to
#      close and then does them quietly (Start-GamePrepWatcher);
#    * at PLAY only when something changed since they last all worked (a
#      quick look at file sizes and dates, well under a second). Then PLAY
#      waits with the window alive and shows each step in the WORKING bar
#      (or under the logo on the small loading box).
#  If those two files are missing or cannot start, the fix-ups run here the
#  old way (Invoke-GamePrepInline), so PLAY never does less than it did.
# ---------------------------------------------------------------------------

# The old way, kept word for word as the safety net.
function Invoke-GamePrepInline {
    Log 'getting games ready: the old way, in this window'
    if ($script:steamOk) {
        try {
            $steamSync = Sync-SteamSystem -Root $Root
            Log ('steam: ' + $steamSync.Message)
        }
        catch { Log ('steam: could not sync the shelf - ' + $_.Exception.Message) }
    }
    try {
        if ($script:gameInfoOk) {
            try { . (Join-Path $ScriptsDir 'GameInfo.ps1') } catch { Log ('game lists: could not reload GameInfo.ps1 - ' + $_.Exception.Message) }
            $gi = Invoke-GameInfoSync -Root $Root
            foreach ($m in @($gi.Messages)) { Log ('game lists: ' + $m) }
            if ($gi.SettingsChanged) {
                Log 'game lists: controller settings changed, applying them'
                [void](Invoke-Step 'Apply-Settings.ps1' 'applying controller settings')
            }
        }
        elseif (Get-Command Sync-PlayerCounts -ErrorAction SilentlyContinue) {
            $pc = Sync-PlayerCounts -Root $Root
            Log ('player counts: ' + $pc.Message)
        }
        else { Log 'game lists: GameInfo.ps1 and PlayerCounts.ps1 not found, skipped' }
    }
    catch { Log ('game lists: could not apply - ' + $_.Exception.Message) }
    if ($script:familyOk) {
        try { $ff = Sync-FamilyFilter $Root $Ws; Log ('family filter: ' + $ff.Message) }
        catch { Log ('family filter: could not apply - ' + $_.Exception.Message) }
    }
    if ($script:logoBgOk) {
        try { $lb = Sync-LogoBackground $Root $Ws; Log ('logo backgrounds: ' + $lb.Message) }
        catch { Log ('logo backgrounds: could not apply - ' + $_.Exception.Message) }
    }
    if ($script:glowOk) {
        try { $lg = Sync-LogoGlow $Root $Ws; Log ('logo glow: ' + $lg.Message) }
        catch { Log ('logo glow: could not apply - ' + $_.Exception.Message) }
    }
    try {
        $lfLib = Join-Path $ScriptsDir 'LogoFit.ps1'
        if (Test-Path -LiteralPath $lfLib) {
            . $lfLib
            $lf = Sync-LogoFit $Root $Ws; Log ('logo fit: ' + $lf.Message)
            if ($lf.Fit -gt 0 -and (Get-Command Sync-GameSeries -ErrorAction SilentlyContinue)) { $gs2 = Sync-GameSeries $Root; Log ('logo fit: series pictures made again - ' + $gs2.Message) }
        }
    }
    catch { Log ('logo fit: could not apply - ' + $_.Exception.Message) }
}

# Waits, with the window (or the small loading box) alive, for a fix-up run:
# $Proc = the one PLAY just started, or $null = whichever run holds the lock
# (the after-play helper). Each step shows as "Logo outlines (5 of 6)" with a
# real progress bar. Gives up waiting after 5 minutes.
function Wait-GamePrep($Proc, [string]$Label) {
    $lockF = Join-Path $Ws 'Cache\prep.lock'
    $progF = Join-Path $Ws 'Cache\prep-progress.txt'
    $sync = $script:workSync
    $sub = $script:splashSub
    $t0 = [DateTime]::UtcNow
    $hold = @{ TimedOut = $false }
    $useBar = Test-CanWorkInBackground
    if ($useBar) { Enter-Working $Label }
    if ($null -ne $sub) { try { $sub.Text = $Label + '...' } catch { } }
    try {
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(150)
        $tick = {
            try {
                try {
                    $p = ([System.IO.File]::ReadAllText($progF)).Split('|')
                    if ($p.Count -ge 3 -and [int]$p[1] -gt 0) {
                        $txt = ('{0} ({1} of {2})' -f $p[2], $p[0], $p[1])
                        $sync.Detail = $txt
                        $sync.Percent = (([int]$p[0] - 1) * 100.0 / [int]$p[1])
                        if ($null -ne $sub) { $sub.Text = $Label + ': ' + $txt }
                    }
                } catch { }
                $over = $false
                if ($null -ne $Proc) { $over = $Proc.HasExited }
                else {
                    # the lock's owner is gone (or there is no lock): done
                    $over = $true
                    try {
                        if (Test-Path -LiteralPath $lockF) {
                            $lp = ([System.IO.File]::ReadAllText($lockF)).Trim().Split('|')
                            $op = Get-Process -Id ([int]$lp[0]) -ErrorAction SilentlyContinue
                            if ($null -ne $op -and [math]::Abs($op.StartTime.ToUniversalTime().Ticks - [long]$lp[1]) -lt 20000000) { $over = $false }
                        }
                    } catch { $over = $true }
                }
                if (-not $over -and ([DateTime]::UtcNow - $t0).TotalMinutes -gt 5) { $hold.TimedOut = $true; $over = $true }
                if ($over) { $frame.Continue = $false }
            } catch { $frame.Continue = $false }
        }.GetNewClosure()
        $t.Add_Tick($tick)
        $t.Start()
        try { [System.Windows.Threading.Dispatcher]::PushFrame($frame) }
        finally { $t.Stop() }
    }
    finally {
        try { $sync.Percent = $null } catch { }
        if ($useBar) { Exit-Working }
    }
    if ($hold.TimedOut) { Log ('getting games ready: still going after 5 minutes, not waiting any longer') }
    Log ('getting games ready: {0} took {1:0.0} s' -f $Label, ([DateTime]::UtcNow - $t0).TotalSeconds)
}

# A fix-up run going right now (PLAY's or the after-play helper's)?
function Test-GamePrepRunning {
    try {
        $lockF = Join-Path $Ws 'Cache\prep.lock'
        if (-not (Test-Path -LiteralPath $lockF)) { return $false }
        $lp = ([System.IO.File]::ReadAllText($lockF)).Trim().Split('|')
        $op = Get-Process -Id ([int]$lp[0]) -ErrorAction SilentlyContinue
        return ($null -ne $op -and [math]::Abs($op.StartTime.ToUniversalTime().Ticks - [long]$lp[1]) -lt 20000000)
    } catch { return $false }
}

# The logo editors write the same lists the fix-ups do: they wait for a run
# that is going (a few seconds right after RetroBat closes) to finish first.
function Wait-GamePrepIdle {
    if (Test-GamePrepRunning) { Wait-GamePrep $null 'Finishing the tidy-up from your last game' }
}

function Invoke-GamePrepAtPlay {
    $lib = Join-Path $ScriptsDir 'GamePrep.ps1'
    $run = Join-Path $ScriptsDir 'Run-GamePrep.ps1'
    if (-not (Test-Path -LiteralPath $lib) -or -not (Test-Path -LiteralPath $run)) { Log 'getting games ready: GamePrep.ps1 or Run-GamePrep.ps1 missing'; Invoke-GamePrepInline; return }
    try { . $lib } catch { Log ('getting games ready: could not load GamePrep.ps1 - ' + $_.Exception.Message); Invoke-GamePrepInline; return }
    if (Test-GamePrepRunning) {
        Log 'getting games ready: the tidy-up from the last game is still going, waiting for it'
        Wait-GamePrep $null 'Finishing the tidy-up from your last game'
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $clean = $false
    try { $clean = [bool](Test-GpClean $Root) } catch { $clean = $false }
    if ($clean) { Log ('getting games ready: nothing changed since they were last put right ({0} ms to check)' -f $sw.ElapsedMilliseconds); return }
    Log ('getting games ready: something changed, putting it right ({0} ms to check)' -f $sw.ElapsedMilliseconds)
    $resF = Join-Path $Ws 'Cache\prep-result.txt'
    try { if (Test-Path -LiteralPath $resF) { Remove-Item -LiteralPath $resF -Force } } catch { }
    $proc = $null
    try {
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $proc = Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $run + '"'), '-Root', ('"' + $Root + '"')) -WindowStyle Hidden -WorkingDirectory $env:TEMP -PassThru -ErrorAction Stop
    } catch { Log ('getting games ready: could not start Run-GamePrep.ps1 - ' + $_.Exception.Message); $proc = $null }
    if ($null -eq $proc) { Invoke-GamePrepInline; return }
    Wait-GamePrep $proc 'Getting your games ready'
    try { foreach ($l in [System.IO.File]::ReadAllLines($resF)) { Log ('getting games ready: ' + $l) } } catch { Log 'getting games ready: no report from Run-GamePrep.ps1 (see Cache\logs\game-prep.log)' }
}

# PLAY's last job: the helper that tidies up once RetroBat closes.
function Start-GamePrepWatcher {
    try {
        $run = Join-Path $ScriptsDir 'Run-GamePrep.ps1'
        if (-not (Test-Path -LiteralPath $run)) { return }
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Start-Process -FilePath $psExe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $run + '"'), '-Root', ('"' + $Root + '"'), '-AfterPlay') -WindowStyle Hidden -WorkingDirectory $env:TEMP -ErrorAction Stop | Out-Null
        Log 'getting games ready: a helper tidies up quietly once RetroBat closes'
    } catch { Log ('getting games ready: could not start the after-play helper - ' + $_.Exception.Message) }
}

function Start-PlayFlow {
    Log '--- Play flow ---'
    if (Test-RetroBatRunning) { Log 'RetroBat already running, nothing to do'; Close-Splash; return }

    # Who's playing? (2026-10-12) - first, so everything after it, the
    # netplay name included, is about the person who picked.
    $who = 'play'
    try { $who = Show-WhoIsPlaying } catch { Log ("who's playing: {0}" -f $_.Exception.Message); $who = 'play' }
    if ($who -eq 'cancel') { Log 'PLAY cancelled at Who''s playing'; return }
    if ($who -eq 'wizard') { if (-not (Show-WizardBack 'profile')) { Show-MainWindow $null 'profile' }; return }
    # (2026-11-30) messages from an admin wait here: read and answer, or later
    try {
        if (@(Get-UnreadAdminMessages).Count -gt 0) {
            Close-Splash
            if ((Show-MessagesWindow $true) -eq 'cancel') { Log 'PLAY cancelled at the messages'; return }
        }
    } catch { Log ('messages at PLAY: ' + $_.Exception.Message) }
    # Play time from here on belongs to whoever just picked (2026-10-17).
    if ($script:socialOk) {
        try { $me = Read-SocialProfile $Ws; [void](Update-SocialPlayLedger $Root $Ws $(if ($null -ne $me -and -not $me.Guest) { [string]$me.Id } else { 'guest' }) -Switch) } catch { Log ('play time: ' + $_.Exception.Message) }
    }

    # RetroBat update detection
    $cur = Get-RetroBatVersion
    $state = Read-KeyValues $StatePath
    $last = [string]$state['lastretrobatversion']
    if ($cur -ne '') {
        if ($last -eq '') {
            Log "first run, recording RetroBat version $cur"
            [System.IO.File]::WriteAllLines($StatePath, @("lastretrobatversion = $cur"), (New-Object System.Text.UTF8Encoding($false)))
        }
        elseif ($last -ne $cur) {
            Log "RetroBat version changed: $last -> $cur, running repair"
            # The @() matters. A PowerShell function that returns an EMPTY
            # array returns nothing at all, and $null.Count is not 0 - so
            # without it a repair where everything worked would be reported
            # as a failure, and the new version would never be recorded,
            # making the repair run again on every single launch.
            $failed = @(Invoke-UpdateRepair $cur)
            if ($failed.Count -eq 0) {
                [System.IO.File]::WriteAllLines($StatePath, @("lastretrobatversion = $cur"), (New-Object System.Text.UTF8Encoding($false)))
            }
            else {
                [void](Show-Choice $WizardName ("These repair steps had problems: {0}.`n`nRetroBat will still start. Run RUN THIS AFTER AN UPDATE.bat later, or check wizard.log." -f ($failed -join ', ')) @('OK'))
            }
        }
    }

    # profile questions (new computer / wrong machine)
    [void](Resolve-ProfileQuestions)

    # health check. (2026-12-26) Opening the wizard just ran one: PLAY within 10 minutes uses it
    # and does not make you sit through the same 4 seconds twice. A bad one is always looked at again.
    $status = $null
    if ($null -ne $script:healthLast -and $script:healthLast.overall -ne 'bad' -and ([DateTime]::UtcNow - $script:healthAt).TotalMinutes -lt 10) { $status = $script:healthLast; Log 'health check: fine a moment ago, not run again' }
    if ($null -eq $status) { $status = Invoke-Health }
    if ($status -and $status.overall -eq 'bad') {
        $firstBad = ''
        foreach ($p in $status.checks.PSObject.Properties) {
            if ($p.Value.status -eq 'bad') { $firstBad = "$($p.Value.title): $($p.Value.summary)"; break }
        }
        $pick = Show-Choice $WizardName ("Something needs attention:`n`n$firstBad") @('Open the wizard', 'Play anyway')
        if ($pick -eq 'Open the wizard') { if (-not (Show-WizardBack 'health')) { Show-MainWindow $status 'health' }; return }
    }

    # --- getting the games ready (2026-12-07, see GETTING THE GAMES READY) -
    #  The Steam shelf, game lists, family filter and the three logo fix-ups
    #  used to run here every time, freezing the window. Now they run only
    #  when something changed, beside the window, showing each step - and
    #  usually already happened after the last game (Start-GamePrepWatcher).
    #  Steam still starts quietly in the tray here (2026-11-22): a Steam game
    #  never cold-starts Steam, and RetroBat never kills it mid cloud-save.
    if ($script:steamOk -and (Get-Command Start-SteamQuietly -ErrorAction SilentlyContinue)) {
        try { Log ('steam: background - ' + (Start-SteamQuietly -Root $Root)) } catch { Log ('steam: could not start quietly - ' + $_.Exception.Message) }
    }
    try { Invoke-GamePrepAtPlay } catch { Log ('getting games ready: ' + $_.Exception.Message) }

    # --- the shared ScreenScraper login, for setups made before it ---------
    #  (2026-11-04) First-run setup was the only place that fetched it, so a
    #  setup made earlier never got it. Now any setup whose RetroBat is not
    #  signed in to ScreenScraper fetches it here, at most once a day, and
    #  signs in. A login RetroBat already has is never replaced.
    if ($script:frdOk -and $script:socialOk) {
        try {
            $mark = Join-Path $Ws 'Cache\social\scraper-check.txt'
            $due = (-not (Test-Path -LiteralPath $mark)) -or (((Get-Date) - (Get-Item -LiteralPath $mark).LastWriteTime).TotalHours -ge 20)
            $esCfg = Join-Path $Root 'emulationstation\.emulationstation\es_settings.cfg'
            $signedIn = (Test-Path -LiteralPath $esCfg) -and ([System.IO.File]::ReadAllText($esCfg) -match '<string name="ScreenScraperUser" value="[^"]+"')
            if ($due -and -not $signedIn) {
                New-Item -ItemType Directory -Force -Path (Split-Path $mark -Parent) | Out-Null
                [System.IO.File]::WriteAllText($mark, (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
                [void](Get-SocialSharedScraper $Ws)
                $sr = Set-FrdScraperIfMissing $Root $Ws (Get-SocialToken $Ws)
                Log ('scraper login: ' + $sr)
            }
        }
        catch { Log ('scraper login: could not apply - ' + $_.Exception.Message) }
    }

    # --- box art for games with none (3.3, scripts\AutoArt.ps1) -------------
    #  RetroBat is closed here, so the pictures fetched since last time go
    #  into the game lists now; then the hidden fetch looks for more (at most
    #  once a day) while people play, ready for the next PLAY.
    if ($script:autoArtOk -and (Test-AaOn $Root)) {
        try { $aan = Sync-AutoArt $Root $Ws; if ($aan -gt 0) { Log ("box art: put in the game lists for {0} game(s)" -f $aan) } } catch { Log ('box art: ' + $_.Exception.Message) }
        try { if (Start-AutoArt $Root $Ws) { Log 'box art: looking for games with no pictures' } } catch { }
    }

    # --- ckau-book, once it has arrived (2026-10-10) --------------------------
    #  A fresh install asks friends to fetch the ckau-book theme through
    #  RetroBat's own downloader. The first PLAY after it lands switches to it,
    #  but only from RetroBat's stock theme, and only ONCE (state.ini
    #  remembers), so somebody who later picks another theme keeps it.
    if ($script:netplayOk) {
        try {
            $stv = Read-KeyValues $StatePath
            $themeXml = Join-Path $Root 'emulationstation\.emulationstation\themes\ckau-book\theme.xml'
            if ([string]$stv['ckaubookswitched'] -ne 'yes' -and (Test-Path -LiteralPath $themeXml)) {
                $esPath = Join-Path $Root 'emulationstation\.emulationstation\es_settings.cfg'
                $curTheme = ''
                $m = [regex]::Match([System.IO.File]::ReadAllText($esPath), '<string name="ThemeSet" value="([^"]*)"')
                if ($m.Success) { $curTheme = $m.Groups[1].Value }
                if ($curTheme -eq '' -or $curTheme -eq 'es-theme-carbon') {
                    if (Set-EsStringSetting $Root 'ThemeSet' 'ckau-book') { Log 'theme: switched to ckau-book' }
                }
                $lines = @()
                if (Test-Path -LiteralPath $StatePath) { $lines = @([System.IO.File]::ReadAllLines($StatePath) | Where-Object { $_ -notmatch '^\s*ckaubookswitched\s*=' }) }
                $lines += 'ckaubookswitched = yes'
                [System.IO.File]::WriteAllLines($StatePath, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
            }
        }
        catch { Log ('theme: could not check for ckau-book - ' + $_.Exception.Message) }
    }

    # --- the netplay name follows the profile (2026-10-10) ------------------
    #  Same reason as above: es_settings.cfg can only be written while
    #  RetroBat is closed, and this is the last moment it is. One setting,
    #  only when it differs, and it can never stop the launch.
    if ($script:netplayOk) {
        try {
            $np = Get-NetplayWantedName
            if ($np -ne '' -and (Get-NetplaySettings $Root).Nickname -ne $np) {
                $r = Set-NetplaySettings $Root @{ Nickname = $np }
                Log ("netplay: name set to '{0}' ({1})" -f $np, $(if ($r.Ok) { 'ok' } else { $r.Message }))
            }
        }
        catch { Log ('netplay: could not set the name - ' + $_.Exception.Message) }
    }

    # --- the "Launch game?" screen on every console (2026-10-12) -------------
    #  Steven: "the launch game marker is NOT working on flash or Xbox". The
    #  list only reached RetroBat when RUN THIS AFTER AN UPDATE ran. Now it is
    #  checked here every time (scripts\LaunchMenu.ps1): it reads two small
    #  files and writes only when an emulator is missing, so a RetroBat update
    #  that replaces es_savestates.cfg is put right by the next PLAY. Honours
    #  the 'launchmenu' switch; it can never stop the launch.
    try {
        $lmLib = Join-Path $ScriptsDir 'LaunchMenu.ps1'
        if (Test-Path -LiteralPath $lmLib) {
            . $lmLib
            $lmOn = $true
            if ($script:featuresOk) { try { $lmOn = [bool](Test-Feature $Root 'launchmenu') } catch { $lmOn = $true } }
            $lm = Update-LaunchMenu -Root $Root -On $lmOn
            if (@($lm.Added).Count + @($lm.Removed).Count -gt 0 -or -not $lm.Ok) { Log ('launch menu: ' + $lm.Message) }
        }
    }
    catch { Log ('launch menu: could not check - ' + $_.Exception.Message) }

    # --- the Wii U "Wii Remotes or Pro Controller?" question (v3) -----------
    #  The question lives in system\scripts\wiiu-launch.vbs (put back from
    #  update-restore when missing) and in RetroBat's Wii U launch line in
    #  es_systems.cfg. A drive that got v3 through the updater, or whose
    #  RetroBat was just updated, has neither yet, so PLAY checks both every
    #  time and runs Fix-Portability (quietly) only when the line is wrong.
    try {
        $wuVbs = Join-Path $Root 'system\scripts\wiiu-launch.vbs'
        $wuMaster = Join-Path $Ws 'Program\restore\system\scripts\wiiu-launch.vbs'
        if (-not (Test-Path -LiteralPath $wuVbs) -and (Test-Path -LiteralPath $wuMaster)) {
            Copy-Item -LiteralPath $wuMaster -Destination $wuVbs -Force
            Log 'wiiu chooser: launcher put back from Program\restore'
        }
        $wuOn = $true
        $featIni = Join-Path $Ws 'Settings\features.ini'
        if (Test-Path -LiteralPath $featIni) { foreach ($fl in [System.IO.File]::ReadAllLines($featIni)) { if ($fl -match '^\s*wiiuchooser\s*=\s*off\b') { $wuOn = $false } } }
        $esSys = Join-Path $Root 'emulationstation\.emulationstation\es_systems.cfg'
        if (Test-Path -LiteralPath $esSys) {
            $esText = [System.IO.File]::ReadAllText($esSys)
            $wm = [regex]::Match($esText, '(?s)<system>(?:(?!</system>).)*?<name>wiiu</name>.*?<command>(.*?)</command>')
            $hasIt = ($wm.Success -and $wm.Groups[1].Value -match 'wiiu-launch\.vbs')
            if ($wm.Success -and ($hasIt -ne ($wuOn -and (Test-Path -LiteralPath $wuVbs)))) {
                $fp = Join-Path $ScriptsDir 'Fix-Portability.ps1'
                if (Test-Path -LiteralPath $fp) {
                    $null = & $fp -Quiet *>&1
                    Log 'wiiu chooser: Wii U launch line brought in step'
                }
            }
        }
    }
    catch { Log ('wiiu chooser: could not check - ' + $_.Exception.Message) }

    # --- "how to play" before keyboard games (2026-10-17), same idea -------
    try {
        $glVbs = Join-Path $Root 'system\scripts\game-launch.vbs'
        $glMaster = Join-Path $Ws 'Program\restore\system\scripts\game-launch.vbs'
        if (-not (Test-Path -LiteralPath $glVbs) -and (Test-Path -LiteralPath $glMaster)) {
            Copy-Item -LiteralPath $glMaster -Destination $glVbs -Force
            Log 'how to play: launcher put back from Program\restore'
        }
        $glOn = $true
        $featIni = Join-Path $Ws 'Settings\features.ini'
        if (Test-Path -LiteralPath $featIni) { foreach ($fl in [System.IO.File]::ReadAllLines($featIni)) { if ($fl -match '^\s*howtoplay\s*=\s*off\b') { $glOn = $false } } }
        $glOn = ($glOn -and (Test-Path -LiteralPath $glVbs))
        $esSys = Join-Path $Root 'emulationstation\.emulationstation\es_systems.cfg'
        if (Test-Path -LiteralPath $esSys) {
            $esText = [System.IO.File]::ReadAllText($esSys)
            $wrong = $false
            foreach ($gs in @('flash', 'scummvm', 'windows')) {
                $gm = [regex]::Match($esText, ('(?s)<system>(?:(?!</system>).)*?<name>{0}</name>.*?<command>(.*?)</command>' -f $gs))
                if (-not $gm.Success) { continue }
                $has = ($gm.Groups[1].Value -match 'game-launch\.vbs')
                $stock = ($gm.Groups[1].Value.Trim().StartsWith('"%HOME%\emulatorLauncher.exe"'))
                if (($glOn -and -not $has -and $stock) -or (-not $glOn -and $has)) { $wrong = $true }
            }
            if ($wrong) {
                $fp = Join-Path $ScriptsDir 'Fix-Portability.ps1'
                if (Test-Path -LiteralPath $fp) { $null = & $fp -Quiet *>&1; Log 'how to play: launch lines brought in step' }
            }
        }
    }
    catch { Log ('how to play: could not check - ' + $_.Exception.Message) }

    Log 'launching RetroBat'
    Start-GamePrepWatcher
    Close-Splash
    $script:playLaunched = $true
    # (2026-11-30) With RetroBat's start video on, our own player shows it while
    # RetroBat loads underneath: a loading circle, then "Ready" and A to go in
    # (scripts\Show-Splash.ps1). RetroBat's own intro is off for that one start.
    $spl = Join-Path $ScriptsDir 'Show-Splash.ps1'
    $useSplash = $false
    try { $useSplash = (Test-Path -LiteralPath $spl) -and ([System.IO.File]::ReadAllText((Join-Path $Root 'retrobat.ini')) -match '(?m)^\s*EnableIntro\s*=\s*1') } catch { }
    if ($useSplash) {
        try {
            Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-STA', '-File', ('"' + $spl + '"'), '-Root', ('"' + $Root + '"')) -WindowStyle Hidden
            Log 'start video: our player, RetroBat loading underneath'
            return
        } catch { Log ('start video: ' + $_.Exception.Message + ' - starting RetroBat as usual') }
    }
    Start-Process -FilePath (Join-Path $Root 'RetroBat.exe') -WorkingDirectory $Root
}

# ===========================================================================
#  THE SETUP FLOW  (-Setup)   ...   SETUP RETROBAT.bat at the top of the drive
# ===========================================================================
#  Pressed ONCE on a computer that has never played this drive, and again
#  only when something has stopped working. It is the only way in that is
#  allowed to change anything about the computer, and the only way in that
#  rebuilds the two icons at the top of the drive.
#
#  THE SHAPE IS THE DESIGN: every question first, then all the work with
#  nobody watching. Somebody setting up at a friend's house answers two
#  things in the first ten seconds and can then walk away, instead of being
#  called back to a dialog three minutes in.
#
#  A COMPUTER IT ALREADY KNOWS KEEPS ITS PROFILE. Pressing this twice must
#  not make a second profile or throw away a tier that was chosen on purpose.
#  It re-does everything else and asks about the buttons again, because the
#  buttons are the part that breaks when the drive changes letter.
#
#  It ends on the Play page, because the next thing anybody wants is to play.
# ---------------------------------------------------------------------------
# Move the drive to R: (Windows asks for permission), then put right the one
# thing on this computer that remembers the old letter by itself: Steam's
# library list. Returns the DriveLetter.ps1 result plus NewRoot and Extra
# (words to add to the message, or '').
function Invoke-DriveLetterMove {
    $oldRoot = $Root
    $dlr = Invoke-DriveLetterElevated -Root $Root
    Log ('drive letter: ' + $dlr.Message)
    $newRoot = ''
    $extra = ''
    if ($dlr.Changed) {
        $newRoot = $dlr.To + ':' + $oldRoot.Substring(2)
        if ($script:steamOk) {
            try {
                $oldLib = Join-Path (Split-Path $oldRoot -Parent) 'SteamLibrary'
                $newLib = Join-Path (Split-Path $newRoot -Parent) 'SteamLibrary'
                $s = Move-SteamLibraryLetter -Root $newRoot -OldLibraryPath $oldLib -NewLibraryPath $newLib
                Log ('steam after letter change: ' + $s.Message)
                if ($s.Changed -or -not $s.Ok) { $extra = "`n`n" + $s.Message }
            }
            catch { Log ('steam after letter change failed - ' + $_.Exception.Message) }
        }
    }
    $dlr | Add-Member -NotePropertyName NewRoot -NotePropertyValue $newRoot -Force
    $dlr | Add-Member -NotePropertyName Extra -NotePropertyValue $extra -Force
    return $dlr
}

# Open this wizard again from a new drive letter. The copy running now was
# opened from the old letter, so every path it holds is stale.
function Restart-WizardFrom([string]$NewRoot, [string]$Mode = '') {
    try {
        $vbs = Join-Path $NewRoot '_Wizard\Program\wizard\Launch-Wizard.vbs'
        $ws  = Join-Path $env:SystemRoot 'System32\wscript.exe'
        $a = '//nologo "' + $vbs + '"'
        if ($Mode -ne '') { $a += ' ' + $Mode }
        Start-Process -FilePath $ws -ArgumentList $a -ErrorAction Stop | Out-Null
        Log ('restarted the wizard from ' + $NewRoot + ' ' + $Mode)
    }
    catch { Log ('could not restart the wizard - ' + $_.Exception.Message) }
}

# ---------------------------------------------------------------------------
#  A CARRY-ABOUT DRIVE, OR THIS COMPUTER?                       (2026-10-17)
# ---------------------------------------------------------------------------
#  Steven: "the majority won't be using a hard drive ... if it is not on an
#  external drive, don't ask to rename the drive R:". The answer lives in
#  Settings\wizard.ini as "portable = yes" or "no". With no answer yet, a guess:
#  a USB or SD disk, or a removable one, is a carry-about drive; the drive
#  Windows runs from never is.
function Get-SetupPortable {
    $v = ''
    try { $v = [string](Read-KeyValues (Join-Path $Ws 'Settings\wizard.ini'))['portable'] } catch { }
    if ($v -eq 'yes') { return $true }
    if ($v -eq 'no') { return $false }
    return (Test-SetupOnCarryDrive)
}
function Test-SetupOnCarryDrive {
    try {
        $q = (Split-Path -Qualifier $Root).TrimEnd(':')
        if ($q -ieq ($env:SystemDrive.TrimEnd(':'))) { return $false }
        try {
            $disk = Get-Partition -DriveLetter $q -ErrorAction Stop | Get-Disk -ErrorAction Stop
            if (@('USB', 'SD', 'MMC') -contains [string]$disk.BusType) { return $true }
        } catch { }
        $ld = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='{0}:'" -f $q) -ErrorAction Stop
        if ([int]$ld.DriveType -eq 2) { return $true }
    } catch { }
    return $false
}
function Set-SetupPortable([bool]$On) {
    try {
        $f = Join-Path $Ws 'Settings\wizard.ini'
        $lines = @()
        if (Test-Path -LiteralPath $f) { $lines = @([System.IO.File]::ReadAllLines($f) | Where-Object { $_ -notmatch '^\s*portable\s*=' -and $_ -notmatch '^; portable: ' }) }
        $lines += '; portable: yes = this setup lives on a drive carried between computers'
        $lines += ('portable = ' + $(if ($On) { 'yes' } else { 'no' }))
        [System.IO.File]::WriteAllLines($f, [string[]]$lines)
    } catch { Log ('setup: could not save portable - ' + $_.Exception.Message) }
}
function Save-FirstRunMemory([string]$File, [string]$Mode, [bool]$Portable) {
    try {
        $keep = @()
        if (Test-Path -LiteralPath $File) { $keep = @([System.IO.File]::ReadAllLines($File) | Where-Object { $_ -notmatch '^\s*(mode|portable)\s*=' }) }
        $keep += ('mode = ' + $Mode); $keep += ('portable = ' + $(if ($Portable) { 'yes' } else { 'no' }))
        [System.IO.File]::WriteAllLines($File, [string[]]$keep)
    } catch { }
}

function Start-SetupFlow {
    Log '--- Setup flow ---'

    # --- 1. RetroBat must be closed: most of the work below writes settings
    if (Test-RetroBatRunning) {
        $pick = Show-Choice $WizardName "RetroBat is open.`n`nSetting up rewrites settings files that RetroBat rewrites again when it closes, so it has to be shut first." @('Close RetroBat', 'Stop')
        if ($pick -ne 'Close RetroBat') { Log 'setup: stopped, RetroBat left open'; Close-Splash; return }
        Close-RetroBat
        # (2026-12-07) check it really closed: RetroBat rewrites every game list when it exits
        if (Test-RetroBatRunning) { [void](Show-Choice $WizardName 'RetroBat is still open. Close it yourself, then run setup again.' @('OK')); Log 'setup: stopped, RetroBat would not close'; Close-Splash; return }
    }

    # --- 1a. a fresh install: Quick or Advanced, and the profile ----------
    #  (2026-10-10) The installer leaves _Wizard\Settings\first-run.txt. Quick
    #  asks only what nobody else can answer (who you are, where the buttons
    #  go) and picks good defaults for the rest; Advanced asks about each part.
    #  Everything asked here can be changed later on a tab, and the last
    #  message says which.
    $firstRun = Test-Path -LiteralPath (Join-Path $Ws 'Settings\first-run.txt')
    $setupMode = 'normal'
    # (2026-10-17) The questions are STEPS with a Back button on each
    # (Steven: "I forgot to add a profile name and clicked forward and
    # couldn't go back"). Answers wait in variables; nothing is done until
    # the last question is answered, so going back changes nothing.
    # A first run remembers its mode and the portable answer in
    # first-run.txt, so a restart from a new drive letter does not ask again.
    $frFile = Join-Path $Ws 'Settings\first-run.txt'
    $frMem = @{}
    if ($firstRun) { try { $frMem = Read-KeyValues $frFile } catch { } }
    if ($frMem['mode']) { $setupMode = [string]$frMem['mode'] }
    $portable = Get-SetupPortable
    if ($frMem['portable']) { $portable = ([string]$frMem['portable'] -eq 'yes') }

    $mp = $null
    try { $mp = Resolve-MachineProfile -Root $Root -NoWrite } catch { Log "setup: profile resolve failed: $_" }
    $wantTier = ''
    $places = @(); $doPlaces = $false
    $padChoice = ''
    $featureVals = $null

    $steps = @('mode', 'where', 'profile', 'features', 'letter', 'tier', 'places', 'pad')
    $i = 0; $dir = 1
    while ($i -ge 0 -and $i -lt $steps.Count) {
        $canBack = ($i -gt 0)
        $r = 'skip'
        switch ($steps[$i]) {
            'mode' {
                if (-not $firstRun -or $frMem['mode']) { break }
                Close-Splash
                $pick = Show-Choice $WizardName ("Welcome! The wizard is installed.`n`nQuick setup asks a few things and picks good defaults for everything else. Advanced setup asks about each part. Either way, it can all be changed later in the wizard.") @('Quick setup', 'Advanced setup')
                if ($pick -eq '') { Log 'setup: closed at the first question'; Close-Splash; return }
                $setupMode = $(if ($pick -eq 'Advanced setup') { 'advanced' } else { 'quick' })
                Log ("setup: first run, {0}" -f $setupMode)
                $r = 'next'
            }
            'where' {
                # (2026-10-17) Most people install RetroBat on their computer,
                # not a drive they carry about. Only a portable drive gets the
                # drive letter and the several-computers parts.
                if (-not $firstRun -or $frMem['portable']) { break }
                $btn = @('On a drive I carry between computers', 'On this computer')
                if (-not $portable) { $btn = @('On this computer', 'On a drive I carry between computers') }
                if ($canBack) { $btn = @('< Back') + $btn }
                $guess = $(if ($portable) { 'It looks like a drive you plug in.' } else { 'It looks like it is on this computer.' })
                $pick = Show-Choice $WizardName ("Where does this setup live?`n`n$guess`n`nOn a carry-about drive, the wizard also keeps the drive working on every computer it is plugged into (its own drive letter, a settings profile per computer). On this computer, none of that is needed. It can be changed later in Settings.") $btn
                if ($pick -eq '< Back') { $r = 'back'; break }
                if ($pick -eq '') { $r = 'next'; break }
                $portable = ($pick -eq 'On a drive I carry between computers')
                $r = 'next'
            }
            'profile' {
                if (-not $firstRun -or -not $script:socialOk) { break }
                $sp = $null
                try { $sp = Read-SocialProfile $Ws } catch { }
                if ($null -ne $sp -and -not $sp.Guest) { break }
                $btn = @('Make my profile', 'I have one', 'Play as a guest')
                if ($canBack) { $btn = @('< Back') + $btn }
                $p2 = Show-Choice $WizardName ("Make a profile?`n`nWith a profile you can add friends, see who is online and what they are playing, and they can see you. As a guest, nothing about you is ever sent.`n`nAlready have one from another setup? Pick 'I have one' and log in on the Social page.") $btn
                if ($p2 -eq '< Back') { $r = 'back'; break }
                if ($p2 -eq 'Make my profile') {
                    Invoke-SocialCreate
                    $made = $null; try { $made = Read-SocialProfile $Ws } catch { }
                    # Closed, or no name: ask again rather than carry on as a guest.
                    if ($null -eq $made -or $made.Guest) { $r = 'again'; break }
                }
                if ($null -eq (Read-SocialProfile $Ws)) { Invoke-SocialGuest }
                $r = 'next'
            }
            'features' {
                if (-not $firstRun -or $setupMode -ne 'advanced' -or -not $script:featuresOk) { break }
                try {
                    $fv = Show-FeaturePicker -AllowBack:$canBack
                    if ($script:fpBack) { $r = 'back'; break }
                    $featureVals = $fv
                } catch { Log "setup: feature picker failed: $_" }
                $r = 'next'
            }
            'letter' {
                # The drive letter, FIRST of everything that does work. Moved to
                # the start on 2026-09-25: icons and shortcuts made before a
                # letter change all pointed at the OLD letter. Now the letter
                # moves before anything is built, Steam's library list is
                # corrected on the spot, and setup restarts itself from the
                # new letter and carries on. Only on a carry-about drive
                # (2026-10-17), and only asked when it can actually be done.
                if (-not $script:driveLetterOk -or $setupMode -eq 'quick' -or -not $portable) { break }
                try {
                    $dl = Get-DriveLetterStatus -Root $Root
                    Log ('drive letter: ' + $dl.Line)
                    if ($dl.State -ne 'canchange' -and $dl.State -ne 'needsadmin') { break }
                    $btn = @('Yes, use R:', 'Leave it')
                    if ($canBack) { $btn = @('< Back') + $btn }
                    $pick = Show-Choice $WizardName ("Give this drive the letter R: on this computer?`n`nNothing on the drive needs it - everything here works out where it is by itself, and will keep working as {0}:. R: is a safety net for the odd setting inside an emulator that insists on a letter, and it is free because nothing else ever uses R:.`n`nWindows remembers this for this computer only, and will ask for permission first - say Yes. If Steam is open it closes for a moment so its link to the drive can be updated. Setup then restarts itself from R: and carries on." -f $dl.Current) $btn
                    if ($pick -eq '< Back') { $r = 'back'; break }
                    if ($pick -eq 'Yes, use R:') {
                        Save-FirstRunMemory $frFile $setupMode $portable
                        $dlr = Invoke-DriveLetterMove
                        if ($dlr.Changed) {
                            if ($null -ne $featureVals) { try { [void](Set-Features -Root $Root -Values $featureVals) } catch { } }
                            [void](Show-Choice $WizardName ($dlr.Message + $dlr.Extra + "`n`nSetup will now start again from " + $dlr.To + ": and carry on from here.") @('OK'))
                            Restart-WizardFrom -NewRoot $dlr.NewRoot -Mode '-Setup'
                            Close-Splash
                            return
                        }
                        [void](Show-Choice $WizardName $dlr.Message @('OK'))
                    }
                }
                catch { Log "setup: drive letter step failed: $_" }
                $r = 'next'
            }
            'tier' {
                if ($null -eq $mp -or -not $mp.Ok -or -not $mp.Created) {
                    if ($null -ne $mp -and $mp.Ok -and $dir -gt 0) { Log ("setup: {0} already has a profile ({1} tier), leaving it alone" -f $mp.Machine, $mp.Tier) }
                    break
                }
                if ($setupMode -eq 'quick') { $wantTier = [string]$mp.Tier; Log ("setup: quick, using the suggested {0} tier" -f $wantTier); break }
                $btn = @("Use $($mp.Tier)", 'Pick another')
                if ($canBack) { $btn = @('< Back') + $btn }
                $pick = Show-Choice $WizardName ("New computer: {0}`nGraphics card: {1}`n`nSuggesting the {2} tier. Low favours smoothness, High favours picture quality." -f $mp.Machine, $mp.Gpu, ([string]$mp.Tier).ToUpper()) $btn
                if ($pick -eq '< Back') { $r = 'back'; break }
                $wantTier = [string]$mp.Tier
                if ($pick -eq 'Pick another') {
                    $t2 = Show-Choice $WizardName 'Pick a tier for this computer. Settings > This computer changes it later.' @('Low', 'Medium', 'High')
                    if ($t2 -ne '') { $wantTier = $t2.ToLower() }
                }
                $r = 'next'
            }
            'places' {
                if (-not $script:localSetupOk) { break }
                $current = @()
                try { $current = @(Get-LocalSetupPlaces -WizardName $WizardName) } catch { }
                $msg = $(if ($portable) { "Where should this computer's buttons go?`n`nPlay, this wizard and a Controllers button, with icons copied onto the computer so they stay put when the drive is unplugged. Nothing is written to the drive." }
                         else { "Where should the buttons go?`n`nPlay, this wizard and a Controllers button." })
                $ans = Show-PlaceToggles $WizardName $msg $current -AllowBack:$canBack
                if ($ans.Back) { $r = 'back'; break }
                if ($ans.Ok) { $places = @($ans.Places); $doPlaces = $true }
                $r = 'next'
            }
            'pad' {
                if (-not $script:padShortcutOk -or $setupMode -eq 'quick') { break }
                $padOn = $false
                try { $padOn = Test-PadShortcutOn } catch { }
                if ($padOn) {
                    # Already on here: no question (2026-09-25). Installing again
                    # just refreshes this computer's copy of the helper.
                    $padChoice = 'on'
                    Log 'setup: controller shortcut already on - not asking'
                    break
                }
                $btn = @('Yes, turn it on', 'No thanks')
                if ($canBack) { $btn = @('< Back') + $btn }
                $pick = Show-Choice $WizardName "Open this wizard with a controller?`n`nWith this on, pressing SELECT + START together on any controller opens this wizard full screen, and you can use it with the controller. It only works when no game and no RetroBat menu is open, so it never gets in the way of quitting a game.`n`nIt only affects this computer, and it can be switched on or off any time in Settings." $btn
                if ($pick -eq '< Back') { $r = 'back'; break }
                $padChoice = $(if ($pick -eq 'Yes, turn it on') { 'on' } else { '' })
                $r = 'next'
            }
        }
        if ($r -eq 'again') { continue }
        if ($r -eq 'back') { $dir = -1 }
        elseif ($r -eq 'next') { $dir = 1 }
        # 'skip' keeps going the same way, so Back passes over steps that
        # had nothing to ask.
        $i += $dir
        if ($i -lt 0) { $i = 0; $dir = 1 }
    }

    # --- the answers, now that all of them are in ------------------------------
    if ($firstRun) {
        Set-SetupPortable $portable
        Log ("setup: this setup is {0}" -f $(if ($portable) { 'on a carry-about drive' } else { 'on this computer' }))
        if ($null -ne $featureVals) { try { [void](Set-Features -Root $Root -Values $featureVals); Log 'setup: features chosen' } catch { Log "setup: features: $_" } }
        # Video levelling needs ffmpeg, which is too big to ship through
        # GitHub. Without it the switch goes OFF, so setup does not fail a
        # step and the Health page does not warn forever.
        if ($script:featuresOk -and -not (Test-Path -LiteralPath (Join-Path $Ws 'Apps\tools\ffmpeg.exe')) -and $null -eq (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
            try { [void](Set-Features -Root $Root -Values @{ videovolume = $false }); $script:noFfmpeg = $true; Log 'setup: no ffmpeg, video levelling switched off' } catch { }
        }
    }

    # --- 3d. first run: the theme and netplay defaults ------------------------
    #  RetroBat is closed here, which is the only time es_settings.cfg can be
    #  written. ckau-book is the look this drive's extras are built for; it is
    #  only switched to when RetroBat's own theme downloader has put it there
    #  (about 2 GB, far better fetched by RetroBat than by this). Netplay gets
    #  private rooms and the profile name.
    $themeMissing = $false
    if ($firstRun -and $script:netplayOk) {
        try {
            if (Test-Path -LiteralPath (Join-Path $Root 'emulationstation\.emulationstation\themes\ckau-book\theme.xml')) {
                if (Set-EsStringSetting $Root 'ThemeSet' 'ckau-book') { Log 'setup: theme set to ckau-book' }
            }
            else { $themeMissing = $true }
            # Steven's RetroBat choices as the starting point (music off, only
            # the All games / 2 / 4 player collections, grid views, the
            # scraper login). Once, here, never on updates.
            if ($script:frdOk) {
                # the shared ScreenScraper login, locked, from the friends store
                $frKey = ''
                if ($script:socialOk) {
                    try { if (Get-SocialSharedScraper $Ws) { Log 'setup: shared scraper login fetched' }; $frKey = Get-SocialToken $Ws } catch { }
                }
                $fr = Set-FirstRunDefaults $Root $Ws $frKey
                Log ('setup: first-run defaults - ' + $fr.Message)
            }
            $np = @{ Private = $true }
            $nn = Get-NetplayWantedName
            if ($nn -ne '') { $np.Nickname = $nn }
            [void](Set-NetplaySettings $Root $np)
        } catch { Log "setup: theme/netplay defaults failed: $_" }
    }

    # --- 4. all the work, one progress window ------------------------------
    #  Built as ONE list first so "Step 4 of 9" counts what will actually run
    #  rather than what might.
    $work = New-Object System.Collections.ArrayList
    # (2026-12-07) a new setup starts with Steven's Setup Pack: every game's pictures and info,
    # the Browser Games look, his console intros and start-up videos (SetupPack.ps1). Not on his own drive.
    if ($firstRun -and -not (Test-Path -LiteralPath (Join-Path $Ws 'Owner'))) { [void]$work.Add(@('setuppack', '', 'getting the setup pack (art, game info, intros)')) }
    [void]$work.Add(@('script', 'Restore-ProtectedFiles.ps1', 'putting protected files back'))
    [void]$work.Add(@('script', 'Fix-Portability.ps1',        'pointing settings at this setup'))
    [void]$work.Add(@('script', 'Apply-Settings.ps1',         'applying your settings'))
    [void]$work.Add(@('script', 'Restore-CkauBookTheme.ps1',  'restoring theme collections'))
    [void]$work.Add(@('script', 'Decompress-3DS.ps1',         'checking for new 3DS games'))
    if (-not $script:noFfmpeg) { [void]$work.Add(@('script', 'Fix-VideoVolume.ps1', 'levelling video volume')) }
    if ($wantTier -ne '' -and $null -ne $mp -and $wantTier -ne [string]$mp.Tier) {
        [void]$work.Add(@('tier', $wantTier, "setting this computer to $($wantTier.ToUpper())"))
    }
    if ($doPlaces)          { [void]$work.Add(@('places', '', "putting this computer's buttons in place")) }
    if ($padChoice -ne '')  { [void]$work.Add(@('pad', $padChoice, 'setting up the controller shortcut')) }
    if ($script:shortcutsOk) {
        [void]$work.Add(@('roots',  '', 'rebuilding the buttons in the RetroBat folder'))
    }
    [void]$work.Add(@('health', '', 'checking everything over'))

    $status = Invoke-SetupWork $work $places
    Log 'setup: work finished'

    # --- 5. record RetroBat's version, or the next Play decides an update
    #        happened and runs all six steps over again -----------------------
    try {
        $cur = Get-RetroBatVersion
        if ($cur -ne '') {
            [System.IO.File]::WriteAllLines($StatePath, @("lastretrobatversion = $cur"), (New-Object System.Text.UTF8Encoding($false)))
        }
    }
    catch { Log "setup: could not record the RetroBat version - $_" }

    if ($firstRun) { Complete-FirstRun $themeMissing }

    Show-MainWindow $status 'play'
}

# The end of a fresh install: say where everything lives, set the first-run
# note aside, and tidy the installer's files out of the RetroBat folder.
function Complete-FirstRun([bool]$ThemeMissing) {
    $msg = "All set!`n`nYou can change any of this later in the wizard:`n  Social - your name, picture and friends`n  Games - add games, and the free online library`n  Online - playing with friends over the internet`n  Settings - this computer's picture quality, the extras, health checks`n  Help - updates, bug reports, ideas"
    if ($script:noFfmpeg) {
        $msg += "`n`nVideo volume levelling is off for now: it needs a free tool called ffmpeg, which is not in this setup yet."
    }
    # (2026-10-25) The installer fetches ckau-book in the background while
    # this setup runs, and leaves update\theme-downloading.txt until it is in.
    $themeComing = $false
    try {
        $tm = Join-Path $Ws 'Program\update\theme-downloading.txt'
        $themeComing = (Test-Path -LiteralPath $tm) -and (((Get-Date) - (Get-Item -LiteralPath $tm).LastWriteTime).TotalHours -lt 6)
    } catch { }
    if ($ThemeMissing -and $themeComing) {
        $msg += "`n`nThe ckau-book look is still downloading in the installer's window. Leave that window open; when its last bar is done, press Play and RetroBat switches to it by itself."
    }
    elseif ($ThemeMissing) {
        $msg += "`n`nOne optional thing: for the full look, open RetroBat, press START, go to UPDATES & DOWNLOADS > THEMES and install ckau-book (a big download, about 2 GB). Then press Play in the wizard and it switches to it for you. Everything else already works without it."
    }
    [void](Show-Choice $WizardName $msg @('Let''s play'))
    try {
        $safe = Join-Path $Ws 'Cache\Trash\installer'
        if (-not (Test-Path -LiteralPath $safe)) { [void](New-Item -ItemType Directory -Path $safe -Force) }
        Move-Item -LiteralPath (Join-Path $Ws 'Settings\first-run.txt') -Destination (Join-Path $safe ('first-run-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.txt')) -Force
        foreach ($f in @('INSTALL THE WIZARD.bat', 'Install-Wizard.ps1', 'token.txt')) {
            $p = Join-Path $Root $f
            if (Test-Path -LiteralPath $p) { Move-Item -LiteralPath $p -Destination (Join-Path $safe $f) -Force }
        }
        Log 'setup: first run finished, installer files set aside'
    } catch { Log "setup: could not tidy the installer files: $_" }
}

# Advanced setup: every switch on the Features tab, as checkboxes. Returns the
# chosen values, or $null on Cancel.
function Show-FeaturePicker([switch]$AllowBack) {
    $script:fpBack = $false
    $cat = Get-FeatureCatalogue
    $cur = @{}
    try { $cur = Get-Features $Root } catch { }
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $WizardName; $w.Width = 600; $w.Height = 560
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'
    $hd = New-Text 'The extras this wizard adds. All of them are on unless you untick them. Settings > This setup changes them later.' $ColText 14
    $hd.TextWrapping = 'Wrap'; $hd.Margin = '0,0,0,10'
    [System.Windows.Controls.DockPanel]::SetDock($hd, 'Top'); [void]$dp.Children.Add($hd)
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,12,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom')
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'
    $list = New-Object System.Windows.Controls.StackPanel
    $script:fpBoxes = @{}
    foreach ($k in $cat.Keys) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = [string]$cat[$k].title; $cb.FontSize = 14; $cb.Foreground = (New-Brush $ColText); $cb.Margin = '0,8,0,0'
        $on = $true
        if ($null -ne $cur -and $cur.Contains($k)) { $on = [bool]$cur[$k] }
        $cb.IsChecked = $on
        [void]$list.Children.Add($cb)
        $d = New-Text ([string]$cat[$k].desc) $ColDim 12; $d.Margin = '22,0,0,0'; $d.TextWrapping = 'Wrap'
        [void]$list.Children.Add($d)
        $script:fpBoxes[$k] = $cb
    }
    $sv.Content = $list
    $script:fpWin = $w; $script:fpOk = $false
    if ($AllowBack) {
        $bb = New-Object System.Windows.Controls.Button
        $bb.Content = '< Back'; $bb.Padding = '14,6'; $bb.FontSize = 14
        $bb.Add_Click({ $script:fpBack = $true; $script:fpWin.Close() })
        [void]$row.Children.Add($bb)
    }
    foreach ($pair in @(@('Skip', $false), @('Use these', $true))) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $pair[0]; $b.Tag = $pair[1]; $b.Padding = '14,6'; $b.FontSize = 14; $b.Margin = '8,0,0,0'
        $b.Add_Click({ param($s2, $e2) $script:fpOk = [bool]$s2.Tag; $script:fpWin.Close() })
        [void]$row.Children.Add($b)
    }
    [void]$dp.Children.Add($row); [void]$dp.Children.Add($sv)
    $w.Content = $dp
    [void]$w.ShowDialog()
    if (-not $script:fpOk) { return $null }
    $vals = @{}
    foreach ($k in $script:fpBoxes.Keys) { $vals[$k] = [bool]$script:fpBoxes[$k].IsChecked }
    return $vals
}


# Runs the list Start-SetupFlow built, behind one progress window that paints
# itself BEFORE the first step. Returns the health status, or $null.
function Invoke-SetupWork($Work, [string[]]$Places) {
    Close-Splash

    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $WizardName; $w.Width = 520; $w.Height = 160
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    $head = New-Text 'Setting this computer up...' $ColText 15 $true
    $line = New-Text 'Starting...' $ColDim 14
    $line.Margin = '0,10,0,0'; $line.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($head); [void]$sp.Children.Add($line)
    $w.Content = $sp
    $w.Show()
    # Paint it before the first step, not after the last one.
    $w.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)

    $status = $null
    $n = 0
    $total = @($Work).Count
    foreach ($item in @($Work)) {
        $n++
        $line.Text = ("Step {0} of {1}: {2}..." -f $n, $total, $item[2])
        $w.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)

        switch ([string]$item[0]) {
            'script' { [void](Invoke-Step ([string]$item[1]) ([string]$item[2])) }
            'tier'   {
                try {
                    $mp2 = Resolve-MachineProfile -Root $Root -NoWrite
                    if ($mp2 -and $mp2.ProfileFile -and (Test-Path -LiteralPath $mp2.ProfileFile)) {
                        Set-ProfileTier $mp2.ProfileFile ([string]$item[1])
                        [void](Invoke-Step 'Apply-Settings.ps1' 'applying the chosen tier')
                    }
                }
                catch { Log "setup: could not set the tier - $_" }
            }
            'places' {
                try {
                    if (@($Places).Count -eq 0) { [void](Remove-LocalSetup -Logger { param($m) Log $m }) }
                    else { [void](Install-LocalSetup -Root $Root -WizardName $WizardName -Places $Places -Logger { param($m) Log $m }) }
                }
                catch { Log "setup: buttons on this computer - $_" }
            }
            'pad' {
                try {
                    if ([string]$item[1] -eq 'on') { [void](Install-PadShortcut -Root $Root -Logger { param($m) Log $m }) }
                    elseif (Test-PadShortcutOn)    { [void](Remove-PadShortcut -Logger { param($m) Log $m }) }
                }
                catch { Log "setup: controller shortcut - $_" }
            }
            'setuppack' {
                try {
                    $spLib = Join-Path $ScriptsDir 'SetupPack.ps1'
                    if (Test-Path -LiteralPath $spLib) {
                        . $spLib
                        $spN = $n; $spTotal = $total; $spLine = $line; $spWin = $w
                        $spSay = { param($t) $spLine.Text = ('Step {0} of {1}: {2}...' -f $spN, $spTotal, $t); $spWin.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render) }.GetNewClosure()
                        $sp = Install-SetupPack $Root $Ws $spSay
                        Log ('setup: ' + $sp.Message)
                        if ($sp.Ok) { Log ('setup: ' + (Sync-SetupPack $Root $Ws).Message) }
                    }
                }
                catch { Log "setup: setup pack - $_" }
            }
            'roots' {
                try {
                    [void](Update-RootFiles     -Root $Root -Logger { param($m) Log $m })
                    [void](Update-RootShortcuts -Root $Root -WizardName $WizardName -Logger { param($m) Log $m })
                }
                catch { Log "setup: drive-root icons - $_" }
            }
            'health' { $status = Invoke-Health }
        }
    }

    try { $w.Close() } catch { }
    return $status
}



# ===========================================================================
#  DRIVING THIS WINDOW WITH A CONTROLLER                        (2026-09-23)
# ---------------------------------------------------------------------------
#  Any controller, through scripts\PadInput.ps1 (RetroBat's own SDL2).
#
#     LB / RB          previous / next tab (wraps round)
#     D-pad or stick   move between buttons, boxes and lists
#     A                press whatever is highlighted. On the Play tab the
#                      Play button is highlighted to start with.
#     B                back: closes a dropdown or a question box, otherwise
#                      goes back to the Play tab
#     right stick      scrolls the page
#     SELECT + START   closes the wizard
#
#  START ON ITS OWN DOES NOTHING, on purpose. One button that shuts the
#  wizard and launches RetroBat is too easy to hit by accident; getting to
#  Play and pressing A is two deliberate moves.
#
#  MOVING picks the nearest thing in that direction on screen (see
#  RBPadUi.Spatial), so the highlight can always cross from one list to the
#  one beside it and never gets stuck on the tab headers. On the Saves tab,
#  A on a game jumps to its saves on the right; B goes back to the game.
#
#  THE HINT BAR at the bottom lists the above. It only appears when the
#  wizard was opened with SELECT + START, or when a controller is actually
#  being used, and fades away after six seconds without a button press.
#
#  A glowing box shows what is highlighted. Clicking the mouse hides it, so
#  a mouse user never sees it at all.
#
#  ONLY WHEN THE WIZARD IS IN FRONT. Pressing buttons while another program
#  is in front does nothing here.
#
#  IT CAN NEVER BE THE PROBLEM. It loads after the window is already on
#  screen, every step is wrapped, and if the controller library will not
#  start the window simply works with the mouse, exactly as before.
# ---------------------------------------------------------------------------
$script:padTimer      = $null
$script:padUiOk       = $false
$script:padPrev       = 0
$script:padLastInput  = [DateTime]::MinValue
$script:padHeldDir    = ''
$script:padRepeatAt   = [DateTime]::MinValue
$script:padHintsShown = $false
$script:padFading     = $false
$script:padClickTarget = $null
$script:padDialogTimer = $false

# The glowing box, and a few things PowerShell cannot do comfortably itself:
# which of our windows is in front, the first thing on a page that can be
# highlighted, and pressing a button exactly the way a mouse click does.
function Initialize-PadUi {
    if (([System.Management.Automation.PSTypeName]'RBPadUi').Type) { return $true }
    try {
        Add-Type -AssemblyName System.Xaml
        $refs = @(
            [System.Windows.Window].Assembly.Location,
            [System.Windows.UIElement].Assembly.Location,
            [System.Windows.DependencyObject].Assembly.Location,
            [System.Xaml.XamlReader].Assembly.Location
        )
        Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;

// The controller highlight. v3 (Steven, 2026-10-14): "an amber glow,
// rippling like magic". A steady amber ring with a soft glow, and one fainter
// ring that keeps rippling outwards and fading. Phase runs 0 to 1 forever.
public class RBPadRing : Adorner
{
    public static readonly DependencyProperty PhaseProperty = DependencyProperty.Register(
        "Phase", typeof(double), typeof(RBPadRing),
        new FrameworkPropertyMetadata(0.0, FrameworkPropertyMetadataOptions.AffectsRender));
    public double Phase { get { return (double)GetValue(PhaseProperty); } set { SetValue(PhaseProperty, value); } }

    public RBPadRing(UIElement e) : base(e) { IsHitTestVisible = false; }

    public void StartRipple()
    {
        DoubleAnimation a = new DoubleAnimation(0.0, 1.0, new Duration(TimeSpan.FromSeconds(1.5)));
        a.RepeatBehavior = RepeatBehavior.Forever;
        BeginAnimation(PhaseProperty, a);
    }

    protected override void OnRender(DrawingContext dc)
    {
        Rect r = new Rect(AdornedElement.RenderSize);
        double p = Phase;
        Rect glow = r; glow.Inflate(4, 4);
        dc.DrawRoundedRectangle(null, new Pen(new SolidColorBrush(Color.FromArgb(70, 255, 184, 59)), 8), glow, 6, 6);
        Rect ring = r; ring.Inflate(2, 2);
        dc.DrawRoundedRectangle(null, new Pen(new SolidColorBrush(Color.FromRgb(255, 200, 90)), 2.5), ring, 4, 4);
        double g = 3 + 9 * p;
        Rect rip = r; rip.Inflate(g, g);
        byte al = (byte)(150 * (1 - p));
        dc.DrawRoundedRectangle(null, new Pen(new SolidColorBrush(Color.FromArgb(al, 255, 214, 120)), 2), rip, 5 + g, 5 + g);
    }
}

public static class RBPadUi
{
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")] static extern int GetGuiResources(IntPtr process, int kind);
    // how many window objects this program holds (Windows stops at 10,000)
    public static int WindowObjects() { return GetGuiResources(System.Diagnostics.Process.GetCurrentProcess().Handle, 1); }

    static RBPadRing ring;
    static UIElement ringOn;

    public static Window ActiveWindow()
    {
        IntPtr h = GetForegroundWindow();
        if (h == IntPtr.Zero) return null;
        HwndSource s = HwndSource.FromHwnd(h);
        if (s == null) return null;
        return s.RootVisual as Window;
    }

    public static void ShowRing(UIElement e)
    {
        HideRing();
        if (e == null || e is Window) return;
        AdornerLayer l = AdornerLayer.GetAdornerLayer(e);
        if (l == null) return;
        ring = new RBPadRing(e);
        ringOn = e;
        l.Add(ring);
        ring.StartRipple();
        FrameworkElement fe = e as FrameworkElement;
        if (fe != null) fe.BringIntoView();
    }

    public static void HideRing()
    {
        if (ring != null && ringOn != null)
        {
            AdornerLayer l = AdornerLayer.GetAdornerLayer(ringOn);
            if (l != null) l.Remove(ring);
        }
        ring = null;
        ringOn = null;
    }

    static bool Usable(DependencyObject d)
    {
        Control c = d as Control;
        if (c == null) return false;
        if (!c.Focusable || !c.IsEnabled || !c.IsVisible) return false;
        if (c is ScrollViewer || c is TabItem || c is TabControl || c is Label || c is Window || c is ToolTip) return false;
        return true;
    }

    public static UIElement FirstFocusable(DependencyObject root)
    {
        if (root == null) return null;
        Queue<DependencyObject> q = new Queue<DependencyObject>();
        q.Enqueue(root);
        while (q.Count > 0)
        {
            DependencyObject d = q.Dequeue();
            if (d != root && Usable(d)) return d as UIElement;
            if (!(d is Visual)) continue;
            int n = VisualTreeHelper.GetChildrenCount(d);
            for (int i = 0; i < n; i++) q.Enqueue(VisualTreeHelper.GetChild(d, i));
        }
        return null;
    }

    public static ScrollViewer FindScroll(DependencyObject start, DependencyObject root)
    {
        DependencyObject d = start;
        while (d != null)
        {
            ScrollViewer sv = d as ScrollViewer;
            if (sv != null && sv.ScrollableHeight > 0) return sv;
            d = (d is Visual) ? VisualTreeHelper.GetParent(d) : null;
        }
        if (root == null) return null;
        Queue<DependencyObject> q = new Queue<DependencyObject>();
        q.Enqueue(root);
        while (q.Count > 0)
        {
            DependencyObject x = q.Dequeue();
            ScrollViewer sv = x as ScrollViewer;
            if (sv != null && sv.ScrollableHeight > 0 && sv.IsVisible) return sv;
            if (!(x is Visual)) continue;
            int n = VisualTreeHelper.GetChildrenCount(x);
            for (int i = 0; i < n; i++) q.Enqueue(VisualTreeHelper.GetChild(x, i));
        }
        return null;
    }

    // SPATIAL NAVIGATION (2026-09-23). WPF's own arrow-key movement gets
    // stuck: a list will not let the highlight out sideways, and the tab
    // headers swallowed it. This picks the nearest thing that can be pressed
    // in the direction asked, by where things actually are on screen. The
    // tab headers are never candidates - the bumpers change tabs.
    public static UIElement Spatial(UIElement from, DependencyObject root, string dir)
    {
        Visual rv = root as Visual;
        if (rv == null || from == null) return null;
        Rect f;
        if (!TryBounds(from, rv, out f)) return null;
        double fcx = f.X + f.Width / 2, fcy = f.Y + f.Height / 2;
        UIElement best = null;
        double bestScore = double.MaxValue;
        foreach (UIElement c in AllUsable(root))
        {
            if (c == from) continue;
            if (c.IsAncestorOf(from) || from.IsAncestorOf(c)) continue;
            Rect r;
            if (!TryBounds(c, rv, out r)) continue;
            double cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2;
            double primary, gap, off;
            if (dir == "Down")
            {
                if (cy <= fcy + 1 || r.Top < f.Top + 2) continue;
                primary = Math.Max(0, r.Top - f.Bottom);
                gap = Math.Max(0, Math.Max(r.Left - f.Right, f.Left - r.Right));
                off = Math.Abs(cx - fcx);
            }
            else if (dir == "Up")
            {
                if (cy >= fcy - 1 || r.Bottom > f.Bottom - 2) continue;
                primary = Math.Max(0, f.Top - r.Bottom);
                gap = Math.Max(0, Math.Max(r.Left - f.Right, f.Left - r.Right));
                off = Math.Abs(cx - fcx);
            }
            else if (dir == "Right")
            {
                if (cx <= fcx + 1 || r.Left < f.Left + 2) continue;
                primary = Math.Max(0, r.Left - f.Right);
                gap = Math.Max(0, Math.Max(r.Top - f.Bottom, f.Top - r.Bottom));
                off = Math.Abs(cy - fcy);
            }
            else if (dir == "Left")
            {
                if (cx >= fcx - 1 || r.Right > f.Right - 2) continue;
                primary = Math.Max(0, f.Left - r.Right);
                gap = Math.Max(0, Math.Max(r.Top - f.Bottom, f.Top - r.Bottom));
                off = Math.Abs(cy - fcy);
            }
            else continue;
            double score = primary + gap * 3 + off * 0.3;
            if (score < bestScore) { bestScore = score; best = c; }
        }
        return best;
    }

    static bool TryBounds(UIElement e, Visual root, out Rect r)
    {
        r = Rect.Empty;
        try
        {
            if (!e.IsVisible || !root.IsAncestorOf(e)) return false;
            r = e.TransformToAncestor(root).TransformBounds(new Rect(e.RenderSize));
            return true;
        }
        catch { return false; }
    }

    static List<UIElement> AllUsable(DependencyObject root)
    {
        List<UIElement> list = new List<UIElement>();
        Queue<DependencyObject> q = new Queue<DependencyObject>();
        q.Enqueue(root);
        while (q.Count > 0)
        {
            DependencyObject d = q.Dequeue();
            UIElement u = d as UIElement;
            if (u != null && !u.IsVisible) continue;
            if (d != root && Usable(d) && !(d is ListBox)) list.Add((UIElement)d);
            if (!(d is Visual)) continue;
            int n = VisualTreeHelper.GetChildrenCount(d);
            for (int i = 0; i < n; i++) q.Enqueue(VisualTreeHelper.GetChild(d, i));
        }
        return list;
    }

    public static bool Inside(DependencyObject child, DependencyObject ancestor)
    {
        Visual a = ancestor as Visual;
        Visual c = child as Visual;
        if (a == null || c == null) return false;
        return a == c || a.IsAncestorOf(c);
    }

    public static Panel FindTabPanel(DependencyObject root)
    {
        Queue<DependencyObject> q = new Queue<DependencyObject>();
        q.Enqueue(root);
        while (q.Count > 0)
        {
            DependencyObject d = q.Dequeue();
            if (d is TabPanel) return (Panel)d;
            if (!(d is Visual)) continue;
            int n = VisualTreeHelper.GetChildrenCount(d);
            for (int i = 0; i < n; i++) q.Enqueue(VisualTreeHelper.GetChild(d, i));
        }
        return null;
    }

    // Exactly what a mouse click does: ButtonBase.OnClick. It toggles a
    // CheckBox AND raises Click, which is what every handler here listens to.
    public static bool Click(object o)
    {
        ButtonBase b = o as ButtonBase;
        if (b == null) return false;
        MethodInfo m = typeof(ButtonBase).GetMethod("OnClick", BindingFlags.NonPublic | BindingFlags.Instance);
        if (m == null) return false;
        m.Invoke(b, null);
        return true;
    }
}
'@
        return $true
    }
    catch { Log ("pad: could not build the highlight box - {0}" -f $_.Exception.Message); return $false }
}

# Started from the window's Loaded handler, and deliberately a moment LATER
# (Background priority) so the window is already on screen while the
# controller parts are being put together.
function Start-PadNav {
    try {
        [void]$script:win.Dispatcher.BeginInvoke([action]{ Initialize-PadNav }, [System.Windows.Threading.DispatcherPriority]::Background)
    } catch { Log ("pad: " + $_.Exception.Message) }
}

function Initialize-PadNav {
    try {
        # The SELECT + START helper on this computer: refresh it if the drive
        # has a newer one, restart it if it has stopped. Does nothing at all
        # on a computer where it is switched off.
        if ($script:padShortcutOk) { Update-PadShortcut -Root $Root -Logger { param($m) Log $m } }

        $lib = Join-Path $ScriptsDir 'PadInput.ps1'
        if (-not (Test-Path -LiteralPath $lib)) { Log 'pad: PadInput.ps1 not found, mouse only'; return }
        . $lib

        $dll = Join-Path $Root 'emulationstation\SDL2.dll'
        if (-not (Test-Path -LiteralPath $dll) -and $script:padShortcutOk) { $dll = Join-Path (Get-PadFolder) 'SDL2.dll' }
        if (-not [RBPad]::Init($dll)) { Log ("pad: controller library would not start - " + [RBPad]::LastError); return }

        # A timer started for boxes before the window existed stops here; the
        # window's own one takes over.
        if ($null -ne $script:padTimer) { try { $script:padTimer.Stop() } catch { }; $script:padTimer = $null }
        $script:padDialogTimer = $false
        $script:padUiOk = Initialize-PadUi
        Initialize-PadGlyphs
        $script:win.Add_SizeChanged({ if ($script:padBumpersPlaced) { Update-PadBumpers } })

        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(40)
        $t.Add_Tick({ try { Invoke-PadTick } catch { } })
        $t.Start()
        $script:padTimer = $t

        $script:win.Add_Closed({
            try { if ($null -ne $script:padTimer) { $script:padTimer.Stop(); $script:padTimer = $null } } catch { }
            try { [RBPad]::Quit() } catch { }
        })
        $script:win.Add_PreviewMouseDown({ try { if ($script:padUiOk) { [RBPadUi]::HideRing() } } catch { } })

        Log ("pad: controller control ready, {0} controller(s) connected" -f [RBPad]::Count)
        if ($script:padLaunch) {
            Show-PadHints
            Set-PadFocus (Get-PadDefault $script:win)
        }
    }
    catch { Log ("pad: " + $_.Exception.Message) }
}

# The button pictures in the hint bar and beside the tabs. They are drawn
# at 2 pixels per art pixel already, so they are shown at exactly one real
# screen pixel each (the same whole-number rule as every picture here), and
# they do NOT grow with the window - they sit next to text that does not.
function Initialize-PadGlyphs {
    try {
        $dpi = Get-DpiScale
        $k = [math]::Max(1, [math]::Round($dpi, [System.MidpointRounding]::AwayFromZero)) / $dpi
        $sc = New-Object System.Windows.Media.ScaleTransform($k, $k)
        $pairs = @(
            @('HintDpad', 'pad-dpad.png'), @('HintA', 'pad-a.png'), @('HintB', 'pad-b.png'),
            @('HintR', 'pad-rstick.png'), @('HintView', 'pad-view.png'), @('HintMenu', 'pad-menu.png'),
            @('BumperL', 'pad-lb.png'), @('BumperR', 'pad-rb.png')
        )
        foreach ($p in $pairs) {
            $img = $script:win.FindName($p[0])
            if ($null -eq $img) { continue }
            $bmp = Get-PixelBitmap (Join-Path $WizardDir $p[1])
            if ($null -eq $bmp) { continue }
            $img.Source = $bmp
            $img.LayoutTransform = $sc
        }
    }
    catch { Log ("pad: button pictures - " + $_.Exception.Message) }
}

# LB to the left of the first tab, RB to the right of the last one. The tab
# strip is nudged right once, the first time a controller is used, to make
# room, and stays there - the pictures fade with the hint bar but the tabs
# never jump back and forth.
$script:padBumpersPlaced = $false
function Update-PadBumpers {
    # v3: the tab strip is hidden, so there is nothing to put LB / RB beside.
    return
    try {
        if (-not $script:padUiOk -or $null -eq $script:bumperL -or $null -eq $script:bumperR) { return }
        if ($null -eq $script:bumperL.Source) { return }
        $tp = [RBPadUi]::FindTabPanel($script:tabs)
        if ($null -eq $tp) { return }
        $bw = [double]$script:bumperL.Source.PixelWidth * ([math]::Max(1, [math]::Round((Get-DpiScale), [System.MidpointRounding]::AwayFromZero)) / (Get-DpiScale))
        $bh = [double]$script:bumperL.Source.PixelHeight * ([math]::Max(1, [math]::Round((Get-DpiScale), [System.MidpointRounding]::AwayFromZero)) / (Get-DpiScale))
        $tp.Margin = New-Object System.Windows.Thickness(($bw + 12), 0, 0, 0)
        $script:win.UpdateLayout()

        $n = $script:tabs.Items.Count
        $first = $script:tabs.ItemContainerGenerator.ContainerFromIndex(0)
        $last  = $script:tabs.ItemContainerGenerator.ContainerFromIndex($n - 1)
        if ($null -eq $first -or $null -eq $last) { return }
        $p1 = $first.TransformToAncestor($script:tabsHost).Transform((New-Object System.Windows.Point(0, 0)))
        $p2 = $last.TransformToAncestor($script:tabsHost).Transform((New-Object System.Windows.Point($last.ActualWidth, 0)))
        $y = $p1.Y + ($first.ActualHeight - $bh) / 2
        $script:bumperL.Margin = New-Object System.Windows.Thickness(($p1.X - $bw - 6), $y, 0, 0)
        $script:bumperR.Margin = New-Object System.Windows.Thickness(($p2.X + 6), $y, 0, 0)
        $script:padBumpersPlaced = $true
    }
    catch { Log ("pad: bumpers - " + $_.Exception.Message) }
}

function Show-PadHints {
    $h = $script:padHints
    if ($null -eq $h) { return }
    $script:padLastInput = [DateTime]::UtcNow
    if ($script:padHintsShown -and -not $script:padFading) { return }
    foreach ($e in @($h, $script:bumperL, $script:bumperR)) {
        if ($null -eq $e) { continue }
        $e.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
        $e.Opacity = 1
        $e.Visibility = 'Visible'
    }
    $script:padHintsShown = $true
    $script:padFading = $false
    if (-not $script:padBumpersPlaced) {
        [void]$script:win.Dispatcher.BeginInvoke([action]{ Update-PadBumpers }, [System.Windows.Threading.DispatcherPriority]::Loaded)
    }
}

function Hide-PadHints {
    $h = $script:padHints
    if ($null -eq $h) { return }
    $script:padFading = $true
    $a = New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, 0.0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(900))))
    $a.Add_Completed({
        if ($script:padFading) {
            $script:padHints.Visibility = 'Collapsed'
            $script:padHintsShown = $false
            $script:padFading = $false
        }
    })
    $h.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
    foreach ($e in @($script:bumperL, $script:bumperR)) {
        if ($null -eq $e) { continue }
        $e.BeginAnimation([System.Windows.UIElement]::OpacityProperty,
            (New-Object System.Windows.Media.Animation.DoubleAnimation(1.0, 0.0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(900))))))
    }
}

# What gets highlighted first: the Play button on the Play tab, otherwise
# the first thing on the page that can be pressed. In a question box, its
# first button.
function Get-PadDefault($w) {
    if ($null -eq $w) { return $null }
    if ($w -eq $script:win) {
        if ($script:tabs.SelectedIndex -eq 0) { return $script:playButton }
        if ($script:padUiOk) { return [RBPadUi]::FirstFocusable($script:tabs.SelectedContent) }
        return $null
    }
    if ($script:padUiOk) { return [RBPadUi]::FirstFocusable($w) }
    return $null
}

function Set-PadFocus($el) {
    if ($null -eq $el) { return }
    try {
        [void]$el.Focus()
        [void][System.Windows.Input.Keyboard]::Focus($el)
        if ($script:padUiOk) { [RBPadUi]::ShowRing($el) }
    } catch { }
}

function Get-PadFocused {
    $el = [System.Windows.Input.Keyboard]::FocusedElement
    if ($el -is [System.Windows.UIElement] -and -not ($el -is [System.Windows.Window])) { return $el }
    return $null
}

# Where the highlight can travel: the open tab's page (never the tab headers
# - the bumpers change tabs), or the whole of a question box.
function Get-PadRoot($w) {
    if ($w -eq $script:win) { return $script:tabs.SelectedContent }
    return $w
}

function Move-PadFocus($w, [string]$dir) {
    $cur = Get-PadFocused
    if ($null -eq $cur -or [System.Windows.Window]::GetWindow($cur) -ne $w -or $cur -is [System.Windows.Controls.TabItem]) {
        Set-PadFocus (Get-PadDefault $w); return
    }

    # Inside an open dropdown, or up and down a list, WPF's own movement is
    # the right one: it scrolls the list and fetches rows that are not drawn
    # yet. Only when it cannot go any further does the highlight leave.
    $inList = ($cur -is [System.Windows.Controls.ListBoxItem]) -or ($cur -is [System.Windows.Controls.ComboBoxItem])
    if ($inList -and ($dir -eq 'Up' -or $dir -eq 'Down')) {
        $req = New-Object System.Windows.Input.TraversalRequest([System.Windows.Input.FocusNavigationDirection]::$dir)
        [void]$cur.MoveFocus($req)
        $now = Get-PadFocused
        if ($null -ne $now -and $now -ne $cur) {
            if ($script:padUiOk) { [RBPadUi]::ShowRing($now) }
            return
        }
        if ($cur -is [System.Windows.Controls.ComboBoxItem]) { return }
    }

    $next = $null
    if ($script:padUiOk) { $next = [RBPadUi]::Spatial($cur, (Get-PadRoot $w), $dir) }
    if ($null -ne $next) { Set-PadFocus $next; return }

    # Nothing further that way. Leave the highlight where it is.
    if ($script:padUiOk) { [RBPadUi]::ShowRing($cur) }
}

# The pad's work is queued on the window's dispatcher. Before the main window
# exists (setup, the Play checks) or after it closed, that is this thread's.
function Get-PadDispatcher {
    if ($null -ne $script:win) { return $script:win.Dispatcher }
    return [System.Windows.Threading.Dispatcher]::CurrentDispatcher
}

# A CONTROLLER IN THE BOXES THAT COME BEFORE OR AFTER THE MAIN WINDOW
# (2026-10-11). Setup's questions, the Play checks ("fix it or play anyway?")
# and the boxes after Play is pressed all appear with no main window open,
# and the controller only started with the main window - so they could only
# be answered with a mouse (Steven: "random popups ... arent controllable").
# Every dialog now calls this first. With the main window's controller
# already running it does nothing; otherwise it starts the same controller
# reading, the same timer and the same motion, just without the main window.
# It can never be the problem: every step is wrapped.
function Start-PadForDialogs {
    try {
        if ($null -ne $script:padTimer) { return }
        if (-not $script:motionOk) { Initialize-Motion }
        $lib = Join-Path $ScriptsDir 'PadInput.ps1'
        if (-not (Test-Path -LiteralPath $lib)) { return }
        if (-not ([System.Management.Automation.PSTypeName]'RBPad').Type -or $null -eq $script:PadBit) { . $lib }
        $dll = Join-Path $Root 'emulationstation\SDL2.dll'
        if (-not (Test-Path -LiteralPath $dll) -and $script:padShortcutOk) { $dll = Join-Path (Get-PadFolder) 'SDL2.dll' }
        if (-not [RBPad]::Init($dll)) { return }
        if (-not $script:padUiOk) { $script:padUiOk = Initialize-PadUi }
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(40)
        $t.Add_Tick({ try { Invoke-PadTick } catch { } })
        $t.Start()
        $script:padTimer = $t
        $script:padDialogTimer = $true
        Log 'pad: controller ready for the boxes (no main window)'
    }
    catch { Log ("pad: boxes - " + $_.Exception.Message) }
}

function Step-PadTab([int]$d) {
    $n = $script:tabs.Items.Count
    if ($n -lt 1) { return }
    # v3: LB / RB step through the AREAS on the rail, in rail order.
    $areas = @('play', 'games', 'profile', 'netplay', 'saves', 'settings', 'help')
    if ($null -ne $script:adminTab) { $areas += 'admin' }
    $cur = Get-RailArea
    $i = [array]::IndexOf($areas, $cur); if ($i -lt 0) { $i = 0 }
    $i = (($i + $d) % $areas.Count + $areas.Count) % $areas.Count
    $script:tabs.SelectedIndex = (Get-TabIndex $areas[$i])
    [void](Get-PadDispatcher).BeginInvoke([action]{ Set-PadFocus (Get-PadDefault $script:win) }, [System.Windows.Threading.DispatcherPriority]::Loaded)
}

# A press that opens a question box must not happen INSIDE the timer tick,
# so buttons are pressed a moment later, on their own.
function Invoke-PadClickLater($el) {
    $script:padClickTarget = $el
    [void](Get-PadDispatcher).BeginInvoke([action]{
        try {
            $t = $script:padClickTarget
            $script:padClickTarget = $null
            if ($null -eq $t) { return }
            if ($script:motionOk) { try { [RBMotion]::Pulse($t) } catch { } }
            if ($script:padUiOk) { [void][RBPadUi]::Click($t) }
            else { $t.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
        } catch { Log ("pad: press failed - " + $_.Exception.Message) }
    }, [System.Windows.Threading.DispatcherPriority]::Input)
}

function Invoke-PadSelect($w) {
    $el = Get-PadFocused
    if ($null -eq $el -or [System.Windows.Window]::GetWindow($el) -ne $w) {
        if ($w -eq $script:win -and $script:tabs.SelectedIndex -eq 0) { Set-PadFocus $script:playButton; Invoke-PadClickLater $script:playButton; return }
        Set-PadFocus (Get-PadDefault $w); return
    }
    if ($el -is [System.Windows.Controls.Primitives.ButtonBase]) { Invoke-PadClickLater $el; return }
    # A text box: the controller keyboard, opened a moment later, outside the
    # timer tick, like any other box that waits for an answer.
    if (($el -is [System.Windows.Controls.TextBox] -and -not $el.IsReadOnly) -or $el -is [System.Windows.Controls.PasswordBox]) {
        $script:padKbOpen = $el
        [void](Get-PadDispatcher).BeginInvoke([action]{
            $t = $script:padKbOpen; $script:padKbOpen = $null
            if ($null -ne $t) { Show-PadKeyboard $t }
        }, [System.Windows.Threading.DispatcherPriority]::Input)
        return
    }
    if ($el -is [System.Windows.Controls.ComboBoxItem]) {
        $cb = [System.Windows.Controls.ItemsControl]::ItemsControlFromItemContainer($el)
        if ($null -ne $cb) {
            $cb.SelectedItem = $cb.ItemContainerGenerator.ItemFromContainer($el)
            $cb.IsDropDownOpen = $false
            Set-PadFocus $cb
        }
        return
    }
    if ($el -is [System.Windows.Controls.ComboBox]) {
        $el.IsDropDownOpen = -not $el.IsDropDownOpen
        if ($el.IsDropDownOpen) {
            # Put the highlight on the choice that is already picked, so
            # up / down walks the list and A picks one.
            $script:padOpenCombo = $el
            [void](Get-PadDispatcher).BeginInvoke([action]{
                $cb = $script:padOpenCombo
                if ($null -eq $cb) { return }
                $i = [math]::Max(0, $cb.SelectedIndex)
                $it = $cb.ItemContainerGenerator.ContainerFromIndex($i)
                if ($null -ne $it) { [void]$it.Focus() }
            }, [System.Windows.Threading.DispatcherPriority]::Loaded)
        }
        return
    }
    if ($el -is [System.Windows.Controls.ListBoxItem]) {
        $el.IsSelected = $true
        # The Saves tab: picking a game fills the right-hand side, so the
        # highlight goes straight there instead of making you travel the
        # whole list to reach it. B brings it back to the game.
        $lb = [System.Windows.Controls.ItemsControl]::ItemsControlFromItemContainer($el)
        if ($null -ne $lb -and $lb -eq $script:saveListBox -and $null -ne $script:saveDetail) {
            [void](Get-PadDispatcher).BeginInvoke([action]{
                $first = $null
                if ($script:padUiOk) { $first = [RBPadUi]::FirstFocusable($script:saveDetail) }
                if ($null -ne $first) { Set-PadFocus $first }
            }, [System.Windows.Threading.DispatcherPriority]::Loaded)
        }
        return
    }
    if ($el -is [System.Windows.Controls.TabItem])     { $el.IsSelected = $true; return }
    if ($el -is [System.Windows.Controls.Expander])    { $el.IsExpanded = -not $el.IsExpanded; return }
    try {
        $peer = [System.Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($el)
        if ($null -ne $peer) {
            $inv = $peer.GetPattern([System.Windows.Automation.Peers.PatternInterface]::Invoke)
            if ($null -ne $inv) { $inv.Invoke() }
        }
    } catch { }
}

function Invoke-PadBack($w) {
    $el = Get-PadFocused
    if ($el -is [System.Windows.Controls.ComboBoxItem]) {
        $cb = [System.Windows.Controls.ItemsControl]::ItemsControlFromItemContainer($el)
        if ($null -ne $cb) { $cb.IsDropDownOpen = $false; Set-PadFocus $cb }
        return
    }
    if ($el -is [System.Windows.Controls.ComboBox] -and $el.IsDropDownOpen) { $el.IsDropDownOpen = $false; return }
    if ($w -ne $script:win) { try { $w.Close() } catch { }; return }
    if ($script:padUiOk -and $null -ne $el -and $null -ne $script:saveDetail -and [RBPadUi]::Inside($el, $script:saveDetail)) {
        $i = $script:saveListBox.SelectedIndex
        if ($i -ge 0) {
            $c = $script:saveListBox.ItemContainerGenerator.ContainerFromIndex($i)
            if ($null -ne $c) { Set-PadFocus $c; return }
        }
        Set-PadFocus $script:saveListBox
        return
    }
    # v3: B goes up one level - a Settings page back to Settings, anything
    # else back to Home.
    if ($script:tabs.SelectedIndex -ne 0) {
        if (@('features', 'machine', 'health') -contains (Get-RailArea)) { Show-Area 'settings' } else { Show-Area 'play' }
        [void](Get-PadDispatcher).BeginInvoke([action]{ Set-PadFocus (Get-PadDefault $script:win) }, [System.Windows.Threading.DispatcherPriority]::Loaded)
    }
    else { Set-PadFocus $script:playButton }
}

function Invoke-PadScroll($w, [bool]$down) {
    if (-not $script:padUiOk) { return }
    $root = $w
    if ($w -eq $script:win) { $root = $script:tabs.SelectedContent }
    $sv = [RBPadUi]::FindScroll((Get-PadFocused), $root)
    if ($null -eq $sv) { return }
    if ($down) { $sv.LineDown(); $sv.LineDown() } else { $sv.LineUp(); $sv.LineUp() }
}

# BOTH sticks pushed in together (L3 + R3) switch mouse mode, never L3 alone
# (2026-12-21), the same as the couch mouse and Ruby's Doghouse.
function Test-PadBothSticks([int]$New, [int]$State) {
    $both = $script:PadBit.L3 -bor $script:PadBit.R3
    return ((($State -band $both) -eq $both) -and (($New -band $both) -ne 0))
}

# Ruby's Doghouse (HomeBox.exe) has its own couch mouse for every window, so
# while it runs the wizard's mouse mode stays off and its hint is hidden
# (2026-12-21). Looked up every 3 seconds, not every tick.
$script:dogUp = $false
$script:dogUpNext = [DateTime]::MinValue
function Test-DoghouseUp {
    $now = [DateTime]::UtcNow
    if ($now -lt $script:dogUpNext) { return $script:dogUp }
    $script:dogUpNext = $now.AddSeconds(3)
    try {
        $script:dogUp = ($null -ne (Get-Process -Name 'HomeBox' -ErrorAction SilentlyContinue))
        if ($null -ne $script:win) {
            foreach ($n in @('HintMouse1', 'HintMouse2')) {
                $e = $script:win.FindName($n)
                if ($null -ne $e) { $e.Visibility = $(if ($script:dogUp) { 'Collapsed' } else { 'Visible' }) }
            }
        }
    } catch { }
    return $script:dogUp
}

function Invoke-PadTick {
    $s = [RBPad]::Poll()
    $prev = $script:padPrev
    $script:padPrev = $s
    $new = $s -band (-bnot $prev)
    $now = [DateTime]::UtcNow

    if ($script:padHintsShown -and -not $script:padFading -and ($now - $script:padLastInput).TotalSeconds -gt 6) { Hide-PadHints }

    $dog = Test-DoghouseUp

    # MOUSE MODE (both sticks) runs every tick, even with no button down: the stick
    # moves the pointer long before it is pushed far enough to count as a
    # direction. Only while one of our windows is in front.
    if ($script:padMouse) {
        if ($dog) { Set-PadMouse $false; return }
        $act = $script:win
        if ($script:padUiOk) { $act = [RBPadUi]::ActiveWindow() }
        if ($null -eq $act -and -not [RBMouse]::ForegroundIsOurs()) { Set-PadMouse $false; return }
        Invoke-PadMouseTick $new $s
        return
    }
    if ($s -eq 0) { $script:padHeldDir = ''; return }

    # A WINDOWS-DRAWN BOX OF OURS in front (the file picker for Add a game,
    # Publish a game, a profile picture). The highlight cannot work inside
    # it, so: both sticks = mouse mode to click about in it, B = Escape (cancel).
    if ($script:motionOk -and $script:padUiOk -and $null -eq [RBPadUi]::ActiveWindow() -and [RBMouse]::ForegroundIsOurs()) {
        $B0 = $script:PadBit
        if (-not $dog -and (Test-PadBothSticks $new $s)) { Set-PadMouse $true; return }
        if (($new -band $B0.B) -ne 0) { [RBMouse]::Tap(0x1B); return }
        return
    }

    # Only when one of OUR windows is in front.
    $active = $script:win
    if ($script:padUiOk) { $active = [RBPadUi]::ActiveWindow() }
    if ($null -eq $active) { return }

    Show-PadHints
    $B = $script:PadBit

    # SELECT + START closes the wizard. It leaves a note for the background
    # helper, which would otherwise see the same two buttons still held and
    # open the wizard straight back up again.
    if ((($s -band $B.Back) -ne 0) -and (($s -band $B.Start) -ne 0) -and (($new -band ($B.Back -bor $B.Start)) -ne 0)) {
        try {
            if ($script:padShortcutOk) { [System.IO.File]::WriteAllText((Join-Path (Get-PadFolder) 'wizard-closed.txt'), 'closed') }
        } catch { }
        Log 'pad: closed with SELECT + START'
        if ($active -ne $script:win) { try { $active.Close() } catch { } }
        $script:win.Close()
        return
    }

    if ($active -eq $script:win) {
        if (($new -band $B.LB) -ne 0) { Step-PadTab -1; return }
        if (($new -band $B.RB) -ne 0) { Step-PadTab 1;  return }
    }
    if (-not $dog -and (Test-PadBothSticks $new $s)) { Set-PadMouse $true; return }

    # The controller keyboard's shortcuts.
    if ($null -ne $script:padKbWin -and $active -eq $script:padKbWin) {
        if (($new -band $B.X) -ne 0) { Remove-PadKbChar; return }
        if (($new -band $B.Y) -ne 0) { Add-PadKbText ' '; return }
        if (($new -band $B.Start) -ne 0) { $script:padKbOk = $true; $script:padKbWin.Close(); return }
    }

    $dir = ''
    if     ($s -band ($B.Up    -bor $B.StickUp))    { $dir = 'Up' }
    elseif ($s -band ($B.Down  -bor $B.StickDown))  { $dir = 'Down' }
    elseif ($s -band ($B.Left  -bor $B.StickLeft))  { $dir = 'Left' }
    elseif ($s -band ($B.Right -bor $B.StickRight)) { $dir = 'Right' }
    if ($dir -ne '') {
        if ($script:padHeldDir -ne $dir) {
            $script:padHeldDir = $dir
            $script:padRepeatAt = $now.AddMilliseconds(420)
            Move-PadFocus $active $dir
        }
        elseif ($now -ge $script:padRepeatAt) {
            $script:padRepeatAt = $now.AddMilliseconds(110)
            Move-PadFocus $active $dir
        }
    }
    else { $script:padHeldDir = '' }

    if (($new -band $B.A) -ne 0) { Invoke-PadSelect $active; return }
    if (($new -band $B.B) -ne 0) { Invoke-PadBack $active; return }
    if ($s -band ($B.RStickUp -bor $B.RStickDown)) { Invoke-PadScroll $active (($s -band $B.RStickDown) -ne 0) }
}


# ===========================================================================
#  MOTION                                                       (2026-10-11)
# ---------------------------------------------------------------------------
#  Three small touches, all in RBMotion below (C#, so they run smoothly and
#  never trip over PowerShell's event scoping):
#
#    TABS      the new page glides in from the side it came from and fades
#              up, about a fifth of a second.
#    BUTTONS   grow a hair when the mouse is over them or the controller
#              highlight lands on them, and squish when pressed, springing
#              back. A button whose face is a pixel picture is left alone:
#              pixel art only stays sharp at whole sizes.
#    POPUPS    every question box and small window pops up from slightly
#              smaller and fades in, instead of just appearing.
#
#  IT CAN NEVER BE THE PROBLEM. If the C# will not compile, nothing moves and
#  everything works exactly as before. It also does nothing at all when
#  Windows' own "Show animations in Windows" is switched off.
#
#  THE MOUSE MODE lives here too (RBMouse): press BOTH STICKS in (L3 + R3)
#  and the left stick moves the mouse pointer, A clicks, the right stick scrolls.
#  B or both sticks again goes back to moving the highlight. For the odd spot the
#  highlight cannot reach.
# ---------------------------------------------------------------------------
$script:motionOk = $false

function Initialize-Motion {
    try {
        if (-not ([System.Management.Automation.PSTypeName]'RBMotion').Type) {
            Add-Type -AssemblyName System.Xaml
            $refs = @(
                [System.Windows.Window].Assembly.Location,
                [System.Windows.UIElement].Assembly.Location,
                [System.Windows.DependencyObject].Assembly.Location,
                [System.Xaml.XamlReader].Assembly.Location
            )
            Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;

public static class RBMotion
{
    static Window main;
    static bool on = true;
    static bool installed = false;
    static bool tabsHooked = false;
    static int lastTab = -1;
    const double Hover = 1.04, Press = 0.93;

    public static void Install(Window w, TabControl tabs)
    {
        // Called once for the boxes before any main window (w and tabs null),
        // and again when the main window opens: the second call only adds the
        // window and its tab strip.
        if (w != null) main = w;
        try { on = SystemParameters.ClientAreaAnimation; } catch { on = true; }
        if (!on) return;
        if (installed) { HookTabs(tabs); return; }
        installed = true;
        EventManager.RegisterClassHandler(typeof(Button), UIElement.MouseEnterEvent, new MouseEventHandler(delegate(object s, MouseEventArgs e) { To(s as Button, Hover, 110, false); }));
        EventManager.RegisterClassHandler(typeof(Button), UIElement.MouseLeaveEvent, new MouseEventHandler(delegate(object s, MouseEventArgs e) { Button b = s as Button; if (b != null && !b.IsKeyboardFocused) To(b, 1.0, 140, false); }));
        EventManager.RegisterClassHandler(typeof(Button), UIElement.GotKeyboardFocusEvent, new KeyboardFocusChangedEventHandler(delegate(object s, KeyboardFocusChangedEventArgs e) { if (e.NewFocus == s) To(s as Button, Hover, 110, false); }));
        EventManager.RegisterClassHandler(typeof(Button), UIElement.LostKeyboardFocusEvent, new KeyboardFocusChangedEventHandler(delegate(object s, KeyboardFocusChangedEventArgs e) { Button b = s as Button; if (b != null && e.OldFocus == s && !b.IsMouseOver) To(b, 1.0, 140, false); }));
        EventManager.RegisterClassHandler(typeof(Button), UIElement.PreviewMouseLeftButtonDownEvent, new MouseButtonEventHandler(delegate(object s, MouseButtonEventArgs e) { To(s as Button, Press, 60, false); }), true);
        EventManager.RegisterClassHandler(typeof(Button), UIElement.PreviewMouseLeftButtonUpEvent, new MouseButtonEventHandler(delegate(object s, MouseButtonEventArgs e) { Button b = s as Button; if (b != null) To(b, b.IsMouseOver ? Hover : 1.0, 260, true); }), true);
        EventManager.RegisterClassHandler(typeof(Window), FrameworkElement.LoadedEvent, new RoutedEventHandler(delegate(object s, RoutedEventArgs e) { PopIn(s as Window); }));
        HookTabs(tabs);
    }

    static void HookTabs(TabControl tabs)
    {
        if (tabs != null && !tabsHooked)
        {
            tabsHooked = true;
            lastTab = tabs.SelectedIndex;
            tabs.SelectionChanged += delegate(object s, SelectionChangedEventArgs e)
            {
                // A list or dropdown INSIDE a page raises this too, and bubbles
                // it up; only the tab strip's own change counts.
                if (e.OriginalSource != tabs) return;
                int now = tabs.SelectedIndex;
                SlideIn(tabs.SelectedContent as UIElement, now >= lastTab ? 1 : -1);
                lastTab = now;
            };
        }
    }

    // A button's face is a pixel picture when its content is an Image (or a
    // panel holding one). Those never scale.
    static bool Skip(Button b)
    {
        if (b == null) return true;
        object c = b.Content;
        if (c is Image) return true;
        Panel p = c as Panel;
        if (p != null) foreach (UIElement k in p.Children) if (k is Image) return true;
        return false;
    }

    // Reuses the button's own ScaleTransform once it has one. A button that
    // already carries some OTHER transform is left alone.
    static ScaleTransform Scale(Button b)
    {
        ScaleTransform st = b.RenderTransform as ScaleTransform;
        if (st != null && !st.IsFrozen) return st;
        Transform cur = b.RenderTransform;
        if (cur != null && !cur.Value.IsIdentity) return null;
        st = new ScaleTransform(1, 1);
        b.RenderTransformOrigin = new Point(0.5, 0.5);
        b.RenderTransform = st;
        return st;
    }

    static void To(Button b, double to, int ms, bool spring)
    {
        if (!on || Skip(b)) return;
        try
        {
            ScaleTransform st = Scale(b);
            if (st == null) return;
            DoubleAnimation a = new DoubleAnimation(to, new Duration(TimeSpan.FromMilliseconds(ms)));
            if (spring) { BackEase be = new BackEase(); be.Amplitude = 0.6; be.EasingMode = EasingMode.EaseOut; a.EasingFunction = be; }
            else { CubicEase ce = new CubicEase(); ce.EasingMode = EasingMode.EaseOut; a.EasingFunction = ce; }
            st.BeginAnimation(ScaleTransform.ScaleXProperty, a);
            st.BeginAnimation(ScaleTransform.ScaleYProperty, a);
        }
        catch { }
    }

    // The controller presses buttons without a mouse, so it asks for the
    // squish and spring itself.
    public static void Pulse(object o)
    {
        Button b = o as Button;
        if (!on || Skip(b)) return;
        try
        {
            ScaleTransform st = Scale(b);
            if (st == null) return;
            DoubleAnimationUsingKeyFrames k = new DoubleAnimationUsingKeyFrames();
            k.KeyFrames.Add(new EasingDoubleKeyFrame(Press, KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(70))));
            BackEase be = new BackEase(); be.Amplitude = 0.6; be.EasingMode = EasingMode.EaseOut;
            EasingDoubleKeyFrame back = new EasingDoubleKeyFrame(b.IsKeyboardFocused ? Hover : 1.0, KeyTime.FromTimeSpan(TimeSpan.FromMilliseconds(330)));
            back.EasingFunction = be;
            k.KeyFrames.Add(back);
            st.BeginAnimation(ScaleTransform.ScaleXProperty, k);
            st.BeginAnimation(ScaleTransform.ScaleYProperty, k);
        }
        catch { }
    }

    public static void SlideIn(UIElement el, int dir)
    {
        if (!on || el == null) return;
        try
        {
            Transform old = el.RenderTransform;
            TranslateTransform tt = new TranslateTransform(22 * dir, 0);
            el.RenderTransform = tt;
            CubicEase ce = new CubicEase(); ce.EasingMode = EasingMode.EaseOut;
            DoubleAnimation x = new DoubleAnimation(22 * dir, 0, new Duration(TimeSpan.FromMilliseconds(230)));
            x.EasingFunction = ce;
            // Put the old transform back the moment it lands, so nothing is
            // left half a pixel off (the pixel pictures would blur).
            x.Completed += delegate { el.RenderTransform = old; };
            tt.BeginAnimation(TranslateTransform.XProperty, x);
            DoubleAnimation f = new DoubleAnimation(0, 1, new Duration(TimeSpan.FromMilliseconds(170)));
            f.FillBehavior = FillBehavior.Stop;
            el.BeginAnimation(UIElement.OpacityProperty, f);
        }
        catch { }
    }

    public static void PopIn(Window w)
    {
        if (!on || w == null || w == main) return;
        try
        {
            FrameworkElement root = w.Content as FrameworkElement;
            if (root == null) return;
            Transform old = root.RenderTransform;
            Point oldO = root.RenderTransformOrigin;
            ScaleTransform st = new ScaleTransform(0.94, 0.94);
            root.RenderTransformOrigin = new Point(0.5, 0.5);
            root.RenderTransform = st;
            BackEase be = new BackEase(); be.Amplitude = 0.35; be.EasingMode = EasingMode.EaseOut;
            DoubleAnimation a = new DoubleAnimation(0.94, 1.0, new Duration(TimeSpan.FromMilliseconds(220)));
            a.EasingFunction = be;
            a.Completed += delegate { root.RenderTransform = old; root.RenderTransformOrigin = oldO; };
            st.BeginAnimation(ScaleTransform.ScaleXProperty, a);
            st.BeginAnimation(ScaleTransform.ScaleYProperty, a);
            DoubleAnimation f = new DoubleAnimation(0, 1, new Duration(TimeSpan.FromMilliseconds(160)));
            f.FillBehavior = FillBehavior.Stop;
            root.BeginAnimation(UIElement.OpacityProperty, f);
        }
        catch { }
    }
}

public static class RBMouse
{
    [StructLayout(LayoutKind.Sequential)] struct PT { public int X; public int Y; }
    [DllImport("user32.dll")] static extern bool GetCursorPos(out PT p);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint f, uint dx, uint dy, int data, UIntPtr extra);

    static double fx, fy;
    static bool have = false;

    // lx, ly: the stick, -32768..32767. Moves the pointer a little each tick,
    // slowly near the middle and fast at the edge, so it can be both precise
    // and quick.
    public static void Move(int lx, int ly, double scale)
    {
        PT p;
        if (!GetCursorPos(out p)) return;
        if (!have || Math.Abs(p.X - fx) > 2 || Math.Abs(p.Y - fy) > 2) { fx = p.X; fy = p.Y; have = true; }
        fx += Speed(lx) * scale; fy += Speed(ly) * scale;
        SetCursorPos((int)Math.Round(fx), (int)Math.Round(fy));
    }

    static double Speed(int v)
    {
        double a = Math.Abs(v) / 32767.0;
        if (a < 0.18) return 0;
        a = (a - 0.18) / 0.82;
        return Math.Sign(v) * (1.0 + a * a * 21.0);
    }

    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);

    // Is the window in front one of THIS program's, even a Windows-drawn one
    // such as the file picker (which the WPF check cannot see)?
    public static bool ForegroundIsOurs()
    {
        IntPtr h = GetForegroundWindow();
        if (h == IntPtr.Zero) return false;
        uint pid; GetWindowThreadProcessId(h, out pid);
        return pid == (uint)System.Diagnostics.Process.GetCurrentProcess().Id;
    }

    public static void Tap(byte vk) { keybd_event(vk, 0, 0, UIntPtr.Zero); keybd_event(vk, 0, 2, UIntPtr.Zero); }

    public static void Click()  { mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero); mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero); }
    public static void Wheel(bool down) { mouse_event(0x0800, 0, 0, down ? -60 : 60, UIntPtr.Zero); }
    public static void Reset() { have = false; }
}
'@
        }
        [RBMotion]::Install($script:win, $script:tabs)
        $script:motionOk = $true
        Log ("motion: ready{0}" -f $(if ([System.Windows.SystemParameters]::ClientAreaAnimation) { '' } else { ' (Windows has animations switched off, so nothing moves)' }))
    }
    catch { Log ("motion: off - " + $_.Exception.Message) }
}

# --- mouse mode -------------------------------------------------------------
$script:padMouse = $false

function Set-PadMouse([bool]$On) {
    if (-not $script:motionOk) { return }
    $script:padMouse = $On
    try {
        if ($On) {
            if ($script:padUiOk) { [RBPadUi]::HideRing() }
            [RBMouse]::Reset()
            if ($null -ne $script:padMouseNote) { $script:padMouseNote.Visibility = 'Visible' }
            Log 'pad: mouse mode on'
        }
        else {
            if ($null -ne $script:padMouseNote) { $script:padMouseNote.Visibility = 'Collapsed' }
            $f = Get-PadFocused
            if ($null -ne $f -and $script:padUiOk) { [RBPadUi]::ShowRing($f) }
            Log 'pad: mouse mode off'
        }
    } catch { }
}

# Called from Invoke-PadTick while mouse mode is on. Returns nothing; the
# tick stops after it.
function Invoke-PadMouseTick([int]$New, [int]$State) {
    $B = $script:PadBit
    if ((($New -band $B.B) -ne 0) -or (Test-PadBothSticks $New $State)) { Set-PadMouse $false; return }
    try {
        $scale = [math]::Max(1.0, (Get-DpiScale))
        [RBMouse]::Move([RBPad]::LX, [RBPad]::LY, $scale)
        if (($New -band $B.A) -ne 0) { [RBMouse]::Click() }
        if ($State -band ($B.RStickUp -bor $B.RStickDown)) { [RBMouse]::Wheel((($State -band $B.RStickDown) -ne 0)) }
    } catch { }
}

# ===========================================================================
#  SCROLLING, AND STAYING ALIVE WHILE WORKING                   (2026-10-12)
# ---------------------------------------------------------------------------
#  Steven: "scrolling goes WAY faster than necessary" and "when I click for
#  it to work on something, it all freezes ... someone else will think it's
#  broken."
#
#  SCROLLING. WPF scrolls a page the same 48 pixels for EVERY wheel message,
#  however small. A laptop touchpad sends dozens of small ones per swipe, so
#  the page flew. RBQol scrolls by how far the wheel actually turned instead
#  (Factor pixels per unit, 120 units a notch = about 36 pixels), and passes
#  the scroll out to the page around a list once the list hits its end.
#  Lists that scroll a whole row at a time (dropdowns, the Saves list) keep
#  their own scrolling.
#
#  WORKING. Every repair, apply and backup goes through Invoke-Step, which
#  used to run the script right here and freeze the window until it was
#  done. Now, while the window is open, the script runs in a second runspace
#  and the window keeps drawing: the WORKING bar shows at the top with a
#  moving bar, the tabs can still be looked through and scrolled, and every
#  button in the main window that would start something else is held back
#  (RBQol.Busy) with a "one thing at a time" nudge. Question boxes and small
#  windows are separate windows and are never held back. The code that
#  pressed the button still waits for the answer, exactly as before, so
#  nothing that came after a step has to change.
#
#  IT CAN NEVER BE THE PROBLEM. If the C# will not compile, the scrolling is
#  WPF's own and Invoke-Step runs the old way.
# ---------------------------------------------------------------------------
$script:qolOk = $false
$script:busyDepth = 0
$script:busyLabel = ''
$script:busyTimer = $null
$script:busyBlockedSeen = 0
$script:busyNudge = 0

function Initialize-Qol {
    if ($script:qolOk) { return }
    try {
        if (-not ([System.Management.Automation.PSTypeName]'RBQol').Type) {
            Add-Type -AssemblyName System.Xaml
            $refs = @(
                [System.Windows.Window].Assembly.Location,
                [System.Windows.UIElement].Assembly.Location,
                [System.Windows.DependencyObject].Assembly.Location,
                [System.Xaml.XamlReader].Assembly.Location
            )
            Add-Type -ReferencedAssemblies $refs -TypeDefinition @'
using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;

public static class RBQol
{
    public static double Factor = 0.3;
    public static bool Busy = false;
    public static int Blocked = 0;
    static Window main;
    static bool installed = false;

    public static void Install(Window w)
    {
        if (w != null) main = w;
        if (installed) return;
        installed = true;
        EventManager.RegisterClassHandler(typeof(Window), UIElement.PreviewMouseWheelEvent, new MouseWheelEventHandler(OnWheel));
        EventManager.RegisterClassHandler(typeof(Button), ButtonBase.ClickEvent, new RoutedEventHandler(OnClick));
        EventManager.RegisterClassHandler(typeof(ToggleButton), UIElement.PreviewMouseLeftButtonDownEvent, new MouseButtonEventHandler(OnDown));
        EventManager.RegisterClassHandler(typeof(ToggleButton), UIElement.PreviewKeyDownEvent, new KeyEventHandler(OnKey));
        EventManager.RegisterClassHandler(typeof(ComboBox), UIElement.PreviewMouseLeftButtonDownEvent, new MouseButtonEventHandler(OnDown));
    }

    // ---- scrolling ---------------------------------------------------------
    static void OnWheel(object sender, MouseWheelEventArgs e)
    {
        if (e.Handled || e.Delta == 0) return;
        DependencyObject d = e.OriginalSource as DependencyObject;
        int guard = 0;
        while (d != null && guard++ < 200)
        {
            ScrollViewer sv = d as ScrollViewer;
            if (sv != null && sv.ScrollableHeight > 0 && sv.VerticalScrollBarVisibility != ScrollBarVisibility.Disabled)
            {
                bool up = e.Delta > 0;
                bool can = up ? sv.VerticalOffset > 0.5 : sv.VerticalOffset < sv.ScrollableHeight - 0.5;
                if (can)
                {
                    if (sv.CanContentScroll) return;   // a row-at-a-time list: its own scrolling
                    sv.ScrollToVerticalOffset(sv.VerticalOffset - e.Delta * Factor);
                    e.Handled = true;
                    return;
                }
            }
            d = Up(d);
        }
    }

    static DependencyObject Up(DependencyObject d)
    {
        if (d is Visual || d is System.Windows.Media.Media3D.Visual3D)
        {
            DependencyObject p = VisualTreeHelper.GetParent(d);
            if (p != null) return p;
        }
        FrameworkElement fe = d as FrameworkElement;
        if (fe != null) return fe.Parent;
        FrameworkContentElement fce = d as FrameworkContentElement;
        if (fce != null) return fce.Parent;
        return null;
    }

    // ---- one thing at a time -------------------------------------------------
    static bool HoldBack(object s)
    {
        if (!Busy) return false;
        FrameworkElement fe = s as FrameworkElement;
        if (fe == null || main == null) return false;
        if ("busy-ok".Equals(fe.Uid)) return false;
        try { if (Window.GetWindow(fe) != main) return false; } catch { return false; }
        Blocked++;
        return true;
    }

    static void OnClick(object s, RoutedEventArgs e) { if (HoldBack(s)) e.Handled = true; }
    static void OnDown(object s, MouseButtonEventArgs e) { if (HoldBack(s)) e.Handled = true; }
    static void OnKey(object s, KeyEventArgs e)
    {
        if (e.Key != Key.Space && e.Key != Key.Enter) return;
        if (HoldBack(s)) e.Handled = true;
    }
}
'@
        }
        [RBQol]::Install($script:win)
        $script:qolOk = $true
        Log 'qol: scrolling and the working bar ready'
    }
    catch { Log ("qol: off - " + $_.Exception.Message) }
}

# Can a step run in the background right now? Only with the window open:
# PLAY closes the window first, and its own progress box works as before.
function Test-CanWorkInBackground {
    try { return ($script:qolOk -and $null -ne $script:win -and $script:win.IsVisible) } catch { return $false }
}

# ---------------------------------------------------------------------------
#  WHAT IS GOING ON RIGHT NOW                                   (2026-10-25)
# ---------------------------------------------------------------------------
#  Steven: stop me closing while anything is going, show it in the banner
#  with how far along it is, and let me move around the wizard meanwhile.
#  Each item: @{ Label; Detail; Safe }. Safe = touches nothing RetroBat uses,
#  so it may carry on while RetroBat runs (uploads, game downloads).
$script:workSync = [hashtable]::Synchronized(@{ Detail = '' })
$script:afterWork = ''
$script:closeNow = $false

function Get-RunningWork {
    $out = @()
    if ($script:busyDepth -gt 0) {
        $d = ''; try { $d = [string]$script:workSync.Detail } catch { }
        $bp = -1; try { if ($null -ne $script:workSync.Percent) { $bp = [double]$script:workSync.Percent } } catch { }
        $out += @{ Label = [string]$script:busyLabel; Detail = $d; Safe = $false; Percent = $bp }
    }
    try {
        $j = $script:adminLibJob
        if ($null -ne $j -and -not $j.Handle.IsCompleted) {
            $st = [string]$j.Sync.Stage
            $pc = -1
            if ($st -eq 'Uploading...') { $st = 'Uploading... {0}%' -f $j.Sync.Percent; try { $pc = [double]$j.Sync.Percent } catch { $pc = -1 } }
            $out += @{ Label = ('Uploading ' + [string]$j.Title); Detail = ([string]$j.Sync.Prefix + $st); Safe = $true; Percent = $pc }
        }
    } catch { }
    try {
        foreach ($lj in @($script:libJobs)) {
            if ($null -eq $lj -or $lj.Kind -ne 'install' -or $lj.Handle.IsCompleted) { continue }
            $d = ''; try { $d = Get-LibJobProgress $lj.Game } catch { }
            $pc = -1; try { $pc = Get-LibJobPercent $lj.Game } catch { }
            $out += @{ Label = ('Downloading ' + [string]$lj.Game.Title); Detail = $d; Safe = $true; Percent = $pc }
        }
        foreach ($qg in @($script:libQueue)) { $out += @{ Label = ('Waiting to download ' + [string]$qg.Title); Detail = ''; Safe = $true; Waiting = $true } }
    } catch { }
    return $out
}

function Format-RunningWork($Work) {
    return ((@($Work) | ForEach-Object { if ([string]$_.Detail -ne '') { '- {0}: {1}' -f $_.Label, $_.Detail } else { '- ' + $_.Label } }) -join "`n")
}

# What happens when everything is done: 'close', 'play' or nothing.
function Set-AfterWork([string]$What) {
    $script:afterWork = $What
    Log ("when the work is done: {0}" -f $What)
    if ($What -eq 'close') { try { $script:win.WindowState = 'Minimized' } catch { } }
    Start-WorkWatch
}

# PLAY on the home page.
function Invoke-PlayButton {
    # (2026-11-30) RetroBat already open: PLAY says so, and pressing it goes back to RetroBat.
    if (Test-RetroBatRunning) { Update-PlayState; try { $script:win.WindowState = 'Minimized' } catch { }; return }
    $work = @(Get-RunningWork)
    # (2026-11-30, Steven: "make it not close automatically and go to sleep mode
    # until in focus again") PLAY keeps the wizard, minimised and asleep.
    if ($work.Count -eq 0) { Start-PlayKeepWorking; return }
    $list = Format-RunningWork $work
    if (@($work | Where-Object { -not $_.Safe }).Count -gt 0) {
        $pick = Show-Choice $WizardName ("RetroBat starts as soon as this is done:`n`n{0}" -f $list) @('PLAY when it is done', 'Cancel')
        if ($pick -eq 'PLAY when it is done') { Set-AfterWork 'play' }
        return
    }
    $pick = Show-Choice $WizardName ("Still going:`n`n{0}`n`nIt carries on in the background while you play, and the wizard closes itself when it is done." -f $list) @('PLAY, keep it going', 'Cancel')
    if ($pick -eq 'PLAY, keep it going') { Set-AfterWork 'close'; Start-PlayKeepWorking }
}

# PLAY with the wizard kept open (down in the taskbar) for work that carries on.
# (2026-11-30, Steven: "when I click start I'd love to see a loading ... on the play
# button, and have the wizard stay up while it loads, and then the video can take
# the front") The wizard stays where it is with PLAY reading "Loading...", and
# steps aside (minimised, asleep) only once the start video, or RetroBat itself,
# is really on screen.
function Set-PlayLoading([bool]$On) {
    try {
        if ($null -eq $script:playButton) { return }
        if ($On) {
            $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = 'Loading'; $tb.FontSize = 28; $tb.TextAlignment = 'Center'
            $script:playButton.Content = $tb; $script:playLoadTb = $tb; $script:playShowsOpen = $null
            # let it paint before PLAY's own work starts
            $script:playButton.Dispatcher.Invoke([action]{ }, [System.Windows.Threading.DispatcherPriority]::Render)
        } else { $script:playLoadTb = $null; $script:playShowsOpen = $null; Update-PlayState; if ($null -eq $script:playShowsOpen -or -not $script:playShowsOpen) { $script:playButton.Content = 'PLAY' } }
    } catch { }
}
function Start-PlayKeepWorking {
    $script:playKeptOpen = $true
    $script:playLaunched = $false
    Set-PlayLoading $true
    try { Start-PlayFlow } finally { $script:playKeptOpen = $false }
    if (-not $script:playLaunched) { Set-PlayLoading $false; Update-PlayState; return }   # cancelled on the way in
    # wait (without holding anything up) for the start video or RetroBat to appear, then step aside
    $script:playWaitStart = [DateTime]::UtcNow; $script:playDots = 0
    if ($null -eq $script:playWaitTimer) {
        $script:playWaitTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:playWaitTimer.Interval = [TimeSpan]::FromMilliseconds(350)
        $script:playWaitTimer.Add_Tick({
            $script:playDots = ($script:playDots + 1) % 4
            if ($null -ne $script:playLoadTb) { $script:playLoadTb.Text = 'Loading' + ('.' * $script:playDots) }
            $up = $false
            try {
                if (@(Get-Process -Name powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'RetroBat start video' }).Count -gt 0) { $up = $true }
                elseif (@(Get-Process -Name emulationstation -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero }).Count -gt 0) { $up = $true }
            } catch { }
            if ($up -or ([DateTime]::UtcNow - $script:playWaitStart).TotalSeconds -gt 45) {
                $script:playWaitTimer.Stop()
                Set-PlayLoading $false
                try { $script:win.WindowState = 'Minimized' } catch { }
                Log $(if ($up) { 'PLAY: on screen, the wizard steps aside' } else { 'PLAY: nothing showed within 45 s, the wizard steps aside anyway' })
            }
        })
    }
    $script:playWaitTimer.Start()
}

# ---------------------------------------------------------------------------
#  Asleep while minimised (2026-11-30). The controller poll (25 times a
#  second) and the moving pictures stop, so a wizard left in the taskbar
#  while RetroBat runs costs nothing. Opening it again wakes everything and
#  checks RetroBat: PLAY reads "RetroBat is open" while it is.
# ---------------------------------------------------------------------------
$script:asleep = $false; $script:playShowsOpen = $false; $script:rbTicks = 0; $script:playLoadTb = $null; $script:playWaitTimer = $null
function Set-WizardAsleep([bool]$Sleep) {
    if ($Sleep -and $script:playKeptOpen) { return }   # PLAY's own boxes (Who's playing) still need the controller
    if ($Sleep -eq $script:asleep) { return }
    $script:asleep = $Sleep
    foreach ($n in @('padTimer', 'spriteTimer', 'rbTimer')) {
        try { $t = Get-Variable -Scope Script -Name $n -ValueOnly -ErrorAction SilentlyContinue; if ($null -ne $t) { if ($Sleep) { $t.Stop() } else { $t.Start() } } } catch { }
    }
    # the controller highlight ripples forever; nobody sees it while minimised (2026-12-25)
    if ($Sleep -and $script:padUiOk) { try { [RBPadUi]::HideRing() } catch { } }
    Log $(if ($Sleep) { 'asleep (minimised)' } else { 'awake' })
    if (-not $Sleep) { Update-PlayState }
}
function Update-PlayState {
    try {
        if ($null -eq $script:playButton) { return }
        if ($null -ne $script:playLoadTb) { return }   # PLAY is showing "Loading..." right now
        $open = Test-RetroBatRunning
        if ($open -eq $script:playShowsOpen) { return }
        $script:playShowsOpen = $open
        if ($open) {
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.Text = 'RetroBat is open'; $tb.FontSize = 24; $tb.TextAlignment = 'Center'; $tb.TextWrapping = 'Wrap'
            $script:playButton.Content = $tb
            $script:playButton.ToolTip = 'Back to RetroBat. Settings RetroBat rewrites as it closes wait until it is closed.'
        } else { $script:playButton.Content = 'PLAY'; $script:playButton.ToolTip = $null }
    } catch { }
}
# (2026-11-30) PS3 firmware: fetched from Sony in the background when this
# setup has PS3 games and no bios\PS3UPDAT.PUP yet (scripts\Get-Ps3Firmware.ps1).
function Start-Ps3FirmwareFetch([switch]$Force) {
    try {
        if (Test-Path -LiteralPath (Join-Path $Root 'bios\PS3UPDAT.PUP')) { return }
        $fw = Join-Path $ScriptsDir 'Get-Ps3Firmware.ps1'
        if (-not (Test-Path -LiteralPath $fw)) { return }
        $hasPs3 = @(Get-ChildItem -LiteralPath (Join-Path $Root 'roms\ps3') -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '\.(ps3|psn)$' }).Count -gt 0
        if (-not $hasPs3 -and -not $Force) { return }
        $st = Get-Ps3FirmwareStatus
        if (-not $Force -and $st.State -eq 'failed' -and $st.When -gt (Get-Date).AddHours(-6)) { return }   # not every start after a failure
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $fw + '"'), '-Root', ('"' + $Root + '"')) -WindowStyle Hidden
        Log 'ps3 firmware: fetching from Sony in the background'
    } catch { Log ('ps3 firmware: ' + $_.Exception.Message) }
}
function Get-Ps3FirmwareStatus {
    if (Test-Path -LiteralPath (Join-Path $Root 'bios\PS3UPDAT.PUP')) { return @{ State = 'ready'; Why = ''; When = (Get-Date) } }
    $f = Join-Path $Ws 'Cache\ps3-firmware.txt'
    if (-not (Test-Path -LiteralPath $f)) { return @{ State = 'none'; Why = ''; When = [DateTime]::MinValue } }
    $t = ''; try { $t = [System.IO.File]::ReadAllText($f).Trim() } catch { }
    $p = $t.Split('|', 2)
    return @{ State = $p[0]; Why = $(if ($p.Count -gt 1) { $p[1] } else { '' }); When = (Get-Item -LiteralPath $f).LastWriteTime }
}
function Start-RetroBatWatch {
    if ($null -ne $script:rbTimer) { return }
    $script:rbTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:rbTimer.Interval = [TimeSpan]::FromSeconds(3)
    $script:rbTimer.Add_Tick({ Update-PlayState; $script:rbTicks++; if ($script:rbTicks % 5 -eq 1) { Update-MessageBell } })
    if (-not $script:asleep) { $script:rbTimer.Start() }
}

# (2026-12-21, Steven: "close retrobat and boom, wizard's there") A wizard that
# is still open comes back to the front, the size it was, once RetroBat has
# closed. Runs while asleep too, so it is its own timer. RetroBat must be gone
# for two looks in a row, so RetroBat restarting itself does not count.
$script:backTimer = $null; $script:backSeen = $false; $script:backGone = 0

# (2026-12-25) Left minimised for hours, the wizard sometimes runs out of window
# objects ("used all of its system allowance of handles"). Once a minute, note
# the count in wizard.log whenever it has grown by another 500, so the log shows
# when it climbs and what was going on. Costs nothing.
$script:woTicks = 0; $script:woLast = 0
function Watch-WindowObjects {
    try {
        $script:woTicks++
        if (-not $script:padUiOk -or $script:woTicks % 40 -ne 1) { return }
        $n = [RBPadUi]::WindowObjects()
        if ($script:woLast -eq 0 -or $n -ge $script:woLast + 500) {
            Log ('window objects: {0}{1}' -f $n, $(if ($script:asleep) { ' (minimised)' } else { '' }))
            $script:woLast = $n
        }
    } catch { }
}
function Start-WizardBackWatch {
    if ($null -ne $script:backTimer) { return }
    $script:backTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:backTimer.Interval = [TimeSpan]::FromMilliseconds(1500)
    $script:backTimer.Add_Tick({ Watch-WindowObjects; Invoke-WizardBackTick })
    $script:backTimer.Start()
}
function Invoke-WizardBackTick {
    try {
        if ($null -eq $script:win -or -not $script:win.IsLoaded) { return }
        if ($null -ne (Get-Process -Name 'emulationstation' -ErrorAction SilentlyContinue)) { $script:backSeen = $true; $script:backGone = 0; return }
        if (-not $script:backSeen) { return }
        if (Test-RetroBatRunning) { $script:backGone = 0; return }
        $script:backGone++
        if ($script:backGone -lt 2) { return }
        $script:backSeen = $false; $script:backGone = 0
        # told to close itself when its downloads finish: leave it to do that
        if ($script:afterWork -eq 'close') { return }
        Show-WizardFront
        Log 'RetroBat closed: the wizard is back in front'
    } catch { Log ('back in front: ' + $_.Exception.Message) }
}
function Show-WizardFront {
    if ([string]$script:win.WindowState -eq 'Minimized') {
        # Windows' own "restore" brings a full-screen wizard back full screen
        try { [void][RBWiz.Win]::Front((New-Object System.Windows.Interop.WindowInteropHelper($script:win)).Handle) }
        catch { $script:win.WindowState = 'Normal' }
    }
    $script:win.Topmost = $true
    if (-not $script:win.IsActive) {
        # a tap of Alt is what lets Windows hand over the keyboard (as in Focus-GameWindow.ps1)
        if ($script:motionOk) { [RBMouse]::Tap(0x12) }
        [void]$script:win.Activate()
    }
    $script:win.Topmost = $false
}

# Twice a second: the banner, and whatever was waiting for the work to end.
function Start-WorkWatch {
    if ($null -eq $script:busyTimer) {
        $script:busyTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:busyTimer.Interval = [TimeSpan]::FromMilliseconds(500)
        $script:busyTimer.Add_Tick({ Update-WorkingBar })
    }
    if (-not $script:busyTimer.IsEnabled) { $script:busyTimer.Start() }
}

function Enter-Working([string]$Label) {
    $script:busyDepth++
    if ($script:busyDepth -gt 1) { return }
    $l = ([string]$Label).Trim()
    if ($l.Length -gt 0) { $l = $l.Substring(0, 1).ToUpper() + $l.Substring(1) }
    $script:busyLabel = $l
    try { if ($script:qolOk) { [RBQol]::Busy = $true; $script:busyBlockedSeen = [RBQol]::Blocked } } catch { }
    try {
        if ($null -ne $script:workingBar) {
            $script:workingText.Text = ('Working: {0}' -f $l)
            $script:workingBar.Background = (New-Brush '#FF2A2440')
            $script:workingBar.Visibility = 'Visible'
            if ($null -ne $script:workingProg) { $script:workingProg.IsIndeterminate = $true }
        }
        $script:busyNudge = 0
        try { $script:workSync.Detail = '' } catch { }
        Start-WorkWatch
    } catch { }
}

function Exit-Working {
    if ($script:busyDepth -gt 0) { $script:busyDepth-- }
    if ($script:busyDepth -gt 0) { return }
    try { if ($script:qolOk) { [RBQol]::Busy = $false } } catch { }
    try { $script:workSync.Detail = '' } catch { }
    Start-WorkWatch     # the next tick tidies the banner and does what was waiting
}

# Every quarter second while working: somebody pressed a held-back button?
# Say so for two seconds, in a brighter bar, then go back to the label.
function Update-WorkingBar {
    try {
        $work = @(Get-RunningWork)
        # Waiting for the work to end?
        if ($work.Count -eq 0 -and $script:afterWork -ne '') {
            $what = $script:afterWork; $script:afterWork = ''
            Log ("the work is done: {0}" -f $what)
            if ($what -eq 'close') {
                # Kept open only for the work, and still down in the taskbar:
                # done, so it closes. Opened back up meanwhile: it stays.
                if ([string]$script:win.WindowState -eq 'Minimized') { $script:closeNow = $true; $script:win.Close(); return }
            }
            elseif ($what -eq 'play') { $script:closeNow = $true; $script:win.Close(); Start-PlayFlow; return }
        }
        if ($null -eq $script:workingBar) { return }
        if ($work.Count -eq 0) {
            if ($null -ne $script:workingProg) { $script:workingProg.IsIndeterminate = $false }
            $script:workingBar.Visibility = 'Collapsed'
            if ($null -ne $script:busyTimer -and $script:afterWork -eq '') { $script:busyTimer.Stop() }
            return
        }
        $b = 0
        if ($script:qolOk) { $b = [RBQol]::Blocked }
        if ($b -ne $script:busyBlockedSeen) {
            $script:busyBlockedSeen = $b
            $script:busyNudge = 4
        }
        # (2026-10-31, Steven: "an actual progress bar instead of just a
        # scrolling bar") Waiting downloads are one short note, and the bar
        # fills for real whenever the work says how far along it is.
        $now = @($work | Where-Object { -not $_.Waiting })
        $waiting = @($work | Where-Object { $_.Waiting }).Count
        $parts = @($now | ForEach-Object { if ([string]$_.Detail -ne '') { '{0} - {1}' -f $_.Label, $_.Detail } else { [string]$_.Label } })
        if ($waiting -gt 0) { $parts += ('{0} more waiting to download' -f $waiting) }
        $text = ($parts -join '     |     ')
        $known = @($now | Where-Object { $null -ne $_.Percent -and [double]$_.Percent -ge 0 })
        if ($script:afterWork -eq 'play') { $text += '     (PLAY starts when this is done)' }
        elseif ($script:afterWork -eq 'close') { $text += '     (the wizard closes when this is done)' }
        if ($script:busyNudge -gt 0) {
            $script:busyNudge--
            $script:workingText.Text = ('That has to wait until this is done: ' + $text)
            $script:workingBar.Background = (New-Brush '#FF5A3A10')
        }
        else {
            $script:workingText.Text = $text
            $script:workingBar.Background = (New-Brush '#FF2A2440')
        }
        if ($null -ne $script:workingProg) {
            if ($known.Count -gt 0) {
                $avg = (($known | ForEach-Object { [double]$_.Percent }) | Measure-Object -Average).Average
                $script:workingProg.IsIndeterminate = $false
                $script:workingProg.Value = [math]::Max(0, [math]::Min(100, [double]$avg))
            }
            else { $script:workingProg.IsIndeterminate = $true }
        }
        $script:workingBar.Visibility = 'Visible'
    } catch { }
}

# Keeps the window alive until $Handle (a BeginInvoke) is done. The same
# thing a question box does while it waits for an answer: the window keeps
# drawing and answering, and this line carries on afterwards.
function Wait-Pumping($Handle) {
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(80)
    $tick = { try { if ($Handle.IsCompleted) { $frame.Continue = $false } } catch { $frame.Continue = $false } }.GetNewClosure()
    $t.Add_Tick($tick)
    $t.Start()
    try { [System.Windows.Threading.Dispatcher]::PushFrame($frame) }
    finally { $t.Stop() }
}

# Runs one script file in a second runspace and waits with the window alive.
# Returns @{ Out; Code; Err }, the same three things Invoke-Step logs.
$script:StepRunner = @'
param($Path, $Named)
$ErrorActionPreference = 'Stop'
$global:LASTEXITCODE = 0
$out = ''; $code = 0; $err = ''
try {
    $out = & $Path @Named *>&1 | Out-String
    $code = $LASTEXITCODE
}
catch { $code = 1; $err = $_.Exception.Message }
if ($null -eq $code) { $code = 0 }
[pscustomobject]@{ Out = $out; Code = $code; Err = $err }
'@

function Invoke-InBackground([string]$Code, [object[]]$ArgList) {
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    try { $iss.ExecutionPolicy = 'Bypass' } catch { }
    $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($iss)
    try { $rs.ApartmentState = 'STA' } catch { }
    $rs.Open()
    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.Runspace = $rs
    try {
        [void]$ps.AddScript($Code)
        foreach ($a in @($ArgList)) { [void]$ps.AddArgument($a) }
        $h = $ps.BeginInvoke()
        Wait-Pumping $h
        $res = @($ps.EndInvoke($h))
        if ($ps.Streams.Error.Count -gt 0) { Log ("background: " + [string]$ps.Streams.Error[0]) }
        if ($res.Count -eq 0) { return $null }
        return $res[$res.Count - 1]
    }
    finally {
        try { $ps.Dispose() } catch { }
        try { $rs.Dispose() } catch { }
    }
}

# Engine work (a function from one of the scripts\ files) with the window
# alive. $Libs are file names in scripts\, dot-sourced in that order; $Code
# is the text to run, with $args for the arguments.
function Invoke-EngineWork([string]$Label, [string[]]$Libs, [string]$Code, [object[]]$ArgList = @()) {
    $paths = @($Libs | ForEach-Object { Join-Path $ScriptsDir $_ })
    if (-not (Test-CanWorkInBackground)) {
        foreach ($p in $paths) { . $p }
        return (& ([scriptblock]::Create($Code)) @ArgList)
    }
    # $WorkSync.Detail, set by the work as it goes, shows in the banner.
    $wrap = 'param($libs, $code, $rest, $sync) $ErrorActionPreference = ''Stop''; $global:WorkSync = $sync; foreach ($l in $libs) { . $l }; & ([scriptblock]::Create($code)) @rest'
    $al = @($paths, $Code, @($ArgList), $script:workSync)
    Enter-Working $Label
    try { return (Invoke-InBackground $wrap $al) }
    finally { Exit-Working }
}

# ===========================================================================
#  TYPING WITH A CONTROLLER                                     (2026-10-11)
# ---------------------------------------------------------------------------
#  A on a text box (a name, a search, a password, a bug report) opens this
#  little keyboard. Move with the D-pad, A types the key. X deletes, Y is a
#  space, START is Done, B cancels and leaves the box as it was. Done puts
#  the text in the box and, for a one-line box, presses Enter for you, so a
#  search runs straight away.
# ---------------------------------------------------------------------------
$script:padKbWin = $null
$script:padKbTarget = $null

function Show-PadKeyboard($Target) {
    if ($null -eq $Target) { return }
    $isPw = $Target -is [System.Windows.Controls.PasswordBox]
    $script:padKbPw = $isPw
    $script:padKbText = $(if ($isPw) { [string]$Target.Password } else { [string]$Target.Text })
    $script:padKbMax = [int]$Target.MaxLength
    $script:padKbShift = $false
    $script:padKbOk = $false
    $script:padKbKeys = New-Object System.Collections.ArrayList

    $w = New-Object System.Windows.Window
    $w.Title = 'Type with the controller'; $w.SizeToContent = 'WidthAndHeight'; $w.ResizeMode = 'NoResize'
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    try { $o = [System.Windows.Window]::GetWindow($Target); if ($null -ne $o -and $o.IsVisible) { $w.Owner = $o; $w.WindowStartupLocation = 'CenterOwner' } } catch { }
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '18'

    $bd = New-Object System.Windows.Controls.Border
    $bd.Background = (New-Brush $ColPanel); $bd.Padding = '12,8'; $bd.Margin = '0,0,0,10'; $bd.CornerRadius = '4'
    $script:padKbShow = New-Text '' $ColText 20
    $script:padKbShow.MinWidth = 560; $script:padKbShow.MinHeight = 28
    $bd.Child = $script:padKbShow
    [void]$sp.Children.Add($bd)

    $rows = @('1234567890', 'qwertyuiop', 'asdfghjkl-', 'zxcvbnm.,@', "!?'_/:()&+")
    foreach ($r in $rows) {
        $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Center'
        foreach ($ch in $r.ToCharArray()) {
            $b = New-Object System.Windows.Controls.Button
            $b.Content = [string]$ch; $b.Tag = [string]$ch
            $b.Width = 50; $b.Height = 42; $b.FontSize = 17; $b.Margin = '3'
            $b.Add_Click({ param($s, $e) Add-PadKbText ([string]$s.Content) })
            [void]$row.Children.Add($b)
            if ([char]::IsLetter($ch)) { [void]$script:padKbKeys.Add($b) }
        }
        [void]$sp.Children.Add($row)
    }
    $last = New-Object System.Windows.Controls.StackPanel; $last.Orientation = 'Horizontal'; $last.HorizontalAlignment = 'Center'; $last.Margin = '0,6,0,0'
    $mk = {
        param($text, $width, $click)
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $text; $b.Width = $width; $b.Height = 42; $b.FontSize = 15; $b.Margin = '3'
        $b.Add_Click($click)
        return $b
    }
    [void]$last.Children.Add((& $mk 'Shift' 96 { Switch-PadKbShift }))
    [void]$last.Children.Add((& $mk 'Space' 230 { Add-PadKbText ' ' }))
    [void]$last.Children.Add((& $mk 'Delete' 96 { Remove-PadKbChar }))
    $done = & $mk 'Done' 96 { $script:padKbOk = $true; $script:padKbWin.Close() }
    $done.FontWeight = 'Bold'
    [void]$last.Children.Add($done)
    [void]$sp.Children.Add($last)
    $hint = New-Text 'A types   X deletes   Y space   START done   B cancel' $ColDim 13
    $hint.HorizontalAlignment = 'Center'; $hint.Margin = '0,10,0,0'
    [void]$sp.Children.Add($hint)

    $w.Content = $sp
    $script:padKbWin = $w
    $script:padKbTarget = $Target
    Update-PadKbShow
    $w.Add_ContentRendered({ try { $k = $script:padKbKeys[0]; if ($null -ne $k) { Set-PadFocus $k } } catch { } })
    [void]$w.ShowDialog()
    $script:padKbWin = $null

    if ($script:padKbOk) {
        try {
            if ($isPw) { $Target.Password = $script:padKbText }
            else {
                $Target.Text = $script:padKbText
                $Target.CaretIndex = $script:padKbText.Length
                # Done = Enter, for a one-line box, so a search runs at once.
                if (-not $Target.AcceptsReturn) {
                    $src = [System.Windows.PresentationSource]::FromVisual($Target)
                    if ($null -ne $src) {
                        $ev = New-Object System.Windows.Input.KeyEventArgs([System.Windows.Input.Keyboard]::PrimaryDevice, $src, 0, [System.Windows.Input.Key]::Return)
                        $ev.RoutedEvent = [System.Windows.Input.Keyboard]::KeyDownEvent
                        $Target.RaiseEvent($ev)
                    }
                }
            }
        } catch { Log ("pad: keyboard - " + $_.Exception.Message) }
    }
    try { if ($Target.IsVisible) { Set-PadFocus $Target } } catch { }
}

function Update-PadKbShow {
    if ($null -eq $script:padKbShow) { return }
    $t = $script:padKbText
    if ($script:padKbPw) { $t = '*' * $t.Length }
    $script:padKbShow.Text = $t + '_'
}

function Add-PadKbText([string]$Ch) {
    if ($script:padKbMax -gt 0 -and $script:padKbText.Length -ge $script:padKbMax) { return }
    if ($script:padKbShift -and $Ch.Length -eq 1 -and [char]::IsLetter($Ch[0])) { $Ch = $Ch.ToUpper() }
    $script:padKbText += $Ch
    # Shift is for ONE letter, like a phone keyboard.
    if ($script:padKbShift -and [char]::IsLetter($Ch[0])) { Switch-PadKbShift }
    Update-PadKbShow
}

function Remove-PadKbChar {
    if ($script:padKbText.Length -gt 0) { $script:padKbText = $script:padKbText.Substring(0, $script:padKbText.Length - 1) }
    Update-PadKbShow
}

function Switch-PadKbShift {
    $script:padKbShift = -not $script:padKbShift
    foreach ($b in @($script:padKbKeys)) {
        $c = [string]$b.Tag
        $b.Content = $(if ($script:padKbShift) { $c.ToUpper() } else { $c })
    }
}


# --- the main window --------------------------------------------------------

# ===========================================================================
#  THE NEW LOOK (v3, 2026-10-13): Home tiles, the side rail, Settings hub
# ===========================================================================
#  The pages are the old ones. What changed is how you get to them: Home is
#  the PLAY button and four big tiles; every other page has the rail down the
#  left. Machine, Features, Health and Help are reached from Settings.

# Which rail entry a page belongs to. (v3 polish: Friends is Social.)
$script:RailOf = @{
    play = 'home'; games = 'games'; profile = 'social'; netplay = 'online'; saves = 'saves'
    features = 'settings'; machine = 'settings'; health = 'settings'; settings = 'settings'
    help = 'help'; admin = 'admin'
}

# Where the website and the change list live. Change them here and only here.
$script:SiteUrl      = 'https://feirzen.github.io/retrobat-wizard/'
$script:ChangelogUrl = 'https://github.com/Feirzen/retrobat-wizard/blob/main/CHANGELOG.md'

function Get-RailArea {
    try {
        $i = [int]$script:tabs.SelectedIndex
        if ($i -ge 0 -and $i -lt @($script:TabOrder).Count) { return [string]$script:TabOrder[$i] }
    } catch { }
    return 'play'
}

function Show-Area([string]$Name) {
    try {
        $i = Get-TabIndex $Name
        if ($Name -ne 'play' -and $i -eq 0) { return }
        $script:tabs.SelectedIndex = $i
    } catch { Log ('new look: could not open ' + $Name + ' - ' + $_.Exception.Message) }
}

# ---------------------------------------------------------------------------
#  THE ICONS (v3 polish, 2026-10-14)
# ---------------------------------------------------------------------------
#  wizard\icon-<name>.png is a 32 x 32 still and icon-<name>-anim.png its
#  60-frame strip (docs\art\icons3.py). Steven's rules for when they move:
#    the rail       the page you are on moves all the time, the rest are still
#    Home and the   every 5 to 10 seconds one or two of them play once
#    Settings tiles
#  Each picture is registered with a BASE size - how many screen pixels one
#  art pixel should be at the normal window size (1 in the rail, 2 on a tile)
#  - and Update-PlayScale turns that into a whole number of real screen
#  pixels at every window size, so they stay sharp.
#  A missing icon file falls back to the old tab picture of the same idea,
#  and a missing strip just leaves the still. Nothing here can stop a page.
$script:artRegs   = New-Object System.Collections.ArrayList
$script:iconLoops = @{}
$script:IconFallback = @{
    'icon-chest' = 'tab-saves'; 'icon-ball' = 'tab-profiles'; 'icon-mirror' = 'tab-netplay'; 'icon-potions' = 'tab-health'
    'icon-gears' = 'tab-features'; 'icon-book' = 'tab-help'; 'icon-hearts' = 'tab-health'; 'icon-floppy' = 'tab-features'
    'icon-key' = 'tab-admin'; 'icon-controller' = ''
}

function Register-ArtScale($Image, [double]$Base) {
    if ($null -eq $Image) { return }
    [void]$script:artRegs.Add(@{ Img = $Image; Base = $Base })
}

function Add-IconArt($Image, [string]$Stem, [double]$Base, [string]$Mode = 'paused') {
    if ($null -eq $Image -or [string]::IsNullOrWhiteSpace($Stem)) { return }
    $file = Join-Path $WizardDir ($Stem + '.png')
    if (-not (Test-Path -LiteralPath $file) -and $script:IconFallback.ContainsKey($Stem) -and $script:IconFallback[$Stem] -ne '') {
        $file = Join-Path $WizardDir ($script:IconFallback[$Stem] + '.png')
    }
    $bmp = Get-PixelBitmap $file
    if ($null -eq $bmp) { return }
    $Image.Source = $bmp
    Register-ArtScale $Image $Base
    $strip = Join-Path $WizardDir ($Stem + '-anim.png')
    if (Test-Path -LiteralPath $strip) {
        $before = $script:spriteLoops.Count
        Add-SpriteLoop $Image $strip ([int]$bmp.PixelWidth) ([int]$bmp.PixelHeight) $Stem
        if ($script:spriteLoops.Count -gt $before) {
            $loop = $script:spriteLoops[$script:spriteLoops.Count - 1]
            $loop.Mode = $Mode
            $script:iconLoops[[string]$Image.GetHashCode()] = $loop
        }
    }
}

# 'always', 'paused' (back to frame 0 and stay), or 'once' (play through,
# then pause). Pictures with no strip simply ignore it.
function Set-SpriteMode($Image, [string]$Mode) {
    if ($null -eq $Image) { return }
    $loop = $script:iconLoops[[string]$Image.GetHashCode()]
    if ($null -eq $loop) { return }
    if ($Mode -eq 'once' -and [string]$loop.Mode -eq 'always') { return }
    $loop.Mode = $Mode
}

# Every few seconds, one or two tiles on the page you are looking at play
# their little moment once. Only Home and Settings have tiles.
function Start-IdleTiles {
    if ($null -ne $script:idleTimer) { return }
    $script:idleRand = New-Object System.Random
    $script:idleWait = 3
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromSeconds(1)
    $t.Add_Tick({
        try {
            $script:idleWait = [int]$script:idleWait - 1
            if ($script:idleWait -gt 0) { return }
            $script:idleWait = $script:idleRand.Next(2, 6)   # twice as lively (Steven, 2026-10-14)
            $area = Get-RailArea
            $pool = $null
            if ($area -eq 'play') { $pool = $script:homeIcons } elseif ($area -eq 'settings') { $pool = $script:hubIcons }
            if ($null -eq $pool -or @($pool).Count -eq 0) { return }
            $n = 1; if ($script:idleRand.Next(0, 3) -eq 0) { $n = 2 }
            $picked = @{}
            for ($k = 0; $k -lt $n; $k++) {
                $ix = $script:idleRand.Next(0, @($pool).Count)
                if ($picked.ContainsKey($ix)) { continue }
                $picked[$ix] = $true
                Set-SpriteMode $pool[$ix] 'once'
            }
        } catch { }
    })
    $t.Start()
    $script:idleTimer = $t
    if ($null -ne $script:win) { $script:win.Add_Closed({ try { $script:idleTimer.Stop() } catch { } }) }
}

function Update-Rail {
    if ($null -eq $script:railButtons) { return }
    try {
        $page = Get-RailArea
        $on = 'home'; if ($script:RailOf.ContainsKey($page)) { $on = $script:RailOf[$page] }
        if ($null -ne $script:rail) {
            if ($page -eq 'play') { $script:rail.Visibility = 'Collapsed' } else { $script:rail.Visibility = 'Visible' }
        }
        foreach ($k in @($script:railButtons.Keys)) {
            $b = $script:railButtons[$k]
            $img = $script:railIcons[$k]
            if ($k -eq $on) {
                $b.Background  = (New-Brush '#FF2E2C3A')
                $b.BorderBrush = (New-Brush '#FFE5B83B')
                $b.Foreground  = (New-Brush '#FFFFFFFF')
                $b.FontWeight  = 'Bold'
                if ($page -ne 'play') { Set-SpriteMode $img 'always' } else { Set-SpriteMode $img 'paused' }
            } else {
                $b.Background  = [System.Windows.Media.Brushes]::Transparent
                $b.BorderBrush = [System.Windows.Media.Brushes]::Transparent
                $b.Foreground  = (New-Brush '#FFC4C4CE')
                $b.FontWeight  = 'Normal'
                Set-SpriteMode $img 'paused'
            }
        }
        if ($script:railButtons.ContainsKey('admin')) {
            if ($null -ne $script:adminTab) { $script:railButtons['admin'].Visibility = 'Visible' }
            else { $script:railButtons['admin'].Visibility = 'Collapsed' }
        }
    } catch { Log ('new look: rail - ' + $_.Exception.Message) }
}

# Choose first, THEN reload (Steven, 2026-10-14): the Theme button opens three
# choices, and only picking one closes and reopens the window in it.
function Switch-WizardAccent([string]$Name) {
    try {
        if ($Name -eq (Get-WizAccent)) { if ($null -ne $script:themePick) { $script:themePick.Visibility = 'Collapsed' }; return }
        Set-WizAccent $Name
        Log ('new look: accent -> ' + $Name + ', reopening')
        $me = $PSCommandPath; if ([string]::IsNullOrWhiteSpace($me)) { $me = Join-Path $WizardDir 'SetupWizard.ps1' }
        $area = Get-RailArea
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $cmd = "Start-Sleep -Milliseconds 700; & '" + $me.Replace("'", "''") + "' -Tab " + $area
        Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', $cmd) -WindowStyle Hidden
        $script:win.Close()
    } catch { Log ('new look: accent switch failed - ' + $_.Exception.Message) }
}

# Closes this window and opens a fresh one on the same page, the way the
# theme choice does (used when new code has arrived, like the admin tools).
function Restart-WizardWindow([string]$Area = '') {
    try {
        if ($Area -eq '') { $Area = Get-RailArea }
        $me = $PSCommandPath; if ([string]::IsNullOrWhiteSpace($me)) { $me = Join-Path $WizardDir 'SetupWizard.ps1' }
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $cmd = "Start-Sleep -Milliseconds 700; & '" + $me.Replace("'", "''") + "' -Tab " + $Area
        Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', $cmd) -WindowStyle Hidden
        Log ('reopening the wizard on ' + $Area)
        $script:win.Close()
    } catch { Log ('could not reopen the wizard - ' + $_.Exception.Message) }
}

# (2026-11-27) marks what is picked so far: (picked) on the mode, a ring on the colour
function Update-ThemePickMarks {
    try {
        foreach ($pb in @($script:modeButtons)) {
            $t = [string]$pb.Uid
            if ([string]$pb.Tag -eq (Get-WizThemeMode)) { $t += '   (now)' }
            if ([string]$pb.Tag -eq $script:pendTheme) { $pb.FontWeight = 'Bold'; $pb.BorderThickness = '2'; $pb.BorderBrush = (New-Brush $ColText) } else { $pb.FontWeight = 'Normal'; $pb.BorderThickness = '1'; $pb.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty) }
            $pb.Content = $t
        }
        foreach ($ab in @($script:accButtons)) {
            if ([string]$ab.Tag -eq $script:pendAcc) { $ab.BorderThickness = '2'; $ab.BorderBrush = (New-Brush $ColText) } else { $ab.BorderThickness = '1'; $ab.ClearValue([System.Windows.Controls.Control]::BorderBrushProperty) }
        }
        $apb = $script:win.FindName('ThemeApply')
        if ($null -ne $apb) {
            $same = ($script:pendTheme -eq (Get-WizThemeMode)) -and ($script:pendAcc -eq (Get-WizAccent))
            $apb.Content = $(if ($same) { 'Close' } else { 'Apply (reopens the wizard)' })
        }
    } catch { Log ('theme pick marks: ' + $_.Exception.Message) }
}
function Apply-ThemePick {
    try {
        $same = ($script:pendTheme -eq (Get-WizThemeMode)) -and ($script:pendAcc -eq (Get-WizAccent))
        if ($same) { if ($null -ne $script:themePick) { $script:themePick.Visibility = 'Collapsed' }; return }
        if ($script:pendAcc -ne (Get-WizAccent)) { Set-WizAccent $script:pendAcc }
        if ($script:pendTheme -ne (Get-WizThemeMode)) { Set-WizThemeMode $script:pendTheme }
        Log ('new look: theme -> ' + $script:pendTheme + ', accent -> ' + $script:pendAcc + ', reopening')
        $me = $PSCommandPath; if ([string]::IsNullOrWhiteSpace($me)) { $me = Join-Path $WizardDir 'SetupWizard.ps1' }
        $area = Get-RailArea
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $cmd = "Start-Sleep -Milliseconds 700; & '" + $me.Replace("'", "''") + "' -Tab " + $area
        Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', $cmd) -WindowStyle Hidden
        $script:win.Close()
    } catch { Log ('new look: apply failed - ' + $_.Exception.Message) }
}
function Switch-WizardTheme([string]$Mode = '') {
    try {
        if (@('system', 'light', 'dark') -notcontains $Mode) { return }
        if ($Mode -eq (Get-WizThemeMode)) { if ($null -ne $script:themePick) { $script:themePick.Visibility = 'Collapsed' }; return }
        Set-WizThemeMode $Mode
        Log ('new look: theme -> ' + $Mode + ', reopening')
        $me = $PSCommandPath; if ([string]::IsNullOrWhiteSpace($me)) { $me = Join-Path $WizardDir 'SetupWizard.ps1' }
        $area = Get-RailArea
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $cmd = "Start-Sleep -Milliseconds 700; & '" + $me.Replace("'", "''") + "' -Tab " + $area
        Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', $cmd) -WindowStyle Hidden
        $script:win.Close()
    } catch { Log ('new look: theme switch failed - ' + $_.Exception.Message) }
}

# Windows' own controller list - the same as the controller picture on Home.
# ---------------------------------------------------------------------------
#  THE CONTROLLERS WINDOW                                       (2026-10-17)
# ---------------------------------------------------------------------------
#  Steven: "a custom window for controllers - matches what Windows shows, but
#  easier to read and is in the wizard. Ping controllers, tell what
#  controller Windows assigned to what, and explain how RetroBat uses them."
#  Every connected pad, its name, Windows' player light for Xbox-style pads,
#  what it is pressing right now, and a Buzz button to find which one is
#  which. Windows' own list is one button away. Read through RetroBat's own
#  SDL2 (scripts\PadInput.ps1), like the rest of the wizard's pad support.
function Open-WindowsControllerList {
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\control.exe') -ArgumentList 'joy.cpl' }
    catch { Log ("controllers: could not open joy.cpl - {0}" -f $_.Exception.Message) }
}
function Open-ControllerList {
    $ready = $false
    try {
        if (-not ([System.Management.Automation.PSTypeName]'RBPad').Type) { . (Join-Path $ScriptsDir 'PadInput.ps1') }
        $ready = [RBPad]::IsReady
        if (-not $ready) { $ready = [RBPad]::Init((Join-Path $Root 'emulationstation\SDL2.dll')) }
    } catch { $ready = $false }
    if (-not $ready) { Log 'controllers: SDL not available, Windows'' list instead'; Open-WindowsControllerList; return }
    $w = New-Object System.Windows.Window
    $w.Title = $WizardName + '  -  Controllers'; $w.Width = 640; $w.SizeToContent = 'Height'; $w.MaxHeight = 760
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $outer = New-Object System.Windows.Controls.StackPanel; $outer.Margin = '22'
    [void]$outer.Children.Add((New-Text 'Controllers' $ColText 20 $true))
    $sub = New-Text 'Press any button on a controller and its row lights up. Buzz makes one shake, so you can tell which is which.' $ColDim 13
    $sub.Margin = '0,4,0,12'
    [void]$outer.Children.Add($sub)
    $script:ctlList = New-Object System.Windows.Controls.StackPanel
    [void]$outer.Children.Add($script:ctlList)
    $exp = New-Object System.Windows.Controls.Expander; $exp.Margin = '0,14,0,0'; $exp.Foreground = (New-Brush $ColText); $exp.FontSize = 14
    $exp.Header = 'How games use them'
    $how = New-Object System.Windows.Controls.StackPanel; $how.Margin = '0,6,0,0'
    foreach ($t in @(
        'Player 1, 2, 3... In RetroBat, the order is set in its menu: START, CONTROLLER SETTINGS, then pick a controller for each player. Unless you change it, the first one connected is player 1.',
        'The number next to an Xbox-style controller is the player light Windows gave it (the lit quarter on the pad). It usually matches RetroBat''s order, but RetroBat''s menu is the one that counts.',
        'Wii games with real Wii Remotes ignore all of this: the remotes pair to Dolphin through the Wii sensor bar or DolphinBar, in the order they are switched on.',
        'PC and Steam games read controllers themselves, usually the first one connected.',
        'A controller missing here is not plugged in, asleep, or not seen by Windows. Try another USB port, or press its home button to wake it.')) {
        $tt = New-Text ([string][char]0x2022 + '  ' + $t) $ColDim 13; $tt.Margin = '0,4,0,0'
        [void]$how.Children.Add($tt)
    }
    $exp.Content = $how
    [void]$outer.Children.Add($exp)
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,16,0,0'
    $kb = New-Object System.Windows.Controls.Button; $kb.Content = 'Keyboard game buttons'; $kb.Padding = '14,6'; $kb.FontSize = 13; $kb.Margin = '0,0,8,0'
    $kb.ToolTip = 'Which key each button presses in Flash, browser and PC games'
    $kb.Add_Click({ Show-KeyLayoutPicker })
    [void]$row.Children.Add($kb)
    $wb = New-Object System.Windows.Controls.Button; $wb.Content = 'Windows'' own list'; $wb.Padding = '14,6'; $wb.FontSize = 13
    $wb.Add_Click({ Open-WindowsControllerList })
    $cb = New-Object System.Windows.Controls.Button; $cb.Content = 'Close'; $cb.Padding = '14,6'; $cb.FontSize = 13; $cb.Margin = '8,0,0,0'
    $script:ctlWin = $w
    $cb.Add_Click({ $script:ctlWin.Close() })
    [void]$row.Children.Add($wb); [void]$row.Children.Add($cb)
    [void]$outer.Children.Add($row)
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'; $sv.Content = $outer
    $w.Content = $sv
    $script:ctlRows = @{}; $script:ctlSig = ''
    Update-ControllerRows
    $script:ctlTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ctlTimer.Interval = [TimeSpan]::FromMilliseconds(120)
    $script:ctlTimer.Add_Tick({ Update-ControllerRows })
    $script:ctlTimer.Start()
    $w.Add_Closed({ try { $script:ctlTimer.Stop() } catch { } })
    [void]$w.ShowDialog()
}

# What the pressed bits say, in words.
function Get-PadWords([int]$Bits) {
    $names = @('A', 'B', 'X', 'Y', 'Back', 'Guide', 'Start', 'Left stick in', 'Right stick in', 'LB', 'RB', 'Up', 'Down', 'Left', 'Right')
    $o = @()
    for ($i = 0; $i -le 14; $i++) { if ($Bits -band (1 -shl $i)) { $o += $names[$i] } }
    if ($Bits -band (15 -shl 16)) { $o += 'left stick' }
    if ($Bits -band (3 -shl 20)) { $o += 'right stick' }
    if ($Bits -band (1 -shl 22)) { $o += 'LT' }
    if ($Bits -band (1 -shl 23)) { $o += 'RT' }
    return ($o -join ', ')
}

function Update-ControllerRows {
    try {
        [void][RBPad]::Poll()
        $list = @(@([RBPad]::List()) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        # (3.2) never '' : with nothing plugged in the list used to match the
        # starting value and the "No controllers" line was never drawn
        $sig = 'pads:' + ($list -join ';')
        if ($sig -ne $script:ctlSig) {
            $script:ctlSig = $sig; $script:ctlRows = @{}
            $script:ctlList.Children.Clear()
            if ($list.Count -eq 0) { [void]$script:ctlList.Children.Add((New-Text 'No controller connected. Plug one in or switch it on, and it shows up here by itself.' $ColAway 15)) }
            $n = 0
            foreach ($ln in $list) {
                $n++
                $pp = $ln.Split('|'); $id = [int]$pp[0]; $slot = [int]$pp[1]; $name = $pp[2]
                $bd = New-Object System.Windows.Controls.Border; $bd.Background = (New-Brush $ColPanel); $bd.CornerRadius = '6'; $bd.Padding = '14,10'; $bd.Margin = '0,0,0,8'
                $bd.BorderThickness = '2'; $bd.BorderBrush = (New-Brush $ColPanel)
                $dp = New-Object System.Windows.Controls.DockPanel
                $buzz = New-Object System.Windows.Controls.Button; $buzz.Content = 'Buzz'; $buzz.Padding = '12,4'; $buzz.FontSize = 13; $buzz.Tag = $id; $buzz.VerticalAlignment = 'Center'
                $buzz.Add_Click({ param($s2, $e2) if (-not [RBPad]::Rumble([int]$s2.Tag, 600)) { $s2.Content = 'No buzz on this one' } })
                [System.Windows.Controls.DockPanel]::SetDock($buzz, 'Right'); [void]$dp.Children.Add($buzz)
                $ic = New-Object System.Windows.Controls.Image; $ic.Margin = '0,0,14,0'; $ic.VerticalAlignment = 'Center'
                $pic = 'pad'
                if ($name -match '(?i)xbox|x-box|xinput') { $pic = $(if ($name -match '(?i)series') { 'xboxseries' } else { 'xboxone' }) }
                elseif ($name -match '(?i)dualsense|ps5') { $pic = 'ps5' }
                elseif ($name -match '(?i)ps4|dualshock|playstation|ps3') { $pic = 'playstation' }
                $bmp = Get-PixelBitmap (Join-Path $WizardDir ('profile-' + $pic + '.png'))
                if ($null -ne $bmp) { Set-FitPicture $ic $bmp 64 44; [System.Windows.Controls.DockPanel]::SetDock($ic, 'Left'); [void]$dp.Children.Add($ic) }
                $info = New-Object System.Windows.Controls.StackPanel; $info.VerticalAlignment = 'Center'
                $head = ('{0}. {1}' -f $n, $name)
                [void]$info.Children.Add((New-Text $head $ColText 15 $true))
                $slotTxt = $(if ($slot -ge 0) { ('Windows player light: {0}' -f ($slot + 1)) } else { 'Windows gives this one no player light' })
                [void]$info.Children.Add((New-Text $slotTxt $ColDim 12))
                $live = New-Text 'Not pressing anything' $ColDim 12
                [void]$info.Children.Add($live)
                [void]$dp.Children.Add($info)
                $bd.Child = $dp
                [void]$script:ctlList.Children.Add($bd)
                $script:ctlRows[$id] = @{ Border = $bd; Live = $live }
            }
        }
        foreach ($id in @($script:ctlRows.Keys)) {
            $b = [RBPad]::PadState([int]$id)
            $r = $script:ctlRows[$id]
            if ($b -ne 0) { $r.Live.Text = 'Pressing: ' + (Get-PadWords $b); $r.Border.BorderBrush = (New-Brush '#FFE5B83B') }
            else { $r.Live.Text = 'Not pressing anything'; $r.Border.BorderBrush = (New-Brush $ColPanel) }
        }
    } catch { }
}

# The bottom ribbon. Fed by Render-Status (health, machine) and Show-UpdateState
# (alerts); the profile chip reads the social profile itself.
function Update-FootChips($s) {
    try {
        if ($null -ne $s) {
            $ov = ([string]$s.overall).ToLower()
            $txt = 'All healthy'; $col = '#FF2FA84F'
            if ($ov -eq 'warn') { $txt = 'Needs a look'; $col = '#FFE5B83B' }
            elseif ($ov -eq 'bad') { $txt = 'Problem found'; $col = '#FFE0524D' }
            elseif ($ov -ne 'ok') { $txt = 'Not checked yet'; $col = '#FF777777' }
            $script:footHealthText.Text = $txt
            $script:footHealthDot.Fill = (New-Brush $col)
            $m = [string]$s.machine
            if ($s.tier) { $m += '  -  ' + (Get-Culture).TextInfo.ToTitleCase(([string]$s.tier).ToLower()) }
            $script:footMachineText.Text = $m
        }
        $vt = 'v' + $WizardVersion
        if ($script:updateOk) { try { if ((Get-UpdInstalled $Ws).Channel -eq 'dev') { $vt += '  (Dev)' } } catch { } }
        $script:footVersionText.Text = $vt
        $who = ''
        if ($script:socialOk) {
            try { $p = Read-SocialProfile $Ws; if ($null -ne $p -and -not $p.Guest) { $who = [string]$p.Username } } catch { }
        }
        if ($who -ne '') { $script:footWhoText.Text = 'Playing as ' + $who; $script:footWho.Visibility = 'Visible' }
        else { $script:footWho.Visibility = 'Collapsed' }
    } catch { Log ('footer: ' + $_.Exception.Message) }
}

function Set-FootAlert([string]$Text, [string]$Area = 'help') {
    try {
        if ($null -eq $script:footAlert) { return }
        if ([string]::IsNullOrWhiteSpace($Text)) { $script:footAlert.Visibility = 'Collapsed'; return }
        $script:footAlertText.Text = $Text
        $script:footAlert.Tag = $Area
        $script:footAlert.Visibility = 'Visible'
    } catch { }
}

# ---------------------------------------------------------------------------
#  OUR OWN TITLE BAR                                            (2026-10-17)
# ---------------------------------------------------------------------------
#  Steven: "replace the normal window banner across the top with my own
#  minimize, full / small screen, and X buttons". Windows' WindowChrome keeps
#  everything Windows does for a window (dragging, double-click to fill the
#  screen, snapping to a side, resizing from the edges) and lets the wizard
#  draw the bar itself. Anything going wrong leaves the normal Windows bar.
#  Not used when the wizard was opened from a controller (that is full
#  screen with no bar at all).
function Initialize-TitleBar {
    try {
        $root = $script:win.Content
        if ($null -eq $root) { return }
        $barH = 34
        $shell = New-Object System.Windows.Controls.DockPanel
        $script:win.Content = $null
        $bar = New-Object System.Windows.Controls.Border
        # 2026-10-25 (Steven): "almost invisible" - no band of its own, just
        # the window's own background, and gold buttons that glow.
        $bar.Height = $barH; $bar.Background = $(if ($null -ne $script:win.Background) { $script:win.Background } else { New-Brush $ColBg }); $bar.BorderThickness = '0'
        [System.Windows.Controls.DockPanel]::SetDock($bar, 'Top')
        $dp = New-Object System.Windows.Controls.DockPanel
        $btns = New-Object System.Windows.Controls.StackPanel; $btns.Orientation = 'Horizontal'
        # 3.2 (Steven): the buttons belong on the right. Being the panel's only
        # child it filled the bar and sat left, whatever its dock said.
        $btns.HorizontalAlignment = 'Right'
        [System.Windows.Controls.DockPanel]::SetDock($btns, 'Right')
        $script:tbMax = $null
        # Windows' own button shapes (the Segoe MDL2 Assets font every
        # Windows 10 and 11 PC has), in the accent gold. Hover: a soft gold
        # glow, red for the X.
        $gold = Convert-ThemeHex '#FFE8B84A'
        $glyphFont = New-Object System.Windows.Media.FontFamily('Segoe MDL2 Assets')
        # (2026-11-30) messages waiting: a bell with a count, only when there are some
        try {
            $bell = New-Object System.Windows.Controls.Button
            $bsp = New-Object System.Windows.Controls.StackPanel; $bsp.Orientation = 'Horizontal'
            $bg0 = New-Object System.Windows.Controls.TextBlock; $bg0.Text = [string][char]0xE7ED; $bg0.FontFamily = $glyphFont; $bg0.FontSize = 13; $bg0.VerticalAlignment = 'Center'
            $bc0 = New-Object System.Windows.Controls.Border; $bc0.Background = (New-Brush '#FFE0524D'); $bc0.CornerRadius = '7'; $bc0.Padding = '5,0'; $bc0.Margin = '3,0,0,0'; $bc0.VerticalAlignment = 'Center'
            $bct = New-Object System.Windows.Controls.TextBlock; $bct.FontSize = 10; $bct.FontWeight = 'Bold'; $bct.Foreground = [System.Windows.Media.Brushes]::White; $bc0.Child = $bct
            [void]$bsp.Children.Add($bg0); [void]$bsp.Children.Add($bc0)
            $bell.Content = $bsp; $bell.Height = $barH; $bell.Padding = '10,0'; $bell.BorderThickness = '0'; $bell.Uid = 'busy-ok'; $bell.Focusable = $false
            $bell.Background = [System.Windows.Media.Brushes]::Transparent; $bell.Foreground = (New-Brush $gold); $bell.Visibility = 'Collapsed'; $bell.Cursor = 'Hand'
            [System.Windows.Shell.WindowChrome]::SetIsHitTestVisibleInChrome($bell, $true)
            $bell.Add_Click({ [void](Show-MessagesWindow $false) })
            [void]$btns.Children.Add($bell)
            $script:tbBell = $bell; $script:tbBellCount = $bct
        } catch { Log ('title bar: bell - ' + $_.Exception.Message) }
        foreach ($b0 in @(@('min', [string][char]0xE921, 'Minimise'), @('max', [string][char]0xE922, 'Full screen / window'), @('close', [string][char]0xE8BB, 'Close'))) {
            $b = New-Object System.Windows.Controls.Button
            $b.Content = $b0[1]; $b.Tag = $b0[0]; $b.ToolTip = $b0[2]; $b.Uid = 'busy-ok'
            $b.Width = 46; $b.Height = $barH; $b.FontSize = 11; $b.FontFamily = $glyphFont; $b.BorderThickness = '0'; $b.Padding = '0'
            # the X is red all the time, with a red glow (3.2, Steven)
            $b.Background = [System.Windows.Media.Brushes]::Transparent; $b.Foreground = (New-Brush $(if ($b0[0] -eq 'close') { '#FFE0524D' } else { $gold })); $b.Focusable = $false
            $glow = $(if ($b0[0] -eq 'close') { '#FFFF4A3D' } else { $gold })
            $tint = $(if ($b0[0] -eq 'close') { '#33FF4A3D' } else { '#26' + $gold.Substring(3) })
            $fg = $(if ($b0[0] -eq 'close') { '#FFFF6B5E' } else { $gold })
            $b.Template = [System.Windows.Markup.XamlReader]::Parse('<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Button"><Border x:Name="Bd" Background="{TemplateBinding Background}"><ContentPresenter x:Name="Cp" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="' + $tint + '"/><Setter Property="Foreground" Value="' + $fg + '"/><Setter TargetName="Cp" Property="Effect"><Setter.Value><DropShadowEffect Color="' + $glow + '" BlurRadius="10" ShadowDepth="0" Opacity="0.95"/></Setter.Value></Setter></Trigger></ControlTemplate.Triggers></ControlTemplate>')
            [System.Windows.Shell.WindowChrome]::SetIsHitTestVisibleInChrome($b, $true)
            $b.Add_Click({ param($s2, $e2)
                switch ([string]$s2.Tag) {
                    'min'   { $script:win.WindowState = 'Minimized' }
                    'max'   { $script:win.WindowState = $(if ($script:win.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) }
                    'close' { $script:win.Close() }
                }
            })
            if ($b0[0] -eq 'max') { $script:tbMax = $b }
            [void]$btns.Children.Add($b)
        }
        [void]$dp.Children.Add($btns)
        $script:tbTitle = $null   # no title text: the window says who it is
        $bar.Child = $dp
        [void]$shell.Children.Add($bar)
        [void]$shell.Children.Add($root)
        $script:win.Content = $shell
        $script:tbShell = $shell
        $ch = New-Object System.Windows.Shell.WindowChrome
        $ch.CaptionHeight = $barH; $ch.ResizeBorderThickness = New-Object System.Windows.Thickness(6)
        $ch.GlassFrameThickness = New-Object System.Windows.Thickness(0); $ch.CornerRadius = New-Object System.Windows.CornerRadius(0)
        $ch.UseAeroCaptionButtons = $false
        [System.Windows.Shell.WindowChrome]::SetWindowChrome($script:win, $ch)
        # Filling the screen, Windows lets a window hang a few pixels past
        # every edge; this pulls the inside back in, and swaps the button.
        $script:win.Add_StateChanged({
            try {
                if ($script:win.WindowState -eq 'Maximized') { $script:tbShell.Margin = New-Object System.Windows.Thickness(7); $script:tbMax.Content = [string][char]0xE923 }
                else { $script:tbShell.Margin = New-Object System.Windows.Thickness(0); $script:tbMax.Content = [string][char]0xE922 }
            } catch { }
        })
        Log 'title bar: our own'
    }
    catch {
        Log ('title bar: kept Windows'' own - ' + $_.Exception.Message)
        try {
            if ($null -ne $root -and $null -ne $root.Parent -and $root.Parent -ne $script:win) { $root.Parent.Children.Remove($root) }
            if ($null -eq $script:win.Content -and $null -ne $root) { $script:win.Content = $root }
        } catch { }
    }
}

function Initialize-NewLook {
    try {
        $script:rail = $script:win.FindName('Rail')
        $script:railButtons = @{}
        $script:railIcons = @{}
        $script:homeIcons = New-Object System.Collections.ArrayList
        $script:hubIcons  = New-Object System.Collections.ArrayList
        # name -> rail key ('' = not on the rail), page, icon base size, which idle pool
        $map = [ordered]@{
            RailHome = @('home', 'play', 1, ''); RailGames = @('games', 'games', 1, ''); RailSocial = @('social', 'profile', 1, '')
            RailOnline = @('online', 'netplay', 1, ''); RailSaves = @('saves', 'saves', 1, ''); RailSettings = @('settings', 'settings', 1, '')
            RailHelp = @('help', 'help', 1, ''); RailAdmin = @('admin', 'admin', 1, ''); RailControllers = @('', '', 1, '')
            TileGames = @('', 'games', 2, 'home'); TileSocial = @('', 'profile', 2, 'home'); TileSaves = @('', 'saves', 2, 'home'); TileOnline = @('', 'netplay', 2, 'home')
            HomeGear = @('', 'settings', 1, '')
            HubMachine = @('', 'machine', 2, 'hub'); HubFeatures = @('', 'features', 2, 'hub'); HubHealth = @('', 'health', 2, 'hub'); HubHelp = @('', 'help', 2, 'hub')
        }
        foreach ($name in $map.Keys) {
            $b = $script:win.FindName($name)
            if ($null -eq $b) { continue }
            $m = $map[$name]
            $b.Uid = 'busy-ok'     # moving around is fine while something works (2026-10-25)
            if ($name -eq 'RailControllers') { $b.Add_Click({ Open-ControllerList }) }
            else {
                $b.Tag = $m[1]
                $b.Add_Click({ param($s, $e) Show-Area ([string]$s.Tag) })
            }
            $img = $script:win.FindName($name + 'Icon')
            if ($null -ne $img) {
                # The original potions (page-health) are drawn bigger than the
                # 32 pixel icons, so they sit at half the tile scale.
                $base = [double]$m[2]
                if (([string]$img.Tag).StartsWith('page-')) { $base = [math]::Max(1.0, $base / 2) }
                Add-IconArt $img ([string]$img.Tag) $base 'paused'
                if ($m[3] -eq 'home') { [void]$script:homeIcons.Add($img) }
                if ($m[3] -eq 'hub')  { [void]$script:hubIcons.Add($img) }
            }
            if ($m[0] -ne '') { $script:railButtons[$m[0]] = $b; $script:railIcons[$m[0]] = $img }
            # 3.2 (Steven): the cursor over a tile or tab keeps its picture
            # moving; leaving lets it finish its loop and rest.
            if ($null -ne $img) {
                $b.Add_MouseEnter({ param($s2, $e2) try { $i2 = $script:win.FindName([string]$s2.Name + 'Icon'); $lp = $script:iconLoops[[string]$i2.GetHashCode()]; if ($null -ne $lp) { $lp.Mode = 'always' } } catch { } })
                $b.Add_MouseLeave({ param($s2, $e2) try { $i2 = $script:win.FindName([string]$s2.Name + 'Icon'); $lp = $script:iconLoops[[string]$i2.GetHashCode()]; $on = $false; try { $pg = Get-RailArea; $on = ($pg -ne 'play' -and $script:RailOf.ContainsKey($pg) -and $script:railButtons[$script:RailOf[$pg]] -eq $s2) } catch { }; if ($null -ne $lp -and -not $on) { $lp.Mode = 'once' } } catch { } })
            }
        }
        # "< Settings" on the settings pages
        foreach ($bn in @('BackMachine', 'BackFeatures', 'BackHealth')) {
            $bb = $script:win.FindName($bn)
            if ($null -ne $bb) { $bb.Uid = 'busy-ok'; $bb.Add_Click({ Show-Area 'settings' }) }
        }
        # the theme: pick, then it reloads
        $script:themePick = $script:win.FindName('ThemePick')
        $tb = $script:win.FindName('RailTheme')
        $tt = $script:win.FindName('RailThemeText')
        if ($null -ne $tt) {
            switch (Get-WizThemeMode) {
                'light' { $tt.Text = 'Theme: Light' }
                'dark'  { $tt.Text = 'Theme: Dark' }
                default { $tt.Text = 'Theme: Auto' }
            }
        }
        if ($null -ne $tb -and $null -ne $script:themePick) {
            $tb.Add_Click({ $script:themePick.Visibility = $(if ($script:themePick.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }) })
        }
        # (2026-11-27) Pick the mode and the colour, nothing reloads until Apply. Twelve colours now.
        $script:pendTheme = Get-WizThemeMode
        $script:pendAcc = $(if (Get-Command Get-WizAccent -ErrorAction SilentlyContinue) { Get-WizAccent } else { 'gold' })
        $script:accButtons = @(); $script:modeButtons = @()
        $ap = $script:win.FindName('AccentPick')
        if ($null -ne $ap -and (Get-Command Get-WizAccent -ErrorAction SilentlyContinue)) {
            foreach ($an in @(@('gold', '#FFE4B83F', 'Gold'), @('orange', '#FFE4813F', 'Orange'), @('red', '#FFE44A3F', 'Red'), @('rose', '#FFE43F86', 'Rose'), @('pink', '#FFE43FBD', 'Pink'), @('violet', '#FF8C3FE4', 'Violet'), @('indigo', '#FF3F3FE4', 'Indigo'), @('blue', '#FF3F8CE4', 'Blue'), @('sky', '#FF3FB8E4', 'Sky'), @('teal', '#FF3FE4D9', 'Teal'), @('mint', '#FF3FE4A2', 'Mint'), @('green', '#FF3FE455', 'Green'))) {
                $ab = New-Object System.Windows.Controls.Button
                $ab.Width = 30; $ab.Height = 24; $ab.Margin = '0,3,6,0'; $ab.ToolTip = $an[2]; $ab.Tag = $an[0]
                $sw = New-Object System.Windows.Controls.Border
                $sw.Width = 18; $sw.Height = 12; $sw.CornerRadius = '2'
                $sw.Background = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($an[1])   # the real colour, not themed
                $ab.Content = $sw
                $ab.Add_Click({ param($s2, $e2) $script:pendAcc = [string]$s2.Tag; Update-ThemePickMarks })
                [void]$ap.Children.Add($ab); $script:accButtons += $ab
            }
        }
        foreach ($pair in @(@('ThemeAuto', 'system'), @('ThemeLight', 'light'), @('ThemeDark', 'dark'))) {
            $pb = $script:win.FindName($pair[0])
            if ($null -eq $pb) { continue }
            $pb.Tag = $pair[1]; $pb.Uid = [string]$pb.Content
            $pb.Add_Click({ param($s, $e) $script:pendTheme = [string]$s.Tag; Update-ThemePickMarks })
            $script:modeButtons += $pb
        }
        $apb = $script:win.FindName('ThemeApply')
        if ($null -ne $apb) { $apb.Add_Click({ Apply-ThemePick }) }
        Update-ThemePickMarks
        # one feedback link on Home
        $fl = $script:win.FindName('FeedbackLink')
        if ($null -ne $fl) { $fl.Add_Click({ if ($script:bugOk) { Show-BugDialog 'bug' } }) }
        # the bottom ribbon
        $script:footHealth     = $script:win.FindName('FootHealth')
        $script:footHealthDot  = $script:win.FindName('FootHealthDot')
        $script:footHealthText = $script:win.FindName('FootHealthText')
        $script:footWho        = $script:win.FindName('FootWho')
        $script:footWhoText    = $script:win.FindName('FootWhoText')
        $script:footMachine    = $script:win.FindName('FootMachine')
        $script:footMachineText = $script:win.FindName('FootMachineText')
        $script:footVersion    = $script:win.FindName('FootVersion')
        $script:footVersionText = $script:win.FindName('FootVersionText')
        # 3.2: the controller list lives as a small chip here, not on the side tabs
        $fp = $script:win.FindName('FootPad')
        if ($null -ne $fp) {
            $fp.Uid = 'busy-ok'
            $fp.Add_Click({ Open-ControllerList })
            $fpi = $script:win.FindName('FootPadIcon')
            $fpb = Get-PixelBitmap (Join-Path $WizardDir 'icon-controller.png')
            if ($null -ne $fpi -and $null -ne $fpb) { $fpi.Source = $fpb }
        }
        $script:footAlert      = $script:win.FindName('FootAlert')
        $script:footAlertText  = $script:win.FindName('FootAlertText')
        foreach ($pair in @(@($script:footHealth, 'health'), @($script:footWho, 'profile'), @($script:footMachine, 'machine'), @($script:footVersion, 'help'))) {
            if ($null -eq $pair[0]) { continue }
            $pair[0].Tag = $pair[1]
            $pair[0].Add_Click({ param($s, $e) Show-Area ([string]$s.Tag) })
        }
        if ($null -ne $script:footAlert) { $script:footAlert.Add_Click({ param($s, $e) Show-Area ([string]$s.Tag) }) }
        Update-FootChips $null
        $script:tabs.Add_SelectionChanged({
            param($s, $e)
            if ($e.OriginalSource -ne $script:tabs) { return }
            Update-Rail
            if ($null -ne $script:themePick) { $script:themePick.Visibility = 'Collapsed' }
            # Admin checks for new reports by itself when opened (Steven,
            # 2026-10-14), at most once a minute.
            if ((Get-RailArea) -eq 'admin') {
                $due = ($null -eq $script:adminAutoAt) -or (((Get-Date) - $script:adminAutoAt).TotalSeconds -gt 60)
                if ($due) {
                    $script:adminAutoAt = Get-Date
                    [void]$script:win.Dispatcher.BeginInvoke([action]{ try { Invoke-AdminRefresh } catch { } }, [System.Windows.Threading.DispatcherPriority]::Background)
                }
            }
        })
        Update-Rail
        Start-IdleTiles
        Log ('new look: ready, ' + $script:WizTheme + ' mode')
    } catch { Log ('new look: could not set up - ' + $_.Exception.Message) }
}

function Show-MainWindow($status, [string]$startTab = 'play') {
    $script:closeNow = $false; $script:afterWork = ''   # a fresh window asks before closing again

    if ($null -eq $status) { $status = Invoke-Health }

    $xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="1120" Height="720" WindowStartupLocation="CenterScreen"
        Background="#FF1B1B22">
  <Window.Resources>
    <!-- The 8-bit Play button. The dark edge and the green fill are each
         three overlapping rectangles, and the overlap is what puts the
         stepped notch on every corner. No image and no rounded corners, so
         there is nothing to go stale and nothing extra to ship. The three
         fill rectangles are named because a trigger can only retarget one
         element at a time. -->
    <Style x:Key="PixelButton" TargetType="Button">
      <Setter Property="Background" Value="#FF2FA84F"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid Background="Transparent" RenderTransformOrigin="0.5,0.5">
              <Grid.RenderTransform><ScaleTransform x:Name="PSc" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
              <Border Background="#FF0E0E16" Margin="8,0,8,0"/>
              <Border Background="#FF0E0E16" Margin="0,8,0,8"/>
              <Border Background="#FF0E0E16" Margin="4,4,4,4"/>
              <Border x:Name="Fill1" Background="{TemplateBinding Background}" Margin="12,4,12,4"/>
              <Border x:Name="Fill2" Background="{TemplateBinding Background}" Margin="4,12,4,12"/>
              <Border x:Name="Fill3" Background="{TemplateBinding Background}" Margin="8,8,8,8"/>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Fill1" Property="Background" Value="#FF3CC162"/>
                <Setter TargetName="Fill2" Property="Background" Value="#FF3CC162"/>
                <Setter TargetName="Fill3" Property="Background" Value="#FF3CC162"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Trigger.EnterActions><BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="PSc" Storyboard.TargetProperty="ScaleX" To="0.95" Duration="0:0:0.06"/>
                  <DoubleAnimation Storyboard.TargetName="PSc" Storyboard.TargetProperty="ScaleY" To="0.95" Duration="0:0:0.06"/>
                </Storyboard></BeginStoryboard></Trigger.EnterActions>
                <Trigger.ExitActions><BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="PSc" Storyboard.TargetProperty="ScaleX" To="1" Duration="0:0:0.2"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.6"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                  <DoubleAnimation Storyboard.TargetName="PSc" Storyboard.TargetProperty="ScaleY" To="1" Duration="0:0:0.2"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.6"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                </Storyboard></BeginStoryboard></Trigger.ExitActions>
                <Setter TargetName="Fill1" Property="Background" Value="#FF23803C"/>
                <Setter TargetName="Fill2" Property="Background" Value="#FF23803C"/>
                <Setter TargetName="Fill3" Property="Background" Value="#FF23803C"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A button that is just a picture. The stock Button paints a pale
         chrome background of its own that ignores Background, which is why
         this needs a template rather than a Setter: with no box at all until
         the mouse is over it, the Play page keeps one thing to look at, and
         the box that appears is the grey it used to sit in permanently. -->
    <Style x:Key="IconButton" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Box" Background="Transparent" Padding="7">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Box" Property="Background" Value="#FF33333E"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Box" Property="Background" Value="#FF464655"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- ===== v3 (2026-10-13): the new look's two button kinds ===========
         Both press in a little when clicked and spring back, and light up
         when the mouse is over them OR the controller has them selected.
         The movement is on a ScaleTransform INSIDE the template, because a
         transform set by a Style is shared and frozen and cannot animate. -->
    <Style x:Key="RailButton" TargetType="Button">
      <Setter Property="Foreground" Value="#FFC4C4CE"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Box" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="5,0,0,0" Padding="14,9,12,9" Margin="0,1" RenderTransformOrigin="0.5,0.5">
              <Border.RenderTransform><ScaleTransform x:Name="Sc" ScaleX="1" ScaleY="1"/></Border.RenderTransform>
              <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="Background" Value="#FF262430"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Box" Property="Background" Value="#FF262430"/></Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Trigger.EnterActions><BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleX" To="0.95" Duration="0:0:0.06"/>
                  <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleY" To="0.95" Duration="0:0:0.06"/>
                </Storyboard></BeginStoryboard></Trigger.EnterActions>
                <Trigger.ExitActions><BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleX" To="1" Duration="0:0:0.18"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.5"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                  <DoubleAnimation Storyboard.TargetName="Sc" Storyboard.TargetProperty="ScaleY" To="1" Duration="0:0:0.18"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.5"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                </Storyboard></BeginStoryboard></Trigger.ExitActions>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A big tile: a solid pixel shadow down and right, a border that turns
         gold when pointed at, and a press that pushes the tile INTO its
         shadow (it slides down-right and the shadow closes up). -->
    <Style x:Key="HomeTile" TargetType="Button">
      <Setter Property="Foreground" Value="#FFE8E8EC"/>
      <Setter Property="Background" Value="#FF24222E"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,14,14"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid>
              <Border Background="#FF0E0E14" Margin="6,6,0,0"/>
              <Border x:Name="Box" Background="{TemplateBinding Background}" BorderBrush="#FF3A3A48" BorderThickness="3"
                      Margin="0,0,6,6" Padding="18,16">
                <Border.RenderTransform><TranslateTransform x:Name="Tr" X="0" Y="0"/></Border.RenderTransform>
                <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Top"/>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="#FFE5B83B"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Box" Property="BorderBrush" Value="#FFE5B83B"/></Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Trigger.EnterActions><BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="Tr" Storyboard.TargetProperty="X" To="5" Duration="0:0:0.05"/>
                  <DoubleAnimation Storyboard.TargetName="Tr" Storyboard.TargetProperty="Y" To="5" Duration="0:0:0.05"/>
                </Storyboard></BeginStoryboard></Trigger.EnterActions>
                <Trigger.ExitActions><BeginStoryboard><Storyboard>
                  <DoubleAnimation Storyboard.TargetName="Tr" Storyboard.TargetProperty="X" To="0" Duration="0:0:0.16"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.6"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                  <DoubleAnimation Storyboard.TargetName="Tr" Storyboard.TargetProperty="Y" To="0" Duration="0:0:0.16"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.6"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                </Storyboard></BeginStoryboard></Trigger.ExitActions>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- "< Settings" at the top of each settings page, for the mouse
         (Steven, 2026-10-14). Looks like a link, behaves like a button. -->
    <Style x:Key="BackLink" TargetType="Button">
      <Setter Property="Foreground" Value="#FFE5B83B"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalAlignment" Value="Left"/>
      <Setter Property="Margin" Value="6,0,0,8"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="Transparent" Padding="8,4" CornerRadius="3">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="Background" Value="#FF2C2A36"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="Background" Value="#FF2C2A36"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- A chip in the bottom ribbon: plain until pointed at, and every one
         goes somewhere (health, social, this computer, help). -->
    <Style x:Key="FootChip" TargetType="Button">
      <Setter Property="Foreground" Value="#FFB4B4C0"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,6,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="Bd" Background="#FF1E1C26" BorderBrush="#FF2E2B38" BorderThickness="1" CornerRadius="9" Padding="10,3">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#FFE5B83B"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#FFE5B83B"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <DockPanel x:Name="RootPanel">
    <!-- The bottom ribbon (v3 polish, 2026-10-14). Steven: "make it usable;
         banners for health hazards, profile and machine running, wizard
         version, alerts". Each chip is a button to the page it is about.
         FooterText stays (hidden) for anything that still writes the old
         one-line summary. -->
    <Border DockPanel.Dock="Bottom" Background="#FF14141A" BorderBrush="#FF2A2A34" BorderThickness="0,2,0,0" Padding="10,5">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
          <Button x:Name="FootAlert" Style="{StaticResource FootChip}" Visibility="Collapsed">
            <TextBlock x:Name="FootAlertText" Foreground="#FFE5B83B" FontWeight="Bold"/>
          </Button>
          <Button x:Name="FootPad" Style="{StaticResource FootChip}" ToolTip="Controllers">
            <Image x:Name="FootPadIcon" Width="16" Height="16" Stretch="Fill" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
          </Button>
          <Button x:Name="FootVersion" Style="{StaticResource FootChip}" ToolTip="Help, updates and what changed">
            <TextBlock x:Name="FootVersionText"/>
          </Button>
        </StackPanel>
        <StackPanel Orientation="Horizontal">
          <Button x:Name="FootHealth" Style="{StaticResource FootChip}" ToolTip="Health and repair">
            <StackPanel Orientation="Horizontal">
              <Ellipse x:Name="FootHealthDot" Width="9" Height="9" Margin="0,0,7,0" VerticalAlignment="Center" Fill="#FF777777"/>
              <TextBlock x:Name="FootHealthText" Text="Checking"/>
            </StackPanel>
          </Button>
          <Button x:Name="FootWho" Style="{StaticResource FootChip}" ToolTip="Your profile" Visibility="Collapsed">
            <TextBlock x:Name="FootWhoText"/>
          </Button>
          <Button x:Name="FootMachine" Style="{StaticResource FootChip}" ToolTip="This computer">
            <TextBlock x:Name="FootMachineText"/>
          </Button>
          <TextBlock x:Name="FooterText" Visibility="Collapsed"/>
        </StackPanel>
      </DockPanel>
    </Border>
    <!-- The controller hints (2026-09-23). Shown only when the wizard was
         opened with SELECT + START or a controller is being used, and faded
         away after six seconds without a button press. See Show-PadHints. -->
    <Border x:Name="PadHints" DockPanel.Dock="Bottom" Background="#FF22223A" Padding="14,7" Visibility="Collapsed">
      <!-- Each hint is the controller button's own picture (wizard\pad-*.png,
           cut from Steven's button sheet) and one word. A missing picture
           just leaves the word. -->
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
        <StackPanel.Resources>
          <Style TargetType="Image">
            <Setter Property="Stretch" Value="None"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="RenderOptions.BitmapScalingMode" Value="NearestNeighbor"/>
          </Style>
          <Style TargetType="TextBlock">
            <Setter Property="Foreground" Value="#FFCFE6FF"/>
            <Setter Property="FontSize" Value="15"/>
            <Setter Property="VerticalAlignment" Value="Center"/>
            <Setter Property="Margin" Value="7,0,26,0"/>
          </Style>
        </StackPanel.Resources>
        <Image x:Name="HintDpad"/><TextBlock Text="Move"/>
        <Image x:Name="HintA"/><TextBlock Text="Select"/>
        <Image x:Name="HintB"/><TextBlock Text="Back"/>
        <Image x:Name="HintR"/><TextBlock Text="Scroll"/>
        <TextBlock x:Name="HintMouse1" Text="Push in both sticks:" FontWeight="Bold" Margin="0,0,0,0"/><TextBlock x:Name="HintMouse2" Text="Mouse"/>
        <Image x:Name="HintView"/><TextBlock Text="+" Margin="4,0,4,0"/><Image x:Name="HintMenu"/><TextBlock Text="Close" Margin="7,0,0,0"/>
      </StackPanel>
    </Border>
    <!-- The TabControl sits in a Grid so the LB / RB pictures can sit either
         side of the tab strip when a controller is in use (2026-09-23).
         Update-PadBumpers places them; until then they are hidden. -->
    <!-- The update bar (2026-10-10). Hidden until a newer version turns up on
         GitHub. Nothing downloads and nothing installs until Update now is
         pressed. -->
    <!-- The working bar (2026-10-12). Shown while a repair, apply or backup
         runs beside the window; see "STAYING ALIVE WHILE WORKING". -->
    <Border x:Name="WorkingBar" DockPanel.Dock="Top" Background="#FF2A2440" Padding="14,8" Visibility="Collapsed">
      <StackPanel Orientation="Horizontal">
        <ProgressBar x:Name="WorkingProg" Width="160" Height="10" Minimum="0" Maximum="100" VerticalAlignment="Center"
                     Foreground="#FF6FC3FF" Background="#FF1B1B22" BorderThickness="0"/>
        <TextBlock x:Name="WorkingText" Foreground="#FFCFE6FF" FontSize="14" VerticalAlignment="Center" Margin="14,0,0,0"/>
      </StackPanel>
    </Border>
    <Border x:Name="UpdateBar" DockPanel.Dock="Top" Background="#FF22223A" Padding="14,8" Visibility="Collapsed">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
          <Button x:Name="UpdateNotesBtn" Content="What's new" Padding="12,4" FontSize="13" Margin="0,0,8,0"/>
          <Button x:Name="UpdateLaterBtn" Content="Later" Padding="12,4" FontSize="13" Margin="0,0,8,0"/>
          <Button x:Name="UpdateNowBtn" Content="Update now" Padding="12,4" FontSize="13" FontWeight="Bold"/>
        </StackPanel>
        <TextBlock x:Name="UpdateBarText" Foreground="#FFCFE6FF" FontSize="14" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
      </DockPanel>
    </Border>
    <!-- 2026-10-17: only for a person on the admins list whose setup does not
         have the admin tools yet (they are a download of their own). -->
    <Border x:Name="AdminBar" DockPanel.Dock="Top" Background="#FF22223A" Padding="14,8" Visibility="Collapsed">
      <DockPanel>
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
          <Button x:Name="AdminBarLaterBtn" Content="Later" Padding="12,4" FontSize="13" Margin="0,0,8,0"/>
          <Button x:Name="AdminBarGetBtn" Content="Get admin tools" Padding="12,4" FontSize="13" FontWeight="Bold"/>
        </StackPanel>
        <TextBlock Foreground="#FFCFE6FF" FontSize="14" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0" Text="You are an admin. The admin tools are available for you: they add the Admin page (reports, Stable or Dev, publishing games)."/>
      </DockPanel>
    </Border>
    <Grid x:Name="TabsHost">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="Auto"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>
    <!-- v3: the side rail. Every page but Home has it; Home is the big
         tiles. Built from the same pixel icons the old tabs used. -->
    <!-- v3: the side rail. Every page but Home has it; Home is the big
         tiles. v3 polish (2026-10-14): the new 32-pixel icons (wizard\icon-*.png),
         the page you are on moves all the time, the rest are still. Friends
         is Social now, and Controllers sits between Settings and Help. -->
    <Border x:Name="Rail" Grid.Column="0" Width="210" Background="#FF15151B" BorderBrush="#FF2A2A34" BorderThickness="0,0,3,0" Visibility="Collapsed">
      <!-- Never hides a button (Steven, 2026-10-14: in full screen Saves
           disappeared). It fills the height when there is room and scrolls,
           with the floating bar, only when there is not. -->
      <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Focusable="False">
      <DockPanel MinHeight="{Binding ViewportHeight, RelativeSource={RelativeSource AncestorType=ScrollViewer}}">
        <TextBlock DockPanel.Dock="Top" Text="THE RETROBAT WIZARD" Foreground="#FFE5B83B" FontSize="14" FontWeight="Bold" Margin="19,14,0,16"/>
        <StackPanel DockPanel.Dock="Bottom" Margin="0,8,0,10">
        <Button x:Name="RailSettings" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailSettingsIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-gears"/>
            <TextBlock Text="Settings" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="RailControllers" Style="{StaticResource RailButton}" Visibility="Collapsed">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailControllersIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-controller"/>
            <TextBlock Text="Controllers" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="RailHelp" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailHelpIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-book"/>
            <TextBlock Text="Help" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="RailAdmin" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailAdminIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-key"/>
            <TextBlock Text="Admin" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
          <Button x:Name="RailTheme" Style="{StaticResource RailButton}" Margin="0,10,0,0">
            <TextBlock x:Name="RailThemeText" Text="Theme" FontSize="13"/>
          </Button>
          <!-- Choose first, THEN it reloads (Steven, 2026-10-14). Opened by
               the Theme button above. -->
          <StackPanel x:Name="ThemePick" Visibility="Collapsed" Margin="14,2,10,0">
            <Button x:Name="ThemeAuto"  Content="Auto (like Windows)" Margin="0,3,0,0" HorizontalContentAlignment="Left"/>
            <Button x:Name="ThemeLight" Content="Light"              Margin="0,3,0,0" HorizontalContentAlignment="Left"/>
            <Button x:Name="ThemeDark"  Content="Dark"               Margin="0,3,0,0" HorizontalContentAlignment="Left"/>
            <TextBlock Text="Accent colour" Foreground="#FF9AA0AA" FontSize="12" Margin="2,10,0,2"/>
            <WrapPanel x:Name="AccentPick"/>
            <Button x:Name="ThemeApply" Content="Apply" Margin="0,10,0,0" Padding="14,5" HorizontalAlignment="Left" FontWeight="Bold"/>
          </StackPanel>
        </StackPanel>
        <StackPanel>
        <Button x:Name="RailHome" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailHomeIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="tab-play"/>
            <TextBlock Text="Home" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="RailGames" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailGamesIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-chest"/>
            <TextBlock Text="Games" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="RailSocial" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailSocialIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-ball"/>
            <TextBlock Text="Social" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="RailOnline" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailOnlineIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-mirror"/>
            <TextBlock Text="Play online" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <Button x:Name="RailSaves" Style="{StaticResource RailButton}">
          <StackPanel Orientation="Horizontal">
            <Image x:Name="RailSavesIcon" Stretch="None" Margin="0,0,12,0" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="tab-health"/>
            <TextBlock Text="Saves" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        </StackPanel>
      </DockPanel>
      </ScrollViewer>
    </Border>
    <TabControl x:Name="Tabs" Grid.Column="1" Background="#FF1B1B22" BorderThickness="0" Margin="6" IsTabStop="False" Focusable="False">
      <!-- v3: the old tab strip is hidden. The rail and the Home tiles pick
           the page now; the pages themselves are unchanged. -->
      <TabControl.ItemContainerStyle>
        <Style TargetType="TabItem">
          <Setter Property="Visibility" Value="Collapsed"/>
          <!-- v3 polish: a hidden header that can still take the focus is
               a place a controller gets lost in (Steven, 2026-10-14). -->
          <Setter Property="Focusable" Value="False"/>
          <Setter Property="IsTabStop" Value="False"/>
        </Style>
      </TabControl.ItemContainerStyle>
      <!-- The tab's own pixel icon. Stretch="None" keeps it at its real
           size, which is the only way pixel art stays square, and a
           missing wizard\tab-*.png just leaves the words on their own. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconPlay" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Play" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <!-- Top row: the name on the left, the mage in the top RIGHT
               corner (moved there 2026-09-23). A Grid rather than a
               StackPanel so the two can sit at opposite ends. -->
          <Grid Grid.Row="0">
            <StackPanel VerticalAlignment="Center" HorizontalAlignment="Left" Margin="26,16,0,0">
              <!-- The pixel wordmark, shown only when wizard\wordmark.png is
                   there. It is optional ON PURPOSE: a future owner who renames
                   the drive deletes that one file and the plain text name
                   below comes back, so the name still lives in exactly one
                   place. Stretch="None" keeps it at its own size, which is the
                   only way pixel art stays square. -->
              <Image x:Name="BrandWordmark" Stretch="None" HorizontalAlignment="Left"
                     Visibility="Collapsed"
                     RenderOptions.BitmapScalingMode="NearestNeighbor"/>
              <TextBlock x:Name="BrandName" Foreground="#FFE8E8EC" FontSize="23" FontWeight="Bold"/>
              <TextBlock x:Name="BrandSub" Foreground="#FF9AA0AA" FontSize="13" Margin="0,5,0,0"/>
            </StackPanel>
            <!-- Stretch="None" and NO Width or Height: the picture is
                 already its own exact size (150 x 150 since 2026-09-23, with
                 room round the mage for his aura and sparks), and asking for
                 that size in WPF's
                 units made Windows resample it on a scaled display. Its size
                 is set by the LayoutTransform in Update-PlayScale, which
                 chooses a number that comes out whole in real screen pixels. -->
            <Image x:Name="LogoImage" Stretch="None" VerticalAlignment="Top" HorizontalAlignment="Right" Margin="0,6,20,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
          </Grid>
          <!-- v3 Home: PLAY on the left, the four areas as big tiles on the
               right. PLAY keeps its name and its size rules (Update-PlayScale). -->
          <Grid Grid.Row="1" Margin="26,10,12,0">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="5*"/>
              <ColumnDefinition Width="6*"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0" VerticalAlignment="Center" HorizontalAlignment="Center">
              <Button x:Name="PlayButton" Style="{StaticResource PixelButton}"
                      Content="PLAY" Width="300" Height="106" FontSize="34" FontWeight="Bold"
                      HorizontalAlignment="Center"/>
              <TextBlock Text="Opens RetroBat. Everything is checked on the way in." Foreground="#FFA8A8B4"
                         FontSize="13" HorizontalAlignment="Center" Margin="0,14,0,0"/>
            </StackPanel>
            <UniformGrid Grid.Column="1" Columns="2" Rows="2" VerticalAlignment="Center">
              <Button x:Name="TileGames" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="TileGamesIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-chest"/>
                  <TextBlock Grid.Column="1" Text="Games" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="Add games, the online library, and Steam." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
              <Button x:Name="TileSocial" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="TileSocialIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-ball"/>
                  <TextBlock Grid.Column="1" Text="Social" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="Your profile, friends, and who is on." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
              <Button x:Name="TileSaves" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="TileSavesIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="page-health"/>
                  <TextBlock Grid.Column="1" Text="Saves" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="Backups, and going back to an earlier save." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
              <Button x:Name="TileOnline" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="TileOnlineIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-mirror"/>
                  <TextBlock Grid.Column="1" Text="Play online" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="Play with friends over the internet." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
            </UniformGrid>
          </Grid>
          <!-- The controller button, bottom left of the front page. It is the
               SAME picture as the Controllers icon this drive writes onto a
               computer, so the thing you click here and the thing you click on
               the desktop are recognisably one thing. It opens Windows' own
               game controller list, reads nothing and changes nothing - "is
               that pad even plugged in" is the first question at a party, and
               it belongs on the page you are already looking at.
               A missing wizard\controllers.png just leaves the box empty. -->
          <Button x:Name="PadButton" Grid.Row="2" Style="{StaticResource IconButton}"
                  HorizontalAlignment="Left" VerticalAlignment="Bottom"
                  Margin="26,0,0,12" ToolTip="Check my controllers">
            <Image x:Name="PadImage" Stretch="None"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
          </Button>
          <!-- The health light, hidden since 2026-10-17: the bottom ribbon's
               health chip says the same thing on every page (Steven). -->
          <StackPanel x:Name="LightsPanel" Grid.Row="2" Margin="110,0,160,20" Visibility="Collapsed"/>
          <!-- One way to say something (Steven, 2026-10-14): bugs, ideas and
               game requests all start here. -->
          <!-- 3.2: Settings is a gear here, beside Send feedback (Steven). -->
          <StackPanel Grid.Row="2" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,22,8">
            <TextBlock VerticalAlignment="Center" Margin="0,0,14,0" FontSize="14">
              <Hyperlink x:Name="FeedbackLink" Foreground="#FFE5B83B" FontWeight="Bold">Send feedback</Hyperlink>
            </TextBlock>
            <Button x:Name="HomeGear" Style="{StaticResource IconButton}" ToolTip="Settings">
              <Image x:Name="HomeGearIcon" Stretch="None" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-gears"/>
            </Button>
          </StackPanel>
        </Grid>
      </TabItem>
      <!-- The tab's own pixel icon. Stretch="None" keeps it at its real
           size, which is the only way pixel art stays square, and a
           missing wizard\tab-*.png just leaves the words on their own. -->
      <!-- The Profile tab (2026-10-10): who is using this drive, their
           friends, and what everybody is playing. Built in code by
           Render-Social, like the Machine tab. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconProfile" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Profile" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel Margin="10">
          <Grid>
            <Image x:Name="ArtProfile" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="SocialPanel" Margin="6,0,14,10" MaxWidth="1040" HorizontalAlignment="Center"/>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>
      <!-- The Games tab (2026-10-10): add a game from this computer, and
           the online library. Built in code by Render-Games. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconGames" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Games" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel Margin="10">
          <Grid>
            <Image x:Name="ArtGames" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="GamesPanel" Margin="6,0,14,10" MaxWidth="1040" HorizontalAlignment="Center"/>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>
      <!-- The tab's own pixel icon. Stretch="None" keeps it at its real
           size, which is the only way pixel art stays square, and a
           missing wizard\tab-*.png just leaves the words on their own. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconSaves" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Saves" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel Margin="10">
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="6,4,0,10">
            <Button x:Name="SaveBackupBtn" Content="Back up saves now" Padding="14,6" FontSize="14"/>
            <Button x:Name="SaveStorageBtn" Content="Storage..." Padding="10,6" FontSize="13" Margin="8,0,0,0"/>
            <TextBlock Text="Console:" Foreground="#FF9AA0AA" FontSize="13" Margin="16,9,6,0"/>
            <ComboBox x:Name="SaveConsole" Width="120" FontSize="13" Height="26"/>
            <CheckBox x:Name="SaveShowAll" Content="Show arcade and system files too" Foreground="#FFE8E8EC"
                      FontSize="13" Margin="16,9,0,0"/>
            <TextBlock x:Name="SaveNote" Foreground="#FF9AA0AA" FontSize="13" Margin="16,8,0,0"/>
          </StackPanel>
          <!-- The corner picture and the page share ONE cell since
               2026-09-23. It used to be docked along the bottom, which
               took the whole width of the page and cut every list off
               at its top edge. Now it sits BEHIND the page in the
               bottom-right corner, so lists run all the way down and
               anything with a background simply covers it. -->
          <!-- Move every save at once (2026-10-17): one file out, one file in. -->
          <StackPanel x:Name="SaveTransferBar" DockPanel.Dock="Top" Orientation="Horizontal" Margin="6,0,0,10">
            <TextBlock Text="All saves in one file:" Foreground="#FF9AA0AA" FontSize="13" VerticalAlignment="Center" Margin="0,0,10,0"/>
            <Button x:Name="SaveExportBtn" Content="Export saves..." Padding="12,4" FontSize="13" Margin="0,0,8,0"
                    ToolTip="Pack every save into one file, to take to another setup or computer"/>
            <Button x:Name="SaveImportBtn" Content="Import saves..." Padding="12,4" FontSize="13"
                    ToolTip="Bring saves back from a file made with Export saves (a safety copy of the saves here is kept first)"/>
          </StackPanel>
          <Grid>
            <Image x:Name="ArtSaves" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <Grid>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="330"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <ListBox x:Name="SaveList" Grid.Column="0" Margin="6,0,10,0" FontSize="13"
                       Background="#FF23232C" Foreground="#FFE8E8EC" BorderThickness="0"
                       ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
              <ScrollViewer Grid.Column="1" VerticalScrollBarVisibility="Auto">
                <StackPanel x:Name="SaveDetail" Margin="4,0,14,10"/>
              </ScrollViewer>
            </Grid>
          </Grid>
        </DockPanel>
      </TabItem>
      <!-- The Netplay tab (2026-10-10): playing online, one card per
           console. Built in code by Render-Netplay. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconNetplay" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Netplay" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel Margin="10">
          <Grid>
            <Image x:Name="ArtNetplay" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="NetplayPanel" Margin="6,0,14,10" MaxWidth="1040" HorizontalAlignment="Center"/>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>
      <!-- The tab's own pixel icon. Stretch="None" keeps it at its real
           size, which is the only way pixel art stays square, and a
           missing wizard\tab-*.png just leaves the words on their own. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconFeatures" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Features" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel Margin="10">
          <Button x:Name="BackFeatures" DockPanel.Dock="Top" Style="{StaticResource BackLink}" Content="&lt;  Settings"/>
          <Border x:Name="FeatureBar" DockPanel.Dock="Bottom" Background="#FF2A2A34"
                  Padding="12,9" Visibility="Collapsed">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <TextBlock x:Name="FeatureBarText" Foreground="#FFE5B83B" FontSize="13" Margin="0,7,16,0"/>
              <Button x:Name="FeatureUndo" Content="Undo" Padding="14,6" FontSize="14" Margin="0,0,8,0"/>
              <Button x:Name="FeatureApply" Content="Apply changes" Padding="14,6" FontSize="14"/>
            </StackPanel>
          </Border>
          <!-- The corner picture and the page share ONE cell since
               2026-09-23. It used to be docked along the bottom, which
               took the whole width of the page and cut every list off
               at its top edge. Now it sits BEHIND the page in the
               bottom-right corner, so lists run all the way down and
               anything with a background simply covers it. -->
          <Grid>
            <Image x:Name="ArtFeatures" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="FeaturePanel" Margin="6,0,14,10" MaxWidth="1040" HorizontalAlignment="Center"/>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>
      <!-- The tab's own pixel icon. Stretch="None" keeps it at its real
           size, which is the only way pixel art stays square, and a
           missing wizard\tab-*.png just leaves the words on their own. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconProfiles" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Machine" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel Margin="10">
          <Button x:Name="BackMachine" DockPanel.Dock="Top" Style="{StaticResource BackLink}" Content="&lt;  Settings"/>
          <Border x:Name="ProfileBar" DockPanel.Dock="Bottom" Background="#FF2A2A34"
                  Padding="12,9" Visibility="Collapsed">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <TextBlock x:Name="ProfileBarText" Foreground="#FFE5B83B" FontSize="13" Margin="0,7,16,0"/>
              <Button x:Name="ProfileUndo" Content="Undo" Padding="14,6" FontSize="14" Margin="0,0,8,0"/>
              <Button x:Name="ProfileApply" Content="Apply changes" Padding="14,6" FontSize="14"/>
            </StackPanel>
          </Border>
          <!-- The corner picture and the page share ONE cell since
               2026-09-23. It used to be docked along the bottom, which
               took the whole width of the page and cut every list off
               at its top edge. Now it sits BEHIND the page in the
               bottom-right corner, so lists run all the way down and
               anything with a background simply covers it. -->
          <Grid>
            <Image x:Name="ArtProfiles" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="ProfilePanel" Margin="6,0,14,10" MaxWidth="1040" HorizontalAlignment="Center"/>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconHealth" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Health" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel Margin="10">
          <Button x:Name="BackHealth" DockPanel.Dock="Top" Style="{StaticResource BackLink}" Content="&lt;  Settings"/>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="6,4,0,10">
            <Button x:Name="RefreshButton" Content="Re-run the checks" Padding="14,6" FontSize="14"/>
            <!-- The "Check my controllers" button used to be here. It moved to
                 the bottom left of the Play tab on 2026-09-18, as the
                 controller picture, because that is the page that is already
                 open when somebody picks up a pad. -->
            <TextBlock x:Name="RefreshNote" Foreground="#FF9AA0AA" FontSize="13" Margin="14,8,0,0"/>
          </StackPanel>
          <!-- The corner picture and the page share ONE cell since
               2026-09-23. It used to be docked along the bottom, which
               took the whole width of the page and cut every list off
               at its top edge. Now it sits BEHIND the page in the
               bottom-right corner, so lists run all the way down and
               anything with a background simply covers it. -->
          <Grid>
            <Image x:Name="ArtHealth" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="HealthPanel" Margin="6,0" MaxWidth="1040" HorizontalAlignment="Center"/>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>
      <!-- The tab's own pixel icon. Stretch="None" keeps it at its real
           size, which is the only way pixel art stays square, and a
           missing wizard\tab-*.png just leaves the words on their own. -->
      <TabItem>
        <TabItem.Header>
          <StackPanel Orientation="Horizontal">
            <Image x:Name="IconHelp" Stretch="None" VerticalAlignment="Center" Margin="2,0,7,0"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <TextBlock Text="Help" VerticalAlignment="Center" Margin="0,0,4,0"/>
          </StackPanel>
        </TabItem.Header>
        <DockPanel>
          <!-- The corner picture and the page share ONE cell since
               2026-09-23. It used to be docked along the bottom, which
               took the whole width of the page and cut every list off
               at its top edge. Now it sits BEHIND the page in the
               bottom-right corner, so lists run all the way down and
               anything with a background simply covers it. -->
          <Grid>
            <Image x:Name="ArtHelp" Stretch="None"
                   HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,4" IsHitTestVisible="False"
                   RenderOptions.BitmapScalingMode="NearestNeighbor"/>
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="HelpPanel" Margin="20,12,20,16" MaxWidth="980" HorizontalAlignment="Center"/>
            </ScrollViewer>
          </Grid>
        </DockPanel>
      </TabItem>
      <!-- v3: the Settings hub. Machine, Features, Health and Help keep their
           pages; this is the one place that leads to them. v3 polish: centred
           at any size, and its own pictures (Steven, 2026-10-14). -->
      <TabItem>
        <TabItem.Header><TextBlock Text="Settings"/></TabItem.Header>
        <ScrollViewer VerticalScrollBarVisibility="Auto">
          <StackPanel Margin="22,14,22,16" MaxWidth="860" HorizontalAlignment="Center" VerticalAlignment="Center">
            <TextBlock Text="Settings" Foreground="#FFE8E8EC" FontSize="28" FontWeight="Bold"/>
            <TextBlock Text="This computer, this setup, and keeping it all healthy." Foreground="#FFA8A8B4" FontSize="13" Margin="0,4,0,18"/>
            <UniformGrid Columns="2">
              <Button x:Name="HubMachine" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="HubMachineIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="profile-pc"/>
                  <TextBlock Grid.Column="1" Text="This computer" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="How hard it is pushed, screen fixes, set it up here." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
              <Button x:Name="HubFeatures" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="HubFeaturesIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-floppy"/>
                  <TextBlock Grid.Column="1" Text="Features" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="The extras this setup adds on top of RetroBat." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
              <Button x:Name="HubHealth" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="HubHealthIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-hearts"/>
                  <TextBlock Grid.Column="1" Text="Health and repair" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="Drive checks, and fixing things after an update." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
              <Button x:Name="HubHelp" Style="{StaticResource HomeTile}" HorizontalContentAlignment="Stretch">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Image x:Name="HubHelpIcon" Grid.Column="0" Stretch="None" VerticalAlignment="Center" Margin="0,0,14,0" RenderOptions.BitmapScalingMode="NearestNeighbor" Tag="icon-book"/>
                  <TextBlock Grid.Column="1" Text="Help and updates" FontSize="22" FontWeight="Bold" VerticalAlignment="Center" TextWrapping="Wrap"/>
                  <TextBlock Grid.Row="1" Grid.ColumnSpan="2" Text="How it works, new versions, send feedback." FontSize="13" Foreground="#FFA8A8B4" TextWrapping="Wrap" Margin="0,10,0,0"/>
                </Grid>
              </Button>
            </UniformGrid>
          </StackPanel>
        </ScrollViewer>
      </TabItem>
    </TabControl>
    <Image x:Name="BumperL" Grid.ColumnSpan="2" Stretch="None" HorizontalAlignment="Left" VerticalAlignment="Top"
           Visibility="Collapsed" IsHitTestVisible="False" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
    <Image x:Name="BumperR" Grid.ColumnSpan="2" Stretch="None" HorizontalAlignment="Left" VerticalAlignment="Top"
           Visibility="Collapsed" IsHitTestVisible="False" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
    <!-- Shown only while the controller is driving the mouse (L3 + R3). -->
    <Border x:Name="PadMouseNote" Grid.ColumnSpan="2" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,14"
            Background="#E622223A" BorderBrush="#FF6FC3FF" BorderThickness="1" CornerRadius="4" Padding="14,6"
            Visibility="Collapsed" IsHitTestVisible="False">
      <TextBlock Foreground="#FFCFE6FF" FontSize="14" Text="Mouse mode: the left stick moves the pointer, A clicks, right stick scrolls. B, or push in both sticks, to stop."/>
    </Border>
    </Grid>
  </DockPanel>
</Window>
'@

    # Everything the event handlers touch lives at SCRIPT scope. Event
    # scriptblocks in Windows PowerShell reliably see script scope and
    # top-level functions, but NOT a function's local variables.
    $xaml = Convert-ThemeXaml $xaml
    $script:win         = [Windows.Markup.XamlReader]::Parse($xaml)
    # A mistake inside a button's code used to take the whole window down
    # (2026-10-10, the first profile). Now it is caught here: logged, a report
    # offered, and the person chooses whether to keep going or close.
    $script:win.Dispatcher.Add_UnhandledException({
        param($s2, $e2)
        $e2.Handled = $true
        try { Invoke-SoftCrash $e2.Exception } catch { }
    })
    $script:win.Title   = "$WizardName  -  v$WizardVersion"
    try { if ($script:updateOk -and (Get-UpdConfig $Ws).Channel -eq 'dev') { $script:win.Title += '  (dev channel)' } } catch { }
    $script:tabs        = $script:win.FindName('Tabs')
    if (-not $script:padLaunch) { Initialize-TitleBar }
    Initialize-NewLook
    $script:playButton  = $script:win.FindName('PlayButton')
    $script:lightsPanel = $script:win.FindName('LightsPanel')
    $script:healthPanel = $script:win.FindName('HealthPanel')
    $script:refreshBtn  = $script:win.FindName('RefreshButton')
    $script:refreshNote = $script:win.FindName('RefreshNote')
    $script:footer      = $script:win.FindName('FooterText')
    $script:padHints    = $script:win.FindName('PadHints')
    $script:tabsHost    = $script:win.FindName('TabsHost')
    $script:padMouseNote = $script:win.FindName('PadMouseNote')
    $script:bumperL     = $script:win.FindName('BumperL')
    $script:bumperR     = $script:win.FindName('BumperR')
    $script:profilePanel   = $script:win.FindName('ProfilePanel')
    $script:profileBar     = $script:win.FindName('ProfileBar')
    $script:profileBarText = $script:win.FindName('ProfileBarText')
    $script:profileApplyBtn = $script:win.FindName('ProfileApply')
    $script:profileUndoBtn  = $script:win.FindName('ProfileUndo')
    $script:saveListBox   = $script:win.FindName('SaveList')
    $script:saveDetail    = $script:win.FindName('SaveDetail')
    $script:saveNote      = $script:win.FindName('SaveNote')
    $script:saveBackupBtn = $script:win.FindName('SaveBackupBtn')
    $script:saveShowAllBx = $script:win.FindName('SaveShowAll')
    $script:saveConsoleBx = $script:win.FindName('SaveConsole')
    $script:featurePanel   = $script:win.FindName('FeaturePanel')
    $script:featureBar     = $script:win.FindName('FeatureBar')
    $script:featureBarText = $script:win.FindName('FeatureBarText')
    $script:featureApplyBtn = $script:win.FindName('FeatureApply')
    $script:featureUndoBtn  = $script:win.FindName('FeatureUndo')
    $script:logoImage   = $script:win.FindName('LogoImage')
    $script:brandName   = $script:win.FindName('BrandName')
    $script:brandSub    = $script:win.FindName('BrandSub')
    $script:brandWordmark = $script:win.FindName('BrandWordmark')
    $script:padButton   = $script:win.FindName('PadButton')
    $script:padImage    = $script:win.FindName('PadImage')
    $script:helpPanel   = $script:win.FindName('HelpPanel')
    $script:socialPanel = $script:win.FindName('SocialPanel')
    $script:netplayPanel = $script:win.FindName('NetplayPanel')
    $script:gamesPanel = $script:win.FindName('GamesPanel')
    $script:updateBar      = $script:win.FindName('UpdateBar')
    $script:workingBar     = $script:win.FindName('WorkingBar')
    $script:workingText    = $script:win.FindName('WorkingText')
    $script:workingProg    = $script:win.FindName('WorkingProg')
    $script:updateBarText  = $script:win.FindName('UpdateBarText')
    $script:updateNowBtn   = $script:win.FindName('UpdateNowBtn')
    $script:updateLaterBtn = $script:win.FindName('UpdateLaterBtn')
    $script:updateNotesBtn = $script:win.FindName('UpdateNotesBtn')
    $script:adminBar       = $script:win.FindName('AdminBar')
    # The little picture on each tab, in tab order. Looked up by name one at a
    # time like everything else here, so the static test can check every one of
    # them against the XAML.
    $script:tabIconImages = @(
        $script:win.FindName('IconPlay'),
        $script:win.FindName('IconProfile'),
        $script:win.FindName('IconGames'),
        $script:win.FindName('IconSaves'),
        $script:win.FindName('IconNetplay'),
        $script:win.FindName('IconFeatures'),
        $script:win.FindName('IconProfiles'),
        $script:win.FindName('IconHealth'),
        $script:win.FindName('IconHelp')
    )
    # The big picture in the corner of each page, in the SAME tab order. Play
    # has none, so its slot is a deliberate $null.
    $script:pageArtImages = @(
        $null,
        $script:win.FindName('ArtProfile'),
        $script:win.FindName('ArtGames'),
        $script:win.FindName('ArtSaves'),
        $script:win.FindName('ArtNetplay'),
        $script:win.FindName('ArtFeatures'),
        $script:win.FindName('ArtProfiles'),
        $script:win.FindName('ArtHealth'),
        $script:win.FindName('ArtHelp')
    )
    $script:uiStatus    = $status

    Initialize-Brand
    Initialize-PadIcon
    Initialize-TabIcons
    Initialize-PageArt
    Render-Status
    Initialize-Profiles
    Render-Profiles
    Initialize-Saves
    Render-SaveConsoleList
    Render-SaveGames
    try { Initialize-SaveTransfer } catch { Log ('saves: export/import buttons - ' + $_.Exception.Message) }
    Initialize-FeatureTab
    Render-Features
    Render-Help
    Render-Social
    Render-Netplay
    Render-Games
    Sync-AdminTab

    $script:profileApplyBtn.Add_Click({ Invoke-ProfileApply })
    $script:profileUndoBtn.Add_Click({ Initialize-Profiles; Render-Profiles })

    $script:featureApplyBtn.Add_Click({ Invoke-FeatureApply })
    $script:featureUndoBtn.Add_Click({ Initialize-FeatureTab; Render-Features; Update-FeatureDirty })

    # SelectedIndex is the only link between the list on screen and the real
    # objects in $script:saveList. They are built in the same order by
    # Render-SaveGames, and nothing else is allowed to reorder either one.
    $script:saveListBox.Add_SelectionChanged({
        $i = $script:saveListBox.SelectedIndex
        if ($i -ge 0 -and $i -lt $script:saveList.Count) { $script:saveSelected = $script:saveList[$i] }
        else { $script:saveSelected = $null }
        Render-SaveDetail
    })
    $script:saveShowAllBx.Add_Click({
        $script:saveShowAll = [bool]$script:saveShowAllBx.IsChecked
        $script:saveSelected = $null
        Render-SaveConsoleList
        Render-SaveGames
    })
    $script:saveConsoleBx.Add_SelectionChanged({
        # Filling the dropdown fires this too, which would reset the list
        # mid-refresh. The flag is why Render-SaveConsoleList sets it.
        if ($script:saveConsoleLoading) { return }
        $script:saveConsole = [string]$script:saveConsoleBx.SelectedItem
        $script:saveSelected = $null
        Render-SaveGames
    })
    $script:saveBackupBtn.Add_Click({ Invoke-SaveBackupNow })
    $ssb = $script:win.FindName('SaveStorageBtn')
    if ($null -ne $ssb) { $ssb.Add_Click({ Invoke-SaveStorage }) }

    $script:updateNowBtn.Add_Click({ Invoke-WizardUpdate 'Update' })
    $script:updateLaterBtn.Add_Click({ $script:updateBar.Visibility = 'Collapsed' })
    $script:updateNotesBtn.Add_Click({ Show-UpdateNotes })
    try {
        $script:win.FindName('AdminBarGetBtn').Add_Click({ Invoke-AdminPackGet })
        $script:win.FindName('AdminBarLaterBtn').Add_Click({ $script:adminBar.Visibility = 'Collapsed'; $script:adminBarLater = $true })
    } catch { Log ('admin bar: ' + $_.Exception.Message) }

    $script:playButton.Uid = 'busy-ok'
    $script:playButton.Add_Click({ Invoke-PlayButton })
    # Windows' own controller panel. control.exe is called by its full path
    # for the same reason PowerShell always is here: whatever launched the
    # wizard may not have handed down a normal PATH.
    if ($null -ne $script:padButton) {
        $script:padButton.Add_Click({ Open-ControllerList })
    }

    $script:refreshBtn.Add_Click({
        $script:refreshNote.Text = 'Checking...'
        $script:win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)
        $script:uiStatus = Invoke-Health
        Render-Status
        $script:refreshNote.Text = ''
    })

    # ('profiles' still means Machine, for old callers.)
    $want = $(if ($startTab -eq 'profiles') { 'machine' } else { $startTab })
    $ti = Get-TabIndex $want
    if ($ti -gt 0) { $script:tabs.SelectedIndex = $ti }

    # --- come up in front, and appear on the taskbar ----------------------
    #  The wizard is started by wscript.exe through a hidden console, and
    #  Windows will not hand the foreground to a process that never had it.
    #  The result was a window that opened BEHIND everything and had no
    #  taskbar button until it was clicked once - which is hard to click when
    #  you cannot see it.
    #
    #  Topmost while it is coming up is the part Windows always honours. It is
    #  dropped again in the same breath, in the Loaded handler, so the wizard
    #  does not then sit rudely on top of everything else for as long as it is
    #  open. Activate() asks for the keyboard as well.
    # Opened with SELECT + START: full screen, no title bar, covering the
    # taskbar - it is being used from the sofa. SELECT + START closes it.
    if ($script:padLaunch) {
        $script:win.WindowStyle = 'None'
        $script:win.WindowState = 'Maximized'
        Log 'opened from a controller: full screen'
    }
    # (2026-12-07) never taller or wider than the screen's free area (taskbar and display scaling
    # included): on a 1080p screen at 150% that's under 720, so the bottom used to fall off the screen.
    try {
        $wa = [System.Windows.SystemParameters]::WorkArea
        if ($script:win.Height -gt ($wa.Height - 24)) { $script:win.Height = [math]::Max([double]480, [double]($wa.Height - 24)) }
        if ($script:win.Width -gt ($wa.Width - 24)) { $script:win.Width = [math]::Max([double]720, [double]($wa.Width - 24)) }
    } catch { }
    $script:win.ShowInTaskbar = $true
    $script:win.Topmost       = $true
    $script:win.Add_Loaded({
        try {
            $script:win.Activate()
            $script:win.Topmost = $false
        } catch { }
        Update-PlayScale
        Initialize-Motion
        Initialize-Qol
        Start-PadNav
        # A few bytes from GitHub, in the background, after the window is up,
        # so a slow or missing connection can never hold the window back.
        Start-UpdatePeek
        Start-SocialSession
        Start-RetroBatWatch
        Start-WizardBackWatch
        Update-PlayState
        Update-MessageBell
        Start-Ps3FirmwareFetch
    })
    $script:win.Add_StateChanged({ Set-WizardAsleep ([string]$script:win.WindowState -eq 'Minimized') })
    $script:win.Add_Activated({ if ($script:asleep) { Set-WizardAsleep $false } else { Update-PlayState } })
    Set-WizardIcon $script:win
    $script:win.Add_SizeChanged({ Update-PlayScale })
    # Closing while something is still working: ask, because a half-done
    # repair or backup is worse than waiting a few seconds (2026-10-12).
    # Closing while something is still going (2026-10-25, one rule for all
    # of it): ask first. Work that touches nothing RetroBat uses (uploads,
    # downloads) can carry on in the taskbar, even while you play; anything
    # else is waited for. Get-RunningWork lists what is going.
    $script:win.Add_Closing({
        param($s2, $e2)
        try {
            if ($script:closeNow) { return }
            $work = @(Get-RunningWork)
            if ($work.Count -eq 0) { return }
            $list = Format-RunningWork $work
            $unsafe = @($work | Where-Object { -not $_.Safe })
            if ($unsafe.Count -gt 0) {
                $pick = Show-Choice $WizardName ("Still working on:`n`n{0}`n`nClosing now could leave it half done." -f $list) @('Close when it is done', 'Keep the wizard open', 'Close anyway')
                if ($pick -eq 'Close anyway') { Log ("closed while still working on: {0}" -f (($work | ForEach-Object { $_.Label }) -join ', ')); return }
                $e2.Cancel = $true
                if ($pick -eq 'Close when it is done') { Set-AfterWork 'close' }
            }
            else {
                $pick = Show-Choice $WizardName ("Still going:`n`n{0}`n`nThe wizard can wait in the taskbar and finish this by itself, even while you play." -f $list) @('PLAY, keep it going', 'Close when it is done', 'Stop it and close', 'Keep the wizard open')
                switch ($pick) {
                    'Stop it and close' { Log ("closed and stopped: {0}" -f (($work | ForEach-Object { $_.Label }) -join ', ')) }
                    'PLAY, keep it going' { $e2.Cancel = $true; Set-AfterWork 'close'; [void]$script:win.Dispatcher.BeginInvoke([action]{ Start-PlayKeepWorking }) }
                    'Close when it is done' { $e2.Cancel = $true; Set-AfterWork 'close' }
                    default { $e2.Cancel = $true }
                }
            }
        } catch { Log ('closing: ' + $_.Exception.Message) }
    })

    Close-Splash
    [void]$script:win.ShowDialog()
}

# which script fixes which light (each also exists as a Maintenance button)
$script:fixMap = @{
    savebackups    = @('Backup-RetroBatSaves.ps1',  'Back up saves now')
    protectedfiles = @('Restore-ProtectedFiles.ps1','Restore protected files')
    settings       = @('Apply-Settings.ps1',        'Re-apply my settings')
    driveletters   = @('Fix-Portability.ps1',       'Fix drive letters')
    videovolume    = @('Fix-VideoVolume.ps1',       'Fix video volume')
}
# fixes that must not run while RetroBat is open (they change settings)
$script:needsClosed = @('protectedfiles','settings','driveletters','videovolume')

# Fills the Play-tab lights, the Health-tab cards and the footer from
# $script:uiStatus. Top-level so event handlers can call it.
# ===========================================================================
#  The pixel art  (the wordmark's fire, the tab icons, the status lights)
# ---------------------------------------------------------------------------
#  Three things in this window are pixel pictures now, and they all follow the
#  SAME two rules.
#
#  1. A MISSING PICTURE IS NEVER AN ERROR. No wordmark.png means the plain
#     text name comes back. No tab-*.png means that tab keeps just its word.
#     No lights.png means the plain coloured dots that were here before. It is
#     the rule the feature switches follow: the worst a missing file can do is
#     nothing. That is what lets a future owner redraw any of these in any
#     pixel editor, or throw one away, without opening this file.
#
#  2. NOTHING STORES A FRAME COUNT. An animation strip is one frame per row,
#     stacked downwards, so the number of frames is the strip's height divided
#     by one frame's height. There is no second file to keep in step, and it
#     self-checks: if that division does not come out whole, the animation is
#     skipped and the still picture stays. Which is the right answer, not a bug.
#
#  ONE TIMER RUNS THEM ALL. Every moving picture is a row in
#  $script:spriteLoops, and a single DispatcherTimer steps all of them
#  together. A fourth costs nothing and they cannot drift apart.
# ===========================================================================

$script:spriteLoops = New-Object System.Collections.ArrayList
$script:spriteTimer = $null
# The clock every moving picture runs on. 50 ms = 20 frames a second. It was
# 125 ms (8 a second) until 2026-09-23, which is why the old pictures looked
# like they were ticking rather than moving. A loop that wants to go slower
# says so with -EveryMs and simply skips ticks.
$script:SpriteTickMs = 50

# Loads a picture and lets go of the file again. CacheOption OnLoad is not
# optional: without it WPF holds the file open, and a drive with an open file
# on it will not eject.
function Get-PixelBitmap([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try {
        # Read from the file's bytes, not its path: WPF keeps pictures it has
        # loaded by path and hands back the OLD one when the file changes
        # (2026-10-25: Phtephen showed Steven's picture until a restart).
        $b = New-Object System.Windows.Media.Imaging.BitmapImage
        $b.BeginInit()
        $b.StreamSource = New-Object System.IO.MemoryStream(,[System.IO.File]::ReadAllBytes($Path))
        $b.CacheOption = 'OnLoad'
        $b.EndInit()
        $b.Freeze()
        return $b
    }
    catch {
        Log ("art: could not load {0} - {1}" -f (Split-Path -Leaf $Path), $_.Exception.Message)
        return $null
    }
}

# Cuts one frame out of a picture. Frozen, so the timer is not handing the UI
# thread a live object to re-evaluate eight times a second.
function Get-SpriteFrame($Sheet, [int]$X, [int]$Y, [int]$W, [int]$H) {
    $rect = New-Object System.Windows.Int32Rect($X, $Y, $W, $H)
    $c = New-Object System.Windows.Media.Imaging.CroppedBitmap($Sheet, $rect)
    $c.Freeze()
    return $c
}

# Adds one moving picture to the loop. Whatever is passed in is already on
# screen showing its still version, so EVERY early return below still leaves a
# correct window - just a still one.
# -EveryMs is how long each frame stays up. The clock ticks every 50 ms, so
# 50 is 20 frames a second - what every picture drawn on 2026-09-23 or later
# is made for. The older wordmark fire asks for 100.
function Add-SpriteLoop($Image, [string]$SheetPath, [int]$FrameWidth, [int]$FrameHeight, [string]$Label, [int]$EveryMs = 50) {
    if ($null -eq $Image) { return }
    if ($FrameWidth -le 0 -or $FrameHeight -le 0) { return }
    if (-not (Test-Path -LiteralPath $SheetPath)) { return }
    try {
        $sheet = Get-PixelBitmap $SheetPath
        if ($null -eq $sheet) { return }
        $leaf = Split-Path -Leaf $SheetPath

        if ([int]$sheet.PixelWidth -ne $FrameWidth) {
            Log ("art: {0} is {1} wide but a frame is {2} - not animating {3}" -f $leaf, $sheet.PixelWidth, $FrameWidth, $Label)
            return
        }
        if (([int]$sheet.PixelHeight % $FrameHeight) -ne 0) {
            Log ("art: {0} is {1} tall, which is not a whole number of {2}px frames - not animating {3}" -f $leaf, $sheet.PixelHeight, $FrameHeight, $Label)
            return
        }
        $count = [int]([int]$sheet.PixelHeight / $FrameHeight)
        # 400, not 60, since 2026-09-23: the new strips are 120 frames (a
        # six second loop) and the mage is 160. Above 400 is still refused,
        # because that is a file somebody got wrong, not a longer animation.
        if ($count -lt 2 -or $count -gt 400) {
            Log ("art: {0} works out at {1} frames, which is not sensible - not animating {2}" -f $leaf, $count, $Label)
            return
        }

        $frames = New-Object System.Collections.ArrayList
        for ($i = 0; $i -lt $count; $i++) {
            [void]$frames.Add((Get-SpriteFrame $sheet 0 ($i * $FrameHeight) $FrameWidth $FrameHeight))
        }
        $every = [int][math]::Max(1, [math]::Round($EveryMs / $script:SpriteTickMs))
        [void]$script:spriteLoops.Add(@{ Img = $Image; Frames = $frames; Index = 0; Every = $every; Wait = 0 })
        Start-SpriteTimer
        Log ("art: {0} animating, {1} frames" -f $Label, $count)
    }
    catch { Log ("art: could not animate {0} - {1}" -f $Label, $_.Exception.Message) }
}

# The one timer. Started by the first Add-SpriteLoop and stopped when the
# window closes, so nothing is left ticking against a picture that is not on
# screen any more.
#
# To slow every moving picture down or speed them all up, change
# $script:SpriteTickMs above (and redraw the strips for the new speed).
function Start-SpriteTimer {
    if ($null -ne $script:spriteTimer) { return }
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds($script:SpriteTickMs)
    $timer.Add_Tick({
        # Script scope only. An event scriptblock in Windows PowerShell cannot
        # be trusted to see anything else.
        try {
            foreach ($loop in @($script:spriteLoops)) {
                if ($null -eq $loop) { continue }
                $fr = $loop.Frames
                if ($null -eq $fr -or $fr.Count -eq 0) { continue }
                # v3 polish: an icon can be paused on its first frame, or
                # play through once and pause. No Mode = always, as before.
                $mode = [string]$loop.Mode
                if ($mode -eq 'paused') {
                    if ([int]$loop.Index -ne 0) { $loop.Index = 0; $loop.Wait = 0; $loop.Img.Source = $fr[0] }
                    continue
                }
                $loop.Wait = [int]$loop.Wait + 1
                if ([int]$loop.Wait -lt [int]$loop.Every) { continue }
                $loop.Wait = 0
                $loop.Index = ([int]$loop.Index + 1) % $fr.Count
                $loop.Img.Source = $fr[[int]$loop.Index]
                if ($mode -eq 'once' -and [int]$loop.Index -eq 0) { $loop.Mode = 'paused' }
            }
        } catch { }
    })
    $timer.Start()
    $script:spriteTimer = $timer

    if ($null -ne $script:win) {
        $script:win.Add_Closed({
            try { if ($null -ne $script:spriteTimer) { $script:spriteTimer.Stop(); $script:spriteTimer = $null } } catch { }
        })
    }
}

# The wordmark's fire. wizard\wordmark-anim.png is the same picture as
# wordmark.png once per frame, stacked, with only the fire moving, and the
# movement LOOPS, so it can run round and round without a seam.
#
# The frame size comes from the still picture, which means swapping
# wordmark.png for a different size stops the animation instead of tearing it.
# To stop it on purpose, delete wordmark-anim.png.
function Start-WordmarkAnimation($StillImage) {
    if ($null -eq $script:brandWordmark -or $null -eq $StillImage) { return }
    Add-SpriteLoop $script:brandWordmark (Join-Path $WizardDir 'wordmark-anim.png') `
        ([int]$StillImage.PixelWidth) ([int]$StillImage.PixelHeight) 'the wordmark' 50
}


# --- the little picture on each tab -----------------------------------------
#  wizard\tab-<name>.png. The file name is the ONLY link between a picture and
#  its tab, so any of them can be redrawn, or deleted, without touching this
#  file.
#
#  THESE ARE DELIBERATELY STILL. They are about twenty pixels across, and
#  something that small moving in the corner of the eye is a distraction rather
#  than a decoration. The moving pictures are the big ones on the pages, below.
#  Nothing here looks for a tab-*-anim.png, so putting one on the drive does
#  nothing at all.
#
#  THE ORDER MATTERS and it is the tab order (since 2026-10-12: play,
#  profile, games, saves, netplay - the everyday ones - then features,
#  machine, health, help - the setting-up ones). It lines up with
#  $script:tabIconImages, which is filled in the same order in Show-MainWindow.
# THE TAB ORDER, by name, since 2026-10-10. Everything that picks a tab by
# number asks Get-TabIndex instead, so a new tab is one word here, in the
# XAML, and in the two picture lists below.
$script:TabOrder = @('play', 'profile', 'games', 'saves', 'netplay', 'features', 'machine', 'health', 'help', 'settings')
function Get-TabIndex([string]$Name) {
    $i = [array]::IndexOf($script:TabOrder, ([string]$Name).ToLower())
    if ($i -lt 0) { return 0 }
    return $i
}

$script:TabIconFiles = @('tab-play', 'tab-profile', 'tab-games', 'tab-saves', 'tab-netplay', 'tab-features',
                         'tab-profiles', 'tab-health', 'tab-help')

function Initialize-TabIcons {
    if ($null -eq $script:tabIconImages) { return }
    for ($i = 0; $i -lt $script:TabIconFiles.Count; $i++) {
        if ($i -ge @($script:tabIconImages).Count) { break }
        $img = $script:tabIconImages[$i]
        if ($null -eq $img) { continue }
        $bmp = Get-PixelBitmap (Join-Path $WizardDir ([string]$script:TabIconFiles[$i] + '.png'))
        if ($null -eq $bmp) { continue }
        $img.Source = $bmp
    }
}


# --- the big picture in the corner of each page -----------------------------
#  wizard\page-<name>.png, and wizard\page-<name>-anim.png when it moves.
#  These are the ones with room to be looked at, so these are the ones that
#  move: the brew bubbles, the crystal ball turns, the chest glints.
#
#  Same order as the tabs, and PLAY HAS NONE ON PURPOSE - the mage and the
#  wordmark already own that page, and a third moving thing on it would be
#  noise rather than character. Its slot is an empty string.
#
#  Redrawn 2026-09-23 (docs\art\motion.py): every one now runs at 20 frames
#  a second on a six second loop, with small idle motion all the time and
#  one bigger moment per loop - the cork pops, the ball flares, the chest
#  lid bumps open, the brew bloops, a page turns.
#
#  Same two rules as everything else here: a missing file just leaves the
#  corner empty, and the frame count comes out of the strip's height rather
#  than being written down anywhere.
# v3 (Steven, 2026-10-13): only the crystal ball (This computer) and the
# potions (Health) stay. The rest are gone so pages have room to breathe.
$script:PageArtFiles = @('', '', '', '', '', '',
                         'page-profiles', 'page-health', '')

function Initialize-PageArt {
    if ($null -eq $script:pageArtImages) { return }
    for ($i = 0; $i -lt $script:PageArtFiles.Count; $i++) {
        if ($i -ge @($script:pageArtImages).Count) { break }
        $stem = [string]$script:PageArtFiles[$i]
        if ($stem -eq '') { continue }
        $img = $script:pageArtImages[$i]
        if ($null -eq $img) { continue }
        $bmp = Get-PixelBitmap (Join-Path $WizardDir ($stem + '.png'))
        if ($null -eq $bmp) { continue }
        $img.Source = $bmp
        Add-SpriteLoop $img (Join-Path $WizardDir ($stem + '-anim.png')) `
            ([int]$bmp.PixelWidth) ([int]$bmp.PixelHeight) $stem
    }
    Update-HealthMargin
}


# --- the status lights ------------------------------------------------------
#  wizard\lights.png is one strip of four square gems, always in this order:
#  ok, warn, bad, unknown. A frame is as wide as the strip is tall, so the
#  strip has to be exactly four times as wide as it is high. That is the check
#  below, and it is why a wrong-shaped file cannot half-work - it either fits
#  or the plain dots come back.
#
#  THEY ARE DRAWN AT THEIR OWN SIZE. A 14px gem is shown 14px across, because
#  pixel art at any other size stops being square. Redraw the strip bigger and
#  the lights get bigger by themselves.
$script:LightOrder  = @('ok', 'warn', 'bad', 'unknown')
$script:LightFrames = $null
$script:LightsTried = $false

function Initialize-Lights {
    if ($script:LightsTried) { return }
    $script:LightsTried = $true

    $bmp = Get-PixelBitmap (Join-Path $WizardDir 'lights.png')
    if ($null -eq $bmp) { return }
    $h = [int]$bmp.PixelHeight
    $w = [int]$bmp.PixelWidth
    if ($h -le 0 -or $w -ne ($h * 4)) {
        Log ("art: lights.png is {0}x{1}, and it has to be four square frames wide - using plain dots" -f $w, $h)
        return
    }
    try {
        $frames = @{}
        for ($i = 0; $i -lt 4; $i++) {
            $frames[[string]$script:LightOrder[$i]] = (Get-SpriteFrame $bmp ($i * $h) 0 $h $h)
        }
        $script:LightFrames = $frames
        Log ("art: status lights loaded, {0}px" -f $h)
    }
    catch { Log ("art: could not cut up lights.png - {0}" -f $_.Exception.Message) }
}

# One light. Falls back to the plain coloured dot this used to draw, so a
# missing or wrong-shaped lights.png costs nothing at all.
function New-StatusLight([string]$State, [string]$Margin) {
    Initialize-Lights
    $key = [string]$State
    if ($script:LightOrder -notcontains $key) { $key = 'unknown' }

    if ($null -ne $script:LightFrames) {
        $img = New-Object System.Windows.Controls.Image
        $img.Source  = $script:LightFrames[$key]
        # Stretch None keeps it at its real size, which is the only way pixel
        # art stays square.
        $img.Stretch = 'None'
        $img.VerticalAlignment = 'Top'
        $img.Margin  = $Margin
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
        return $img
    }

    $colour = $StatusColour[$key]
    if (-not $colour) { $colour = $StatusColour['unknown'] }
    $dot = New-Object System.Windows.Shapes.Ellipse
    $dot.Width = 13; $dot.Height = 13
    $dot.Fill = (New-Brush $colour)
    $dot.Margin = $Margin
    return $dot
}


# The drive's logo and name at the top of the Play tab. Both are optional:
# a missing mage.png just means no picture, which is the same rule the
# feature switches follow - the worst a missing file can do is nothing.
function Initialize-Brand {
    if ($null -ne $script:brandName) { $script:brandName.Text = $WizardName }
    if ($null -ne $script:brandSub)  { $script:brandSub.Text  = "version $WizardVersion" }

    # The pixel wordmark replaces the plain text name when it is present, and
    # is simply skipped when it is not. Loaded BEFORE the mage below, because
    # the mage's own guard returns early and would otherwise skip this.
    $markPath = Join-Path $WizardDir 'wordmark.png'
    if ($null -ne $script:brandWordmark -and (Test-Path -LiteralPath $markPath)) {
        try {
            $wm = New-Object System.Windows.Media.Imaging.BitmapImage
            $wm.BeginInit()
            $wm.UriSource = New-Object System.Uri($markPath)
            # OnLoad like every other picture in this window: without it WPF
            # holds the file open, and a drive with an open file on it will
            # not eject.
            $wm.CacheOption = 'OnLoad'
            $wm.EndInit()
            $script:brandWordmark.Source = $wm
            $script:brandWordmark.Visibility = 'Visible'
            if ($null -ne $script:brandName) { $script:brandName.Visibility = 'Collapsed' }
            Start-WordmarkAnimation $wm
        }
        catch { Log ("logo: could not load wordmark.png - {0}" -f $_.Exception.Message) }
    }

    if ($null -eq $script:logoImage) { return }
    $logoPath = Join-Path $WizardDir 'mage.png'
    if (-not (Test-Path -LiteralPath $logoPath)) { Log 'logo: mage.png not found, carrying on'; return }
    try {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.UriSource = New-Object System.Uri($logoPath)
        # OnLoad reads the picture now and lets the file go again. Without it
        # WPF holds the file open, and a drive with an open file on it will
        # not eject.
        $bmp.CacheOption = 'OnLoad'
        $bmp.EndInit()
        $script:logoImage.Source = $bmp

        # THE MAGE MOVES, since 2026-09-23. wizard\mage-anim.png is the mage
        # once per frame, 160 frames stacked, 20 a second: an eight second
        # loop of floating, blinking and drifting sparks, with one spell cast
        # near the end. Same rules as every other strip - same width as
        # mage.png, a whole number of frames tall, or it quietly stays still.
        # To stop it on purpose, delete mage-anim.png.
        Add-SpriteLoop $script:logoImage (Join-Path $WizardDir 'mage-anim.png') `
            ([int]$bmp.PixelWidth) ([int]$bmp.PixelHeight) 'the mage' 50
    }
    catch { Log ("logo: could not load mage.png - {0}" -f $_.Exception.Message) }
}


# ===========================================================================
#  MAKING THE PLAY PAGE FIT THE WINDOW
# ===========================================================================
#  The window can be dragged bigger or maximised, and until now nothing on it
#  grew with it: a tiny logo, a tiny Play button and a tiny line of health
#  text marooned in the middle of a television.
#
#  WHOLE NUMBERS ONLY, and that is the whole design. Every picture on this
#  page is pixel art drawn at NearestNeighbor, and pixel art only survives
#  being scaled by 1, 2 or 3. At 1.5 some source pixels come out two screen
#  pixels wide and their neighbours come out one, which reads as a wobble -
#  worse than not growing at all, and much worse in the wordmark's fire,
#  where it would wobble twelve times a second.
#
#  So the size steps rather than stretches. The thresholds below are the
#  window sizes at which there is genuinely room for the next step up; a
#  maximised window on a 1080p screen lands on x2, which is the case this
#  was asked for.
#
#  The Play button is the exception that proves it: it is drawn out of plain
#  rectangles by the PixelButton style, not from a picture, so any size at
#  all is crisp and it simply grows with the step.
#
#  IT CAN NEVER BE THE PROBLEM. The whole body is wrapped and every element
#  is checked for $null first, so a missing picture or an early size event
#  leaves the page exactly as it was.
# ---------------------------------------------------------------------------
$script:playScale = 0
$script:playDpi   = 0.0
$script:playSoft  = 0.0
$script:playArtK  = 0
$script:playGem   = $null
$script:playTexts = @()

# What Windows is scaling this screen by: 1.0, 1.25, 1.5, 2.0 and so on.
# Returns 1.0 if it cannot be worked out, which is the harmless answer.
function Get-DpiScale {
    try {
        $src = [System.Windows.PresentationSource]::FromVisual($script:win)
        if ($null -ne $src -and $null -ne $src.CompositionTarget) {
            $m = [double]$src.CompositionTarget.TransformToDevice.M11
            if ($m -gt 0.1 -and $m -lt 8) { return $m }
        }
    }
    catch { }
    return 1.0
}

# THE HEALTH TAB'S RIGHT EDGE (2026-09-23). The potions sit in that page's
# bottom-right corner behind the list, and on a small window the check cards
# ran right over them. So the list stops short of them: its right margin is
# the potions' width as currently drawn, plus a gap.
# THE NETPLAY TAB TOO (2026-10-11): its console cards covered the mirror
# completely (Steven). Same rule, same code. On the other tabs the picture is
# still allowed to sit behind the page.
$script:artRatio = 1.0
function Update-HealthMargin {
    try {
        if ($null -eq $script:pageArtImages) { return }
        foreach ($pair in @(@('health', $script:healthPanel, 0), @('netplay', $script:netplayPanel, 10))) {
            $panel = $pair[1]
            if ($null -eq $panel) { continue }
            $img = @($script:pageArtImages)[(Get-TabIndex $pair[0])]
            if ($null -eq $img -or $null -eq $img.Source) { continue }
            $aw = [double]$img.Source.PixelWidth * [double]$script:artRatio
            $panel.Margin = New-Object System.Windows.Thickness(6, 0, ($aw + 18), [double]$pair[2])
        }
    }
    catch { Log ("art margin: {0}" -f $_.Exception.Message) }
}

function Update-PlayScale {
    [CmdletBinding()]
    param([switch]$Force)

    # v3 polish (Steven, 2026-10-14): "full screen: the rail and the text
    # should grow, pictures bigger, content centred". So the whole window -
    # rail, pages, text, buttons, the ribbon - grows together from its
    # normal 1120 x 720, by whichever side grew less, up to twice the size.
    # Text and buttons are drawn, so any size is crisp.
    #
    # PIXEL ART is the exception: it is only sharp when one art pixel lands
    # on a whole number of SCREEN pixels. Each picture is registered with a
    # base size (Register-ArtScale), and gets its own LayoutTransform that
    # undoes the window's growth and the display's scaling and puts back a
    # whole number:  m = round(base x dpi x grow), drawn at m / (dpi x grow).
    if ($null -eq $script:win) { return }
    try {
        $w = [double]$script:win.ActualWidth
        $h = [double]$script:win.ActualHeight
        if ($w -le 0 -or $h -le 0) { return }
        $dpi = Get-DpiScale
        # v3 polish 2 (Steven, 2026-10-14: "full screen is too much"): it
        # grows at 60% of the window's growth, up to x1.5, and shrinks a
        # little for a small window, never below x0.85, so nothing is lost.
        $raw = [math]::Min($w / 1120.0, $h / 720.0)
        if ($raw -gt 1.0) { $grow = 1.0 + ($raw - 1.0) * 0.6 } else { $grow = $raw }
        $grow = [math]::Round([math]::Max(0.85, [math]::Min(1.5, $grow)), 2)
        if ($grow -eq $script:uiGrow -and $dpi -eq $script:playDpi -and -not $Force) { return }
        $script:uiGrow = $grow
        $script:playDpi = $dpi

        $root = $script:win.FindName('RootPanel')
        if ($null -ne $root) {
            if ($grow -ne 1.0) { $root.LayoutTransform = New-Object System.Windows.Media.ScaleTransform($grow, $grow) }
            else { $root.LayoutTransform = [System.Windows.Media.Transform]::Identity }
        }

        function Get-ArtTransform([double]$base) {
            # The biggest whole number of screen pixels that keeps the picture
            # within a quarter of its intended size, never more - so a
            # picture can never push a button off the rail (2026-10-14).
            $m = [math]::Max(1, [math]::Floor(1.25 * $base * $dpi * $grow + 0.0001))
            $f = $m / ($dpi * $grow)
            return (New-Object System.Windows.Media.ScaleTransform($f, $f))
        }
        $big = Get-ArtTransform 1.0
        foreach ($img in @($script:logoImage, $script:padImage, $script:brandWordmark)) { if ($null -ne $img) { $img.LayoutTransform = $big } }
        foreach ($img in @($script:pageArtImages)) { if ($null -ne $img) { $img.LayoutTransform = $big } }
        $script:artRatio = $big.ScaleX
        Update-HealthMargin
        foreach ($r in @($script:artRegs)) {
            if ($null -ne $r -and $null -ne $r.Img) { $r.Img.LayoutTransform = (Get-ArtTransform ([double]$r.Base)) }
        }
        if ($null -ne $script:playGem) { $script:playGem.LayoutTransform = $big }

        Log ("window {0:N0} x {1:N0} at {2}% -> everything x{3:N2}, pictures {4} screen pixel(s) each" -f `
             $w, $h, [int]($dpi * 100), $grow, [math]::Max(1, [math]::Floor(1.25 * $dpi * $grow + 0.0001)))
    }
    catch { Log ("scale: {0}" -f $_.Exception.Message) }
}


# The controller picture on the Play tab's button. Optional like every other
# picture here: no wizard\controllers.png and the button is simply an empty
# grey box that still opens the controller list.
function Initialize-PadIcon {
    if ($null -eq $script:padImage) { return }
    # 2026-10-17 (Steven): the same moving controller as the side bar's
    # Controllers button, so the two read as one thing. The old picture is
    # the fallback.
    if (Test-Path -LiteralPath (Join-Path $WizardDir 'icon-controller.png')) {
        try {
            Add-IconArt $script:padImage 'icon-controller' 2 'paused'
            if ($null -ne $script:homeIcons) { [void]$script:homeIcons.Add($script:padImage) }
            return
        } catch { Log ('art: pad button icon - ' + $_.Exception.Message) }
    }
    $bmp = Get-PixelBitmap (Join-Path $WizardDir 'controllers.png')
    if ($null -eq $bmp) { Log 'art: controllers.png not found, the pad button keeps its box'; return }
    $script:padImage.Source = $bmp
}


# --- TEST-SLICE-START: health summary --------------------------------------
#  Turns the seven checks into the one line the Play tab shows. Deliberately
#  PURE - no WPF, no files, no $script: state - so the test harness can cut
#  this exact block out of this file and run it against the real status.json
#  without needing a window. Because it is sliced out of the shipping file
#  rather than copied, the tests follow any future edit.
#
#  'unknown' counts as needing a look, the same way the health check's own
#  overall does. A check that could not run is not a check that passed.
function Get-HealthSummary($s) {
    $bad = @(); $warn = @()
    foreach ($p in $s.checks.PSObject.Properties) {
        switch ([string]$p.Value.status) {
            'bad'     { $bad  += [string]$p.Value.title }
            'warn'    { $warn += [string]$p.Value.title }
            'unknown' { $warn += [string]$p.Value.title }
        }
    }
    # @() around the count, because a property on an empty result is not 0
    # and $null.Count is not 0 either.
    $total = @($s.checks.PSObject.Properties).Count
    $named = @($bad + $warn)

    $state = 'ok'
    if ($bad.Count -gt 0) { $state = 'bad' }
    elseif ($warn.Count -gt 0) { $state = 'warn' }

    if ($state -eq 'ok') { $line = "All $total checks passed." }
    else { $line = "{0} of {1} need a look: {2}." -f $named.Count, $total, ($named -join ', ') }

    return @{ State = $state; Line = $line; Total = $total; Named = $named }
}
# --- TEST-SLICE-END: health summary ----------------------------------------


# ONE light on the Play tab, summarising all seven. The detail did not go
# anywhere: it is the Health tab, which still has every check, its own
# wording and its fix buttons. Anything that is not green names itself here
# and points at that tab, so the front page stays one thing to read.
function Render-PlaySummary($s) {
    $sum   = Get-HealthSummary $s
    $state = [string]$sum.State
    $line  = [string]$sum.Line

    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Center'
    $gem = New-StatusLight $state '0,3,12,0'
    $lab = New-Text 'Health' $ColText 14 $true
    [void]$row.Children.Add($gem)
    [void]$row.Children.Add($lab)
    $t = New-Text $line $ColDim 14
    $t.Margin = '10,0,0,0'; $t.MaxWidth = 520
    [void]$row.Children.Add($t)
    [void]$script:lightsPanel.Children.Add($row)

    # Handed to Update-PlayScale, which is the only thing that resizes them.
    # Kept here rather than found by name because this row is built in code,
    # not in the XAML, so there is no name to find it by.
    $script:playGem   = $gem
    $script:playTexts = @($lab, $t)
    Update-PlayScale -Force

    if ($state -ne 'ok') {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = 'Open the Health tab'; $b.Padding = '12,5'; $b.FontSize = 13
        $b.Margin = '0,10,0,0'; $b.HorizontalAlignment = 'Center'
        $b.Add_Click({ $script:tabs.SelectedIndex = (Get-TabIndex 'health') })
        [void]$script:lightsPanel.Children.Add($b)
    }
}


# The Help tab's own tools (3.3, Steven's flag, 2026-10-27): only the update
# buttons stay here. Each other button moved to the page it belongs on:
#     Set this computer up         Settings, This computer   (Add-LocalSetupAction)
#     Add a shortcut to a game     Features                  (Add-ShortcutAction)
#     Make this drive R:           Settings, This computer, in the part about
#                                  using this setup on more than one computer
#                                                            (Add-DriveLetterAction)
# "Rename the button in the RetroBat folder" is gone from the window; the
# rare person who renames the wizard still has Buttons\Rename The Wizard
# Button.bat.
function Add-HelpActions {
    if ($null -eq $script:helpPanel) { return }
    Add-UpdateActions
}

# One button with a line beside it, the way every tool row on the wizard is
# drawn.
function New-ActionRow([string]$Label, [string]$Text, [scriptblock]$OnClick) {
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,12,0,0'
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $Label
    $b.Padding = '10,3'; $b.FontSize = 13; $b.VerticalAlignment = 'Top'   # Top: the row would otherwise stretch it to the height of the text beside it
    $b.Add_Click($OnClick)
    [void]$row.Children.Add($b)
    $t = New-Text $Text $ColDim 13
    $t.Margin = '12,7,0,0'; $t.MaxWidth = 470; $t.TextWrapping = 'Wrap'
    [void]$row.Children.Add($t)
    return $row
}

# Play, this wizard and a Controllers button on this computer.
function Add-LocalSetupAction($panel) {
    if (-not $script:localSetupOk -or $null -eq $panel) { return }
    $label = $(if (Test-LocalSetupInstalled) { 'Set this computer up again' } else { 'Set this computer up' })
    [void]$panel.Children.Add((New-ActionRow $label 'Puts Play, this wizard and a Controllers button on this computer, with icons copied onto the computer (so on a carry-about drive they stay put when it is unplugged).' { Invoke-LocalSetup }))
}

# One game on the desktop or Start Menu.
function Add-ShortcutAction($panel) {
    if (-not $script:shortcutMakerOk -or $null -eq $panel) { return }
    [void]$panel.Children.Add((New-ActionRow 'Add a shortcut to a game' 'Puts one game on the desktop or Start Menu, with its own artwork as the icon. You choose which picture, because box art and logos read very differently once they are icon sized.' { Invoke-ShortcutMakerFromWizard }))
}

# The drive letter. Only drawn when there is something to do: on a computer
# where the drive is already R:, or where R: belongs to somebody else, a
# button offering it would be a dead end.
function Add-DriveLetterAction($panel) {
    if (-not $script:driveLetterOk -or $null -eq $panel) { return }
    $dls = $null
    try { $dls = Get-DriveLetterStatus -Root $Root } catch { }
    if ($null -eq $dls -or ($dls.State -ne 'canchange' -and $dls.State -ne 'needsadmin')) { return }
    $why = $dls.Line + ' Nothing here needs it - it is a safety net for the odd emulator setting that insists on a letter.'
    [void]$panel.Children.Add((New-ActionRow 'Make this drive R:' $why { Invoke-DriveLetterFromWizard }))
}


# Asks, then does it. Everything here is written to the COMPUTER and nothing
# to the drive, so there is no "close RetroBat first" and nothing to undo on
# the drive if it goes wrong.
function Invoke-LocalSetup {
    if (-not $script:localSetupOk) { return }

    $current = @()
    try { $current = @(Get-LocalSetupPlaces -WizardName $WizardName) } catch { }
    $already = ($current.Count -gt 0)

    if ($already) {
        $msg = "Where should this computer's buttons be?`n`nSaving also points them at wherever this setup is right now, which is what fixes them after a carry-about drive changes letter."
    }
    else {
        $msg = "Add Play, this wizard and a Controllers button to this computer?`n`nThe icons are copied onto the computer, so on a carry-about drive they stay put when it is unplugged."
    }

    $ans = Show-PlaceToggles $WizardName $msg $current
    if (-not $ans.Ok) { return }
    $places = @($ans.Places)

    # Both switched off means take them away, which is a real answer and the
    # only one that needs asking twice.
    if ($places.Count -eq 0) {
        if (-not $already) { return }
        $sure = Show-Choice $WizardName "Take this computer's buttons away?`n`nThe drive is untouched and still works from PLAY.bat and SETUP RETROBAT.bat at the top of it." @('Take them away', 'Cancel')
        if ($sure -ne 'Take them away') { return }
        $r = Remove-LocalSetup -Logger { param($m) Log $m }
        [void](Show-Choice $WizardName ("Removed {0} buttons from this computer.`n`nThe drive itself is untouched." -f @($r.Removed).Count) @('OK'))
        Render-Help
        return
    }

    $res = Install-LocalSetup -Root $Root -WizardName $WizardName -Places $places -Logger { param($m) Log $m }

    if ([string]$res.Problem -ne '') {
        [void](Show-Choice $WizardName ("It did not work: {0}`n`nNothing was changed. Details are in wizard.log." -f $res.Problem) @('OK'))
        return
    }

    $made = 0
    foreach ($k in @($res.Results.Keys)) {
        $v = [string]$res.Results[$k]
        if ($v -eq 'written' -or $v -eq 'unchanged') { $made++ }
    }

    [void](Show-Choice $WizardName ("{0} buttons are on this computer now.`n`nTo pin one to Start or the taskbar, open Start, find the {1} folder, right-click a button and choose Pin. Windows will not let a script do that part." -f $made, $WizardName) @('OK'))
    Render-Help
}


# ===========================================================================
#  THE GAMES TAB                                                 (2026-10-10)
# ===========================================================================
#  Add a game from this computer, and the online library Steven fills. The
#  engine is scripts\GameLibrary.ps1, which explains both.
#
#  Copies and downloads report progress on the tab itself. A download runs
#  in a second runspace so the window stays alive; a copy from this computer
#  runs here, pumping the window between pieces, because it is the person's
#  own file and they are watching it.
# ---------------------------------------------------------------------------
$script:libCatalog   = $null
$script:libFold      = $null   # console sections folded up on the Games tab (name -> $false)
$script:libNote      = ''
$script:libBusy      = @{}       # game id -> 'Downloading...'
$script:libBusyText  = @{}       # game id -> the words on its row, kept up to date while it downloads
$script:libDone      = @{}       # game id -> @{ Ok; Message }, the last download's result
$script:libJobs      = @()       # running downloads
$script:libBusyBars  = @{}       # game id -> its bar in the download line (2026-10-31)
$script:libRowRight  = @{}       # game id -> its row's right side, for redrawing one row
$script:libLazy      = @{}       # console -> its games, built when the console is opened
$script:libQueueHost = $null     # where the download line is drawn
$script:libQueue     = New-Object System.Collections.ArrayList   # games waiting their turn (3.2)
$script:LibAtOnce    = 2         # downloads at the same time (Steven, 2026-10-26)
$script:libTimer     = $null
$script:gamesSystems = $null

function Get-GamesSystems {
    if ($null -eq $script:gamesSystems) {
        try { $script:gamesSystems = @(Get-LibSystems $Root) } catch { Log "games: could not read es_systems.cfg - $_"; $script:gamesSystems = @() }
    }
    return $script:gamesSystems
}

function Set-GamesStatus([string]$Text) {
    if ($null -ne $script:gamesStatus) {
        $script:gamesStatus.Text = $Text
        try { $script:win.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background) } catch { }
    }
}

# A short list to pick one console from. Returns the system or $null.
function Show-ConsolePick([string]$Message, $Systems) {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $WizardName; $w.Width = 460; $w.Height = 420
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'
    $msg = New-Text $Message $ColText 14; $msg.TextWrapping = 'Wrap'; $msg.Margin = '0,0,0,12'
    [System.Windows.Controls.DockPanel]::SetDock($msg, 'Top'); [void]$dp.Children.Add($msg)
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,12,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom')
    $lb = New-Object System.Windows.Controls.ListBox; $lb.FontSize = 13
    foreach ($s in @($Systems)) { [void]$lb.Items.Add([string]$s.FullName) }
    if ($lb.Items.Count -gt 0) { $lb.SelectedIndex = 0 }
    $script:cpList = $lb; $script:cpWin = $w; $script:cpOk = $false
    $lb.Add_MouseDoubleClick({ $script:cpOk = $true; $script:cpWin.Close() })
    foreach ($pair in @(@('Cancel', $false), @('Use this console', $true))) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $pair[0]; $b.Tag = $pair[1]; $b.Margin = '8,0,0,0'; $b.Padding = '14,6'; $b.FontSize = 14
        $b.Add_Click({ param($s2, $e2) $script:cpOk = [bool]$s2.Tag; $script:cpWin.Close() })
        [void]$row.Children.Add($b)
    }
    [void]$dp.Children.Add($row); [void]$dp.Children.Add($lb)
    $w.Content = $dp
    [void]$w.ShowDialog()
    if (-not $script:cpOk -or $script:cpList.SelectedIndex -lt 0) { return $null }
    return @($Systems)[$script:cpList.SelectedIndex]
}

# Which console for this file: sure answers straight through, otherwise ask.
function Resolve-GameConsole([string]$File) {
    $systems = Get-GamesSystems
    $g = Get-LibSystemGuess $File $systems
    $name = [System.IO.Path]::GetFileName($File)
    if (@($g.Candidates).Count -eq 0) {
        $pick = Show-ConsolePick ("RetroBat does not know what '$name' is from its file type. If you know which console it is for, pick it:") $systems
        return $pick
    }
    if ($g.Sure) { return @($g.Candidates)[0] }
    return (Show-ConsolePick ("Which console is '$name' for?") @($g.Candidates))
}

function Invoke-AddGames {
    try {
        Add-Type -AssemblyName PresentationFramework
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Choose game files to add'; $dlg.Multiselect = $true
        $dlg.Filter = 'Game files|*.*'
        if (-not $dlg.ShowDialog()) { return }
    } catch { Log "games: file dialog - $_"; return }
    $done = @(); $skipped = @(); $failed = @()
    foreach ($f in @($dlg.FileNames)) {
        $sys = Resolve-GameConsole $f
        $leaf = [System.IO.Path]::GetFileName($f)
        if ($null -eq $sys) { $skipped += $leaf; continue }
        $script:gamesCopyName = $leaf
        $r = Add-LibGameFile $f $sys { param($p) Set-GamesStatus ("Copying {0}... {1}%" -f $script:gamesCopyName, $p) }
        if ($r.Ok) { $done += ("{0}  ({1}){2}" -f $leaf, $sys.FullName, $(if ($r.Message -eq 'Already there.') { ' - already there' } else { '' })); Log ("games: added {0} to {1}" -f $leaf, $sys.Name) }
        else { $failed += ("{0}: {1}" -f $leaf, $r.Message); Log ("games: could not add {0} - {1}" -f $leaf, $r.Message) }
    }
    Set-GamesStatus ''
    $msg = ''
    if ($done.Count -gt 0)    { $msg += "Added:`n" + (($done | ForEach-Object { "  $_" }) -join "`n") + "`n`nThey show up the next time RetroBat starts. For box art and videos, open RetroBat's menu (START) > SCRAPER." }
    if ($failed.Count -gt 0)  { $msg += "`n`nNot added:`n" + (($failed | ForEach-Object { "  $_" }) -join "`n") }
    if ($skipped.Count -gt 0) { $msg += "`n`nSkipped (no console picked): " + ($skipped -join ', ') }
    if ($msg -ne '') { [void](Show-ChoiceScroll $WizardName $msg.Trim()) }
    Render-Games
}

# Show-Choice, but the text can be long (a list of games).
function Show-ChoiceScroll([string]$Title, [string]$Message) {
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $Title; $w.Width = 560; $w.Height = 420
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'
    $ok = New-Object System.Windows.Controls.Button
    $ok.Content = 'OK'; $ok.Padding = '18,6'; $ok.FontSize = 14; $ok.HorizontalAlignment = 'Right'; $ok.Margin = '0,12,0,0'
    $script:csWin = $w
    $ok.Add_Click({ $script:csWin.Close() })
    [System.Windows.Controls.DockPanel]::SetDock($ok, 'Bottom'); [void]$dp.Children.Add($ok)
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'
    $t = New-Text $Message $ColText 14; $t.TextWrapping = 'Wrap'
    $sv.Content = $t; [void]$dp.Children.Add($sv)
    $w.Content = $dp
    [void]$w.ShowDialog()
}

# --- the online library ------------------------------------------------------
function Start-LibraryJob([string]$Kind, $Game = $null) {
    try {
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        try { $iss.ExecutionPolicy = 'Bypass' } catch { }
        $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($iss)
        $rs.Open()
        $ps = [System.Management.Automation.PowerShell]::Create(); $ps.Runspace = $rs
        $lib = Join-Path $ScriptsDir 'GameLibrary.ps1'
        # SocialEngine too since 2026-10-11: private library files are
        # fetched with the friends key.
        $se = Join-Path $ScriptsDir 'SocialEngine.ps1'
        # (2026-11-04) The list comes back at once with the pictures already
        # here; the missing or week-old ones are fetched after, by 'art'.
        if ($Kind -eq 'catalog') {
            [void]$ps.AddScript('param($lib, $ws) . $lib; Get-LibCatalog $ws $false').AddArgument($lib).AddArgument($Ws)
        }
        if ($Kind -eq 'art') {
            [void]$ps.AddScript('param($lib, $ws, $items) . $lib; @{ Ok = $true; Got = (Update-LibArt $ws $items) }').AddArgument($lib).AddArgument($Ws).AddArgument(@($Game))
        }
        $prog = $null
        if ($Kind -eq 'install') {
            # (2026-10-31) How far along, straight from the download itself.
            $prog = [hashtable]::Synchronized(@{ Bytes = [long]0; Stage = 'download' })
            [void]$ps.AddScript('param($se, $lib, $ws, $root, $game, $prog) . $se; . $lib; $s = @(Get-LibSystems $root); Install-LibGame $ws $game $s $prog').AddArgument($se).AddArgument($lib).AddArgument($Ws).AddArgument($Root).AddArgument($Game).AddArgument($prog)
        }
        $script:libJobs += [pscustomobject]@{ Kind = $Kind; Game = $Game; Ps = $ps; Handle = $ps.BeginInvoke(); Prog = $prog; Samples = (New-Object System.Collections.ArrayList); Speed = [double]0; Started = (Get-Date) }
        if ($Kind -eq 'install') { Start-WorkWatch }
        if ($null -eq $script:libTimer) {
            $script:libTimer = New-Object System.Windows.Threading.DispatcherTimer
            $script:libTimer.Interval = [TimeSpan]::FromMilliseconds(700)
            $script:libTimer.Add_Tick({ Invoke-LibraryTick })
        }
        $script:libTimer.Start()
    }
    catch { Log ("library: could not start - {0}" -f $_.Exception.Message) }
}

function Invoke-LibraryTick {
    try {
        $still = @()
        $failNote = ''
        $redraw = $false
        $full = $false
        $changed = @()
        $artStart = $null
        foreach ($j in @($script:libJobs)) {
            if (-not $j.Handle.IsCompleted) { $still += $j; continue }
            $out = $null
            try { $out = @($j.Ps.EndInvoke($j.Handle)) } catch { $out = @(@{ Ok = $false; Message = $_.Exception.Message }) }
            try { $j.Ps.Runspace.Dispose(); $j.Ps.Dispose() } catch { }
            $r = $(if ($out.Count -gt 0) { $out[-1] } else { @{ Ok = $false; Message = 'No answer.' } })
            if ($j.Kind -eq 'catalog') {
                Log ("library: list ready in {0:0.0}s ({1})" -f ((Get-Date) - $j.Started).TotalSeconds, $(if ($r.Ok) { '{0} games, {1} picture(s) to fetch' -f @($r.Games).Count, @($r.ArtNeeded).Count } else { [string]$r.Message }))
                $script:libCatalog = $r
                $script:libNote = $(if ($r.Ok) { $(if ($r.Message) { $r.Message } else { 'Updated ' + (Get-Date -Format 'h:mm tt') + '.' }) } else { $r.Message })
                $full = $true
                if ($r.Ok -and @($r.ArtNeeded).Count -gt 0) { $artStart = @($r.ArtNeeded) }
            }
            elseif ($j.Kind -eq 'art') {
                # the pictures fetched after the list: put them on the rows
                Log ("library: {0} picture(s) fetched in {1:0.0}s" -f [int]$r.Got, ((Get-Date) - $j.Started).TotalSeconds)
                if ([int]$r.Got -gt 0 -and $null -ne $script:libCatalog -and $script:libCatalog.Ok) {
                    try { Set-LibArtPaths $Ws @($script:libCatalog.Games) } catch { }
                    $full = $true
                }
            }
            else {
                $script:libBusy.Remove($j.Game.Id)
                Log ("library: {0} - {1}" -f $j.Game.Title, $r.Message)
                $script:libNote = $r.Message
                # (2026-10-17) The result stays on the game's own row, and a
                # failure says so in a box: it used to go back to "Add to my
                # drive" with the reason only at the top of the page, which
                # looked like nothing had happened.
                $script:libDone[$j.Game.Id] = @{ Ok = [bool]$r.Ok; Message = [string]$r.Message }
                if (-not $r.Ok) { $failNote = ("{0} was not added.`n`n{1}" -f $j.Game.Title, $r.Message) }
                $changed += [string]$j.Game.Id
            }
            $redraw = $true
        }
        $script:libJobs = $still
        if ($null -ne $artStart) { Start-LibraryJob 'art' $artStart; $still = $script:libJobs }
        if ($redraw -and $script:libQueue.Count -gt 0) {
            $before = @($script:libQueue | ForEach-Object { [string]$_.Id })
            Start-LibQueue; $still = $script:libJobs
            $after = @($script:libQueue | ForEach-Object { [string]$_.Id })
            $changed += @($before | Where-Object { $after -notcontains $_ })
        }
        foreach ($j in $still) {
            if ($j.Kind -ne 'install') { continue }
            Update-LibJobSpeed $j
            $tb = $script:libBusyText[$j.Game.Id]
            if ($null -ne $tb) { try { $tb.Text = Get-LibJobProgress $j.Game } catch { } }
            $qb = $script:libBusyText[('q:' + [string]$j.Game.Id)]
            if ($null -ne $qb) { try { $qb.Text = ('{0}  -  {1}' -f $j.Game.Title, (Get-LibJobProgress $j.Game)) } catch { } }
            $pb = $script:libBusyBars[[string]$j.Game.Id]
            if ($null -ne $pb) { try { $p = Get-LibJobPercent $j.Game; if ($p -ge 0) { $pb.IsIndeterminate = $false; $pb.Value = $p } else { $pb.IsIndeterminate = $true } } catch { } }
        }
        $qh = $script:libBusyText['q:head']
        if ($null -ne $qh) { try { $qh.Text = Get-LibLineHeading } catch { } }
        if ($still.Count -eq 0 -and $script:libQueue.Count -eq 0) { $script:libTimer.Stop() }
        # (2026-10-31, Steven: "it freezes up a lot on that screen") A
        # finished download redraws only the download line and that game's
        # row, not the whole library. A new catalog still redraws it all.
        if ($full) { $rgT = Get-Date; Render-Games; Log ("library: drawn in {0:0.0}s" -f ((Get-Date) - $rgT).TotalSeconds) }
        elseif ($redraw) { Update-LibLive $changed }
        if ($failNote) { [void](Show-Choice $WizardName $failNote @('OK')) }
    }
    catch { Log ("library tick: {0}" -f $_.Exception.Message) }
}

# Who made a console, for the library's groups. Same groups as the website.
function Get-ConsoleCompany([string]$System) {
    if (@('nes', 'snes', 'n64', 'gamecube', 'wii', 'wiiu', 'switch', 'gb', 'gbc', 'gba', 'nds', '3ds', 'virtualboy', 'fds') -contains $System) { return 'Nintendo' }
    if (@('xbox', 'xbox360') -contains $System) { return 'Xbox' }
    if (@('psx', 'ps2', 'ps3', 'psp', 'psvita') -contains $System) { return 'PlayStation' }
    if (@('megadrive', 'genesis', 'mastersystem', 'gamegear', 'saturn', 'dreamcast', 'segacd', 'sega32x') -contains $System) { return 'Sega' }
    return 'PC and more'
}

# A bigger look at one library game: its picture, everything known about it,
# and the same Add button.
function Show-LibGameDetails($Game) {
    if ($null -eq $Game) { return }
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $Game.Title; $w.Width = 620; $w.SizeToContent = 'Height'; $w.MaxHeight = 720
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $g = New-Object System.Windows.Controls.Grid; $g.Margin = '22'
    foreach ($cw in @('Auto', '*')) { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $cw; [void]$g.ColumnDefinitions.Add($cd) }
    $img = New-Object System.Windows.Controls.Image; $img.MaxWidth = 220; $img.MaxHeight = 300; $img.Stretch = 'Uniform'; $img.VerticalAlignment = 'Top'; $img.Margin = '0,0,18,0'
    $ok = $false
    if ([string]$Game.Art -ne '') {
        try { $ab = New-Object System.Windows.Media.Imaging.BitmapImage; $ab.BeginInit(); $ab.UriSource = New-Object System.Uri([string]$Game.Art); $ab.CacheOption = 'OnLoad'; $ab.DecodePixelHeight = 600; $ab.EndInit(); $img.Source = $ab; $ok = $true } catch { }
    }
    if (-not $ok) { $cb = Get-PixelBitmap (Get-ConsolePicPath ([string]$Game.System)); if ($null -ne $cb) { Set-FitPicture $img $cb 160 120; $img.Margin = '0,0,18,0' } }
    [System.Windows.Controls.Grid]::SetColumn($img, 0); [void]$g.Children.Add($img)
    $sp = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text ([string]$Game.Title) $ColText 20 $true))
    $con = [string]$Game.System
    try { $sx = @(Get-GamesSystems | Where-Object { $_.Name -eq $con }) | Select-Object -First 1; if ($null -ne $sx) { $con = $sx.FullName } } catch { }
    $meta = @($con)
    if ([string]$Game.Players -ne '') { $meta += ('{0} players' -f $Game.Players) }
    $meta += ('{0} MB' -f [math]::Round($Game.Size / 1MB, 1))
    $m = New-Text ($meta -join '  -  ') $ColDim 13; $m.Margin = '0,4,0,12'
    [void]$sp.Children.Add($m)
    if ([string]$Game.Description -ne '') { [void]$sp.Children.Add((New-Text ([string]$Game.Description) $ColText 14)) }
    else { [void]$sp.Children.Add((New-Text 'No description yet.' $ColDim 13)) }
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = '0,18,0,0'
    $script:gdWin = $w
    $installed = $false; try { $installed = Test-LibGameInstalled $Game @(Get-GamesSystems) } catch { }
    if ($script:libBusy.ContainsKey($Game.Id)) { [void]$row.Children.Add((New-Text 'Downloading...' $ColAway 13)) }
    elseif ($installed) { [void]$row.Children.Add((New-Text 'In your games' $ColOnline 13)) }
    else {
        $ab2 = New-Object System.Windows.Controls.Button; $ab2.Content = 'Add to my games'; $ab2.Padding = '14,5'; $ab2.FontSize = 14; $ab2.Tag = $Game
        $ab2.Add_Click({ param($s2, $e2) $script:gdWin.Close(); Invoke-LibraryAdd $s2.Tag })
        [void]$row.Children.Add($ab2)
    }
    $cl = New-Object System.Windows.Controls.Button; $cl.Content = 'Close'; $cl.Padding = '14,5'; $cl.FontSize = 14; $cl.Margin = '8,0,0,0'
    $cl.Add_Click({ $script:gdWin.Close() })
    [void]$row.Children.Add($cl)
    [void]$sp.Children.Add($row)
    [void]$g.Children.Add($sp)
    $w.Content = $g
    [void]$w.ShowDialog()
}

# How far a library download has got, from the size of what has landed in
# library\downloads so far (the pieces of a big game, then the joined file).
# (2026-10-31) A download now reports its own bytes as they land (see
# Invoke-LibFetch), so the numbers move every tick instead of jumping. The
# old way, the size of the half-written file on disk, is kept for a job
# started without it.
function Get-LibJob($Game) {
    foreach ($j in @($script:libJobs)) { if ($null -ne $j -and $j.Kind -eq 'install' -and [string]$j.Game.Id -eq [string]$Game.Id) { return $j } }
    return $null
}

function Get-LibJobBytes($Game, $Job = $null) {
    if ($null -eq $Job) { $Job = Get-LibJob $Game }
    if ($null -ne $Job -and $null -ne $Job.Prog) { try { return [long]$Job.Prog.Bytes } catch { } }
    $dl = Join-Path $Ws 'Cache\library\downloads'
    $have = [long]0
    foreach ($f in @($Game.Files)) {
        $fn = ([string]$f.Name) -replace '/', '~'
        foreach ($p in @(Get-ChildItem -LiteralPath $dl -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq ($fn + '.part') -or $_.Name.StartsWith($fn + '.piece') })) { $have += $p.Length }
    }
    return $have
}

# 0 to 100 while downloading, 100 while it is checked and put in place.
function Get-LibJobPercent($Game) {
    $total = [math]::Max([long]1, [long]$Game.Size)
    $have = Get-LibJobBytes $Game
    return [math]::Min(100, [math]::Floor(100 * $have / $total))
}

function Format-LibSpeed([double]$BytesPerSec) {
    if ($BytesPerSec -ge 1MB) { return ('{0:N1} MB/s' -f ($BytesPerSec / 1MB)) }
    return ('{0:N0} KB/s' -f ($BytesPerSec / 1KB))
}

function Format-LibLeft([double]$Seconds) {
    if ($Seconds -lt 60) { return 'under a minute left' }
    $m = [int][math]::Ceiling($Seconds / 60)
    if ($m -lt 60) { return ('about {0} min left' -f $m) }
    return ('about {0} h {1} min left' -f [int][math]::Floor($m / 60), ($m % 60))
}

# Speed over the last few seconds, so one slow moment does not throw the
# time left around.
function Update-LibJobSpeed($Job) {
    if ($null -eq $Job -or $null -eq $Job.Prog -or $null -eq $Job.Samples) { return }
    $now = [DateTime]::UtcNow
    $b = [long]0; try { $b = [long]$Job.Prog.Bytes } catch { return }
    [void]$Job.Samples.Add(@($now, $b))
    while ($Job.Samples.Count -gt 2 -and ($now - $Job.Samples[0][0]).TotalSeconds -gt 8) { $Job.Samples.RemoveAt(0) }
    $dt = ($now - $Job.Samples[0][0]).TotalSeconds
    if ($dt -ge 1.5) { $Job.Speed = [double]($b - [long]$Job.Samples[0][1]) / $dt }
}

function Get-LibJobProgress($Game) {
    $j = Get-LibJob $Game
    $total = [math]::Max([long]1, [long]$Game.Size)
    $have = Get-LibJobBytes $Game $j
    $stage = 'download'
    if ($null -ne $j -and $null -ne $j.Prog) { try { $stage = [string]$j.Prog.Stage } catch { } }
    if ($stage -eq 'join') { return 'Putting the pieces together...' }
    if ($stage -eq 'place') { return $(if (@($Game.Files | Where-Object { $null -ne $_.PSObject.Properties['Unpack'] }).Count -gt 0) { 'Unpacking the folder...' } else { 'Putting it in place...' }) }
    if ($stage -eq 'check' -or $have -ge $total) { return 'Checking it matches the library...' }
    $pc = [int][math]::Floor(100 * $have / $total)
    $txt = ('Downloading... {0}% ({1:N0} of {2:N0} MB)' -f $pc, ($have / 1MB), ($total / 1MB))
    if ($null -ne $j -and [double]$j.Speed -gt 0) { $txt += ('  -  {0}  -  {1}' -f (Format-LibSpeed $j.Speed), (Format-LibLeft (($total - $have) / [double]$j.Speed))) }
    return $txt
}

# The download line's heading, with the time left for everything in it.
function Get-LibLineHeading {
    $running = @($script:libJobs | Where-Object { $null -ne $_ -and $_.Kind -eq 'install' })
    $left = [double]0; $speed = [double]0
    foreach ($j in $running) {
        $left += [math]::Max([long]0, [long]$j.Game.Size - (Get-LibJobBytes $j.Game $j))
        $speed += [math]::Max([double]0, [double]$j.Speed)
    }
    foreach ($g in @($script:libQueue)) { $left += [long]$g.Size }
    $n = $running.Count + $script:libQueue.Count
    $h = ('Downloads  -  {0} game{1}, {2} at a time' -f $n, $(if ($n -eq 1) { '' } else { 's' }), $script:LibAtOnce)
    if ($speed -gt 0 -and $left -gt 0) { $h += ('  -  ' + ((Format-LibLeft ($left / $speed)) -replace ' left$', '') + ' for all of it') }
    return $h
}

# THE DOWNLOAD LINE (3.2, 2026-10-26). Steven: "a queue, 2 at a time". Every
# game added goes to the end of the line; two download at once and the next
# one starts by itself when one finishes. Waiting games can be moved up or
# taken out of the line; the line shows at the top of the online library.
function Invoke-LibraryAdd($Game) {
    if ($script:libBusy.ContainsKey($Game.Id)) { return }
    $mb = [math]::Round($Game.Size / 1MB, 1)
    $running = @($script:libJobs | Where-Object { $_.Kind -eq 'install' }).Count + $script:libQueue.Count
    $what = $(if ($running -gt 0) { 'It joins the download line and starts by itself when it is its turn.' } else { 'It starts downloading now.' })
    $pick = Show-Choice $WizardName ("Add {0} to your games?`n`n{1} MB download. It goes into the {2} folder and shows up the next time RetroBat starts.`n`n{3}" -f $Game.Title, $mb, $Game.System, $what) @('Add it', 'Cancel')
    if ($pick -ne 'Add it') { return }
    $script:libBusy[$Game.Id] = 'Waiting in line...'
    $script:libDone.Remove($Game.Id)
    [void]$script:libQueue.Add($Game)
    Log ("library: {0} joins the download line ({1} waiting)" -f $Game.Title, $script:libQueue.Count)
    Start-LibQueue
    Update-LibLive @([string]$Game.Id)
}

# Starts waiting games while fewer than $script:LibAtOnce are downloading.
function Start-LibQueue {
    while ($script:libQueue.Count -gt 0 -and @($script:libJobs | Where-Object { $_.Kind -eq 'install' }).Count -lt $script:LibAtOnce) {
        $g = $script:libQueue[0]; $script:libQueue.RemoveAt(0)
        $script:libBusy[$g.Id] = 'Downloading...'
        Start-LibraryJob 'install' $g
    }
}

function Move-LibQueued([string]$Id, [int]$By) {
    for ($i = 0; $i -lt $script:libQueue.Count; $i++) {
        if ([string]$script:libQueue[$i].Id -ne $Id) { continue }
        $j = [math]::Max(0, [math]::Min($script:libQueue.Count - 1, $i + $By))
        if ($j -ne $i) { $g = $script:libQueue[$i]; $script:libQueue.RemoveAt($i); $script:libQueue.Insert($j, $g) }
        break
    }
    Update-LibLive @()
}

function Remove-LibQueued([string]$Id) {
    for ($i = 0; $i -lt $script:libQueue.Count; $i++) {
        if ([string]$script:libQueue[$i].Id -eq $Id) { Log ("library: {0} taken out of the line" -f $script:libQueue[$i].Title); $script:libQueue.RemoveAt($i); break }
    }
    $script:libBusy.Remove($Id)
    Update-LibLive @($Id)
}

# Redraws just the download line and the rows of these games (2026-10-31).
# Before the Games tab has been drawn there is nothing to touch.
function Update-LibLive($Ids) {
    if ($null -eq $script:libQueueHost) { Render-Games; return }
    try {
        $script:libQueueHost.Children.Clear()
        $script:libBusyBars = @{}
        Add-LibQueueBox $script:libQueueHost
        foreach ($id in @($Ids)) {
            $rr = $script:libRowRight[[string]$id]
            if ($null -ne $rr) { Set-LibRowState $rr.Panel $rr.Game $rr.Systems }
        }
    }
    catch { Log ("library: live update - {0}" -f $_.Exception.Message); Render-Games }
}

# The line, drawn at the top of the online library while anything is in it.
function Add-LibQueueBox($panel) {
    $running = @($script:libJobs | Where-Object { $_.Kind -eq 'install' })
    if ($running.Count -eq 0 -and $script:libQueue.Count -eq 0) { return }
    $box = New-Object System.Windows.Controls.Border
    $box.Background = (New-Brush $ColPanel); $box.Padding = '14,10'; $box.Margin = '0,10,0,4'; $box.CornerRadius = '6'
    $sp = New-Object System.Windows.Controls.StackPanel
    $head = New-Text ('Downloads ({0} at a time)' -f $script:LibAtOnce) $ColText 14 $true
    try { $head.Text = Get-LibLineHeading } catch { }
    $script:libBusyText['q:head'] = $head
    [void]$sp.Children.Add($head)
    foreach ($j in $running) {
        $t = New-Text ('{0}  -  ' -f $j.Game.Title) $ColText 13
        try { $t.Text += (Get-LibJobProgress $j.Game) } catch { }
        $t.Margin = '0,6,0,0'
        $script:libBusyText[('q:' + [string]$j.Game.Id)] = $t
        [void]$sp.Children.Add($t)
        $pb = New-Object System.Windows.Controls.ProgressBar
        $pb.Height = 6; $pb.Minimum = 0; $pb.Maximum = 100; $pb.Margin = '0,4,0,0'; $pb.BorderThickness = '0'
        $pb.Foreground = (New-Brush '#FF6FC3FF'); $pb.Background = (New-Brush '#FF1B1B22')
        try { $pv = Get-LibJobPercent $j.Game; $pb.Value = [math]::Max(0, $pv) } catch { }
        $script:libBusyBars[[string]$j.Game.Id] = $pb
        [void]$sp.Children.Add($pb)
    }
    $n = 0
    foreach ($g in @($script:libQueue)) {
        $n++
        $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,4,0,0'
        $btns = New-Object System.Windows.Controls.StackPanel; $btns.Orientation = 'Horizontal'
        [System.Windows.Controls.DockPanel]::SetDock($btns, 'Right')
        if ($n -gt 1) {
            $up = New-Object System.Windows.Controls.Button; $up.Content = 'Move up'; $up.Padding = '8,1'; $up.FontSize = 12; $up.Margin = '6,0,0,0'; $up.Tag = [string]$g.Id
            $up.Add_Click({ param($s2, $e2) Move-LibQueued ([string]$s2.Tag) -1 })
            [void]$btns.Children.Add($up)
        }
        $rm = New-Object System.Windows.Controls.Button; $rm.Content = 'Remove'; $rm.Padding = '8,1'; $rm.FontSize = 12; $rm.Margin = '6,0,0,0'; $rm.Tag = [string]$g.Id
        $rm.Add_Click({ param($s2, $e2) Remove-LibQueued ([string]$s2.Tag) })
        [void]$btns.Children.Add($rm)
        [void]$row.Children.Add($btns)
        [void]$row.Children.Add((New-Text ('{0}. {1}  ({2:N0} MB, waiting)' -f $n, $g.Title, ($g.Size / 1MB)) $ColDim 13))
        [void]$sp.Children.Add($row)
    }
    $box.Child = $sp
    [void]$panel.Children.Add($box)
}

# One game's row, right side: busy words, 'In your games', or the button.
function Set-LibRowState($right, $g, $systems) {
    $right.Children.Clear()
    $done = $script:libDone[$g.Id]
    if ($script:libBusy.ContainsKey($g.Id)) {
        $bt = New-Text $script:libBusy[$g.Id] $ColAway 12
        if ($null -ne (Get-LibJob $g)) { try { $bt.Text = Get-LibJobProgress $g } catch { } }
        $script:libBusyText[$g.Id] = $bt
        [void]$right.Children.Add($bt)
    }
    elseif (Test-LibGameInstalled $g $systems) {
        $script:libBusyText.Remove($g.Id)
        $okTxt = $(if ($null -ne $done -and $done.Ok) { 'Added - checked, it matches the library' } else { 'In your games' })
        [void]$right.Children.Add((New-Text $okTxt $ColOnline 12))
    }
    else {
        $script:libBusyText.Remove($g.Id)
        if ($null -ne $done -and -not $done.Ok) {
            $ft = New-Text 'Did not work: ' $ColBusy 12; $ft.ToolTip = $done.Message; $ft.VerticalAlignment = 'Center'; $ft.Margin = '0,0,6,0'
            [void]$right.Children.Add($ft)
        }
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $(if ($null -ne $done -and -not $done.Ok) { 'Try again' } else { 'Add to my games' }); $b.Padding = '10,3'; $b.FontSize = 13; $b.Tag = $g
        $b.Add_Click({ param($s2, $e2) Invoke-LibraryAdd $s2.Tag })
        [void]$right.Children.Add($b)
    }
}

# One game's whole row in the online library.
function New-LibGameRow($g, $systems, $bmp) {
    $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,6,0,0'
    $right = New-Object System.Windows.Controls.StackPanel; $right.Orientation = 'Horizontal'; $right.VerticalAlignment = 'Top'
    [System.Windows.Controls.DockPanel]::SetDock($right, 'Right')
    Set-LibRowState $right $g $systems
    $script:libRowRight[[string]$g.Id] = @{ Panel = $right; Game = $g; Systems = $systems }
    [void]$row.Children.Add($right)
    # small box art (2026-10-12), the console's picture when none
    $artBox = New-Object System.Windows.Controls.Border; $artBox.Width = 56; $artBox.Margin = '0,2,10,0'; $artBox.VerticalAlignment = 'Top'
    [System.Windows.Controls.DockPanel]::SetDock($artBox, 'Left')
    $ai = New-Object System.Windows.Controls.Image; $ai.MaxHeight = 56; $ai.MaxWidth = 56; $ai.Stretch = 'Uniform'
    $shown = $false
    if ([string]$g.Art -ne '') {
        try {
            $ab = New-Object System.Windows.Media.Imaging.BitmapImage
            $ab.BeginInit(); $ab.UriSource = New-Object System.Uri([string]$g.Art); $ab.CacheOption = 'OnLoad'; $ab.DecodePixelHeight = 112; $ab.EndInit()
            $ai.Source = $ab; $shown = $true
        } catch { }
    }
    if (-not $shown -and $null -ne $bmp) {
        $ai.Source = $bmp; $ai.MaxHeight = 30
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($ai, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
    }
    $artBox.Child = $ai
    [void]$row.Children.Add($artBox)
    $info = New-Object System.Windows.Controls.StackPanel; $info.Margin = '0,0,12,0'
    $meta = @()
    if ($g.Players -ne '') { $meta += ('{0} players' -f $g.Players) }
    $meta += ('{0} MB' -f [math]::Round($g.Size / 1MB, 1))
    # The name opens a bigger look at the game (2026-10-17).
    $tl = New-Object System.Windows.Controls.TextBlock; $tl.FontSize = 14; $tl.FontWeight = 'Bold'
    $hl = New-Object System.Windows.Documents.Hyperlink; $hl.Foreground = (New-Brush $ColText); $hl.TextDecorations = $null
    [void]$hl.Inlines.Add($g.Title); $hl.Tag = $g; $hl.ToolTip = 'More about this game'
    $hl.Add_Click({ param($s2, $e2) Show-LibGameDetails $s2.Tag })
    [void]$tl.Inlines.Add($hl)
    [void]$info.Children.Add($tl)
    [void]$info.Children.Add((New-Text ($meta -join '  -  ') $ColDim 12))
    if ($g.Description -ne '') { $d = New-Text $g.Description $ColDim 12; $d.TextWrapping = 'Wrap'; [void]$info.Children.Add($d) }
    [void]$row.Children.Add($info)
    return $row
}

# (2026-10-31, Steven: "it freezes up a lot on that screen") A console's
# games are built the first time it is opened, not every time the tab is
# drawn: folded consoles cost nothing, and their box art is only fetched
# once somebody looks.
function Build-LibConsoleBody($exp) {
    $d = $script:libLazy[[string]$exp.Tag]
    if ($null -eq $d) { return }
    $body = New-Object System.Windows.Controls.StackPanel; $body.Margin = '22,2,0,4'
    foreach ($g in @($d.List)) { [void]$body.Children.Add((New-LibGameRow $g $d.Systems $d.Bmp)) }
    $exp.Content = $body
}

function Render-Games {
    $panel = $script:gamesPanel
    if ($null -eq $panel) { return }
    $panel.Children.Clear()
    $script:libRowRight = @{}
    $script:libLazy = @{}
    $script:libBusyBars = @{}
    $script:libQueueHost = $null
    if (-not $script:gamesOk) {
        [void]$panel.Children.Add((New-Text 'Program\scripts\GameLibrary.ps1 is missing, so this tab is empty.' $ColDim 14))
        return
    }

    [void]$panel.Children.Add((New-IconHeader 'E898' 'Add a game from this computer'))
    $t = New-Text 'Pick game files you own. Each is copied (not moved) into the right console''s folder; when the file type could be more than one console, you are asked. They show up the next time RetroBat starts.' $ColDim 13
    $t.TextWrapping = 'Wrap'
    [void]$panel.Children.Add($t)
    $ab = New-Object System.Windows.Controls.Button
    $ab.Content = 'Choose game files...'; $ab.Padding = '14,6'; $ab.FontSize = 14; $ab.FontWeight = 'Bold'
    $ab.HorizontalAlignment = 'Left'; $ab.Margin = '0,10,0,0'
    $ab.Add_Click({ Invoke-AddGames })
    [void]$panel.Children.Add($ab)
    $st = New-Text '' $ColAway 13; $st.Margin = '0,6,0,0'
    $script:gamesStatus = $st
    [void]$panel.Children.Add($st)

    # --- Steam on this computer (moved here from Settings, This computer, 3.3)
    if ($script:steamOk) { Add-SteamSection $panel }

    # --- the online library -------------------------------------------------
    [void]$panel.Children.Add((New-IconHeader 'E896' 'Online library'))
    $lt = New-Text 'Free, homebrew and fan-made games, picked out and put online for you. Add any you like.' $ColDim 13
    $lt.TextWrapping = 'Wrap'
    [void]$panel.Children.Add($lt)
    $script:libQueueHost = New-Object System.Windows.Controls.StackPanel
    [void]$panel.Children.Add($script:libQueueHost)
    Add-LibQueueBox $script:libQueueHost
    $cat = $script:libCatalog
    # Family-friendly on: M-rated games are left out of the list (2026-10-25).
    if ($null -ne $cat -and $cat.Ok -and (Test-FamilyOn)) {
        $ffl = Get-FfList $Ws
        $kept = @(@($cat.Games) | Where-Object { -not (Test-FfMature $ffl ([string]$_.Title)) })
        $gone = @($cat.Games).Count - $kept.Count
        $cat = [pscustomobject]@{ Ok = $true; Message = $cat.Message; Games = $kept }
        if ($gone -gt 0) { $fn = New-Text ('Family-friendly is on: {0} game(s) are left out.' -f $gone) $ColDim 12; $fn.Margin = '0,4,0,0'; [void]$panel.Children.Add($fn) }
    }
    if ($null -eq $cat) {
        [void]$panel.Children.Add((New-Text 'Loading...' $ColDim 13))
        if (@($script:libJobs | Where-Object Kind -eq 'catalog').Count -eq 0) { Start-LibraryJob 'catalog' }
    }
    elseif (-not $cat.Ok) {
        [void]$panel.Children.Add((New-Text ([string]$cat.Message) $ColAway 13))
    }
    elseif (@($cat.Games).Count -eq 0) {
        [void]$panel.Children.Add((New-Text 'Nothing in the library yet. Check back soon.' $ColDim 13))
    }
    else {
        # One fold-up section per console, with the console's pixel picture
        # (Steven, 2026-10-11: like the website). A folded section stays
        # folded while the tab redraws (downloads redraw it often).
        $systems = Get-GamesSystems
        if ($null -eq $script:libFold) { $script:libFold = @{} }
        $order = @('nes', 'snes', 'n64', 'gamecube', 'wii', 'wiiu', 'switch', 'gb', 'gbc', 'gba', 'nds', '3ds', 'xbox', 'xbox360', 'psx', 'ps2', 'ps3', 'flash', 'scummvm', 'windows')
        $pics = $script:ConsolePics
        $sysNames = @(@($cat.Games) | ForEach-Object { [string]$_.System } | Select-Object -Unique)
        $coOrder = @('Nintendo', 'Xbox', 'PlayStation', 'Sega', 'PC and more')
        $sysNames = @($sysNames | Sort-Object @{ Expression = { [array]::IndexOf($coOrder, (Get-ConsoleCompany $_)) } }, @{ Expression = { $i = [array]::IndexOf($order, $_); if ($i -lt 0) { 99 } else { $i } } }, @{ Expression = { $_ } })
        # (2026-10-17) Consoles grouped by who made them, like the website.
        $coName = ''; $coBody = $null
        foreach ($sn in $sysNames) {
            $co = Get-ConsoleCompany $sn
            if ($co -ne $coName) {
                $coName = $co
                $coCount = @(@($cat.Games) | Where-Object { (Get-ConsoleCompany ([string]$_.System)) -eq $co }).Count
                $coExp = New-Object System.Windows.Controls.Expander
                $coExp.Margin = '0,16,0,0'; $coExp.Tag = ('co:' + $co)
                $coHead = New-Text ('{0}   ' -f $co) $ColText 17 $true
                $coHead.Inlines.Add((New-Object System.Windows.Documents.Run(('{0} game{1}' -f $coCount, $(if ($coCount -eq 1) { '' } else { 's' })))))
                $coHead.Inlines.LastInline.FontSize = 12; $coHead.Inlines.LastInline.FontWeight = 'Normal'; $coHead.Inlines.LastInline.Foreground = (New-Brush $ColDim)
                $coExp.Header = $coHead
                $coExp.IsExpanded = -not ($script:libFold.ContainsKey('co:' + $co) -and -not $script:libFold['co:' + $co])
                $coExp.Add_Expanded({ param($s2, $e2) if ($e2.OriginalSource -eq $s2) { $script:libFold[[string]$s2.Tag] = $true } })
                $coExp.Add_Collapsed({ param($s2, $e2) if ($e2.OriginalSource -eq $s2) { $script:libFold[[string]$s2.Tag] = $false } })
                $coBody = New-Object System.Windows.Controls.StackPanel; $coBody.Margin = '14,0,0,0'
                $coExp.Content = $coBody
                [void]$panel.Children.Add($coExp)
            }
            $list = @(@($cat.Games) | Where-Object { [string]$_.System -eq $sn } | Sort-Object @{ Expression = { ([string]$_.Title).ToLower() } })
            $full = @($systems | Where-Object Name -eq $sn | ForEach-Object FullName)
            $head = New-Object System.Windows.Controls.StackPanel; $head.Orientation = 'Horizontal'
            $pn = $(if ($pics.ContainsKey($sn)) { $pics[$sn] } else { 'pc' })
            $bmp = Get-PixelBitmap (Join-Path $WizardDir ('profile-' + $pn + '.png'))
            if ($null -ne $bmp) {
                $img = New-Object System.Windows.Controls.Image
                $img.Height = 30; $img.Width = 44; $img.Stretch = 'Uniform'; $img.Margin = '0,0,10,0'
                Set-FitPicture $img $bmp 44 30
                [void]$head.Children.Add($img)
            }
            $hn = New-Text $(if ($full.Count -gt 0) { $full[0] } else { $sn.ToUpper() }) $ColText 14 $true; $hn.VerticalAlignment = 'Center'
            [void]$head.Children.Add($hn)
            $hc = New-Text ('   {0} game{1}' -f $list.Count, $(if ($list.Count -eq 1) { '' } else { 's' })) $ColDim 12; $hc.VerticalAlignment = 'Center'
            [void]$head.Children.Add($hc)
            $exp = New-Object System.Windows.Controls.Expander
            $exp.Header = $head; $exp.Margin = '0,12,0,0'; $exp.Tag = $sn
            # Folded until opened (Steven, 2026-10-14); one you open stays open.
            $exp.IsExpanded = ($script:libFold.ContainsKey($sn) -and $script:libFold[$sn])
            $script:libLazy[$sn] = @{ List = $list; Systems = $systems; Bmp = $bmp }
            $exp.Add_Expanded({ param($s2, $e2) if ($e2.OriginalSource -eq $s2) { $script:libFold[[string]$s2.Tag] = $true; if ($null -eq $s2.Content) { Build-LibConsoleBody $s2 } } })
            $exp.Add_Collapsed({ param($s2, $e2) if ($e2.OriginalSource -eq $s2) { $script:libFold[[string]$s2.Tag] = $false } })
            if ($exp.IsExpanded) { Build-LibConsoleBody $exp }
            [void]$coBody.Children.Add($exp)
        }
    }
    $fr = New-Object System.Windows.Controls.StackPanel; $fr.Orientation = 'Horizontal'; $fr.Margin = '0,12,0,0'
    $rb = New-Object System.Windows.Controls.Button
    $rb.Content = 'Refresh'; $rb.Padding = '10,3'; $rb.FontSize = 13
    $rb.Add_Click({ $script:libCatalog = $null; $script:libNote = ''; Render-Games })
    [void]$fr.Children.Add($rb)
    # (2026-10-17) Ask for a game, straight from the library.
    if ($script:bugOk) {
        $rq = New-Object System.Windows.Controls.Button
        $rq.Content = 'Request a game'; $rq.Padding = '10,3'; $rq.FontSize = 13; $rq.Margin = '8,0,0,0'
        $rq.Add_Click({ Show-BugDialog 'game' })
        [void]$fr.Children.Add($rq)
    }
    $nt = New-Text ('   ' + $script:libNote) $ColDim 12; $nt.VerticalAlignment = 'Center'
    [void]$fr.Children.Add($nt)
    [void]$panel.Children.Add($fr)

    # Putting a game online is on the Admin tab now (Publish a game).
}

# ===========================================================================
#  THE NETPLAY TAB                                               (2026-10-10)
# ===========================================================================
#  Steven's design: everything about playing online in one place, divided by
#  console, using what already exists, with plain words on how each one
#  works. The engine is scripts\NetplayEngine.ps1, which explains every
#  setting. This only draws it and wires up the buttons.
#
#  The three RetroBat settings are written STRAIGHT AWAY when changed, and
#  only while RetroBat is closed (it rewrites es_settings.cfg as it exits, so
#  a change made while it runs would be thrown away).
# ---------------------------------------------------------------------------
function New-NetCard([string]$Title, [string]$Badge, [string]$BadgeColour, [string[]]$Lines, $Buttons, $Extra = $null) {
    $card = New-Object System.Windows.Controls.Border
    $card.Background = (New-Brush $ColPanel); $card.Padding = '14,10'; $card.Margin = '0,10,0,0'
    $card.CornerRadius = '4'
    $sp = New-Object System.Windows.Controls.StackPanel
    $hd = New-Object System.Windows.Controls.StackPanel; $hd.Orientation = 'Horizontal'
    [void]$hd.Children.Add((New-Text $Title $ColText 15 $true))
    $bd = New-Object System.Windows.Controls.Border
    $bd.Background = (New-Brush $BadgeColour); $bd.CornerRadius = '3'; $bd.Padding = '6,1'; $bd.Margin = '10,2,0,0'
    $bt = New-Text $Badge '#FF111116' 11 $true
    $bd.Child = $bt
    [void]$hd.Children.Add($bd)
    [void]$sp.Children.Add($hd)
    foreach ($l in $Lines) {
        $t = New-Text $l $ColDim 13; $t.TextWrapping = 'Wrap'; $t.Margin = '0,4,0,0'
        [void]$sp.Children.Add($t)
    }
    if ($null -ne $Extra) { [void]$sp.Children.Add($Extra) }
    if (@($Buttons).Count -gt 0) {
        $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = '0,8,0,0'
        foreach ($b in @($Buttons)) { $b.Margin = '0,0,8,0'; [void]$row.Children.Add($b) }
        [void]$sp.Children.Add($row)
    }
    $card.Child = $sp
    return $card
}

function New-NetButton([string]$Text, [scriptblock]$OnClick) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $Text; $b.Padding = '12,4'; $b.FontSize = 13
    $b.Add_Click($OnClick)
    return $b
}

# The name others see: the profile's, when there is one.
function Get-NetplayWantedName {
    try {
        if ($script:socialOk) {
            $p = Read-SocialProfile $Ws
            if ($null -ne $p -and -not $p.Guest -and $p.Username -ne '') { return $p.Username }
        }
    } catch { }
    return ''
}

function Set-NetplayFromTab([hashtable]$Changes) {
    if (Test-RetroBatRunning) {
        [void](Show-Choice $WizardName 'RetroBat is open. Close it completely first: it rewrites its settings as it closes, and this change would be lost.' @('OK'))
        Render-Netplay
        return
    }
    $r = Set-NetplaySettings $Root $Changes
    if (-not $r.Ok) {
        Log ("netplay: could not write - {0}" -f $r.Message)
        [void](Show-Choice $WizardName "That could not be saved.`n`nDetails are in wizard.log." @('OK'))
    }
    else { Log ("netplay: {0} setting(s) changed ({1})" -f $r.Changed, (($Changes.Keys | ForEach-Object { "$_=$($Changes[$_])" }) -join ', ')) }
    Render-Netplay
}

function Open-DolphinNetplay {
    $exe = Get-DolphinExe $Root
    if ($exe -eq '') { [void](Show-Choice $WizardName 'Dolphin was not found in emulators\dolphin-emu.' @('OK')); return }
    $name = Get-NetplayWantedName
    if ($name -eq '') { try { $name = (Get-NetplaySettings $Root).Nickname } catch { } }
    try {
        [void](Set-DolphinNetplayIni $Root $name)
        Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent)
        Log 'netplay: opened Dolphin'
    }
    catch {
        Log ("netplay: could not open Dolphin - {0}" -f $_.Exception.Message)
        [void](Show-Choice $WizardName "Dolphin could not be opened.`n`nDetails are in wizard.log." @('OK'))
    }
}

function Open-NetplayProgram([string]$Exe, [string]$Label) {
    if ($Exe -eq '') { [void](Show-Choice $WizardName "$Label was not found." @('OK')); return }
    try { Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe -Parent); Log "netplay: opened $Label" }
    catch { Log ("netplay: could not open {0} - {1}" -f $Label, $_.Exception.Message) }
}

function Open-NetplayLink([string]$Url) {
    try { Start-Process $Url } catch { Log ("netplay: could not open {0} - {1}" -f $Url, $_.Exception.Message) }
}

# How to join a friend for the console an invite names, in one line.
# (2026-11-30) The games on this drive that take two or more players, for each
# card. From the game lists' <players> (kept right by Settings\player-counts.ini
# at every PLAY). Hidden games (family filter) are left out.
# v2 (Steven: "make the list of games an optional dropdown ... add logos"):
# folded away until opened, then drawn with each game's logo, and a tag on the
# games that have an online service of their own.
$script:netGamesCache = @{}
function Get-NetplayGames([string[]]$Systems, [int]$Max = 400) {
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($sys in $Systems) {
        if (-not $script:netGamesCache.ContainsKey($sys)) {
            $list = New-Object System.Collections.Generic.List[object]
            $gl = Join-Path $Root ('roms\' + $sys + '\gamelist.xml')
            if (Test-Path -LiteralPath $gl) {
                try {
                    $t = [System.IO.File]::ReadAllText($gl)
                    foreach ($m in [regex]::Matches($t, '<game\b[^>]*>(.*?)</game>', 'Singleline')) {
                        $g = $m.Groups[1].Value
                        if ($g -match '<hidden>\s*true\s*</hidden>') { continue }
                        $pm = [regex]::Match($g, '<players>\s*(\d+)(?:\s*-\s*(\d+))?\s*</players>')
                        if (-not $pm.Success) { continue }
                        $n = [int]$pm.Groups[1].Value
                        if ($pm.Groups[2].Success) { $n = [int]$pm.Groups[2].Value }
                        if ($n -lt 2) { continue }
                        $nm = [regex]::Match($g, '<name>(.*?)</name>', 'Singleline')
                        if (-not $nm.Success) { continue }
                        $logo = ''
                        foreach ($tag in @('marquee', 'thumbnail', 'image')) {
                            $mm = [regex]::Match($g, ('<{0}>(.*?)</{0}>' -f $tag), 'Singleline')
                            if ($mm.Success) {
                                $rel = [System.Net.WebUtility]::HtmlDecode($mm.Groups[1].Value).Trim() -replace '^\./', '' -replace '/', '\'
                                $lp = Join-Path (Join-Path $Root ('roms\' + $sys)) $rel
                                if (Test-Path -LiteralPath $lp) { $logo = $lp; break }
                            }
                        }
                        $name = [System.Net.WebUtility]::HtmlDecode($nm.Groups[1].Value).Trim()
                        $list.Add([pscustomobject]@{ Name = $name; Players = $n; System = $sys; Logo = $logo; Online = (Get-NetplayOwnOnline $sys $name) })
                    }
                } catch { Log ("netplay: could not read the {0} game list - {1}" -f $sys, $_.Exception.Message) }
            }
            $script:netGamesCache[$sys] = $list
        }
        foreach ($x in $script:netGamesCache[$sys]) { $out.Add($x) }
    }
    return @($out | Sort-Object @{ Expression = { if ($null -ne $_.Online) { 0 } else { 1 } } }, @{ Expression = { - $_.Players } }, Name | Select-Object -First $Max)
}
# Games with an online service of their own that beats plain netplay: @{ Tag; Tip } or $null.
function Get-NetplayOwnOnline([string]$Sys, [string]$Name) {
    $n = $Name.ToLower()
    switch -regex ($Sys) {
        '^gamecube$' { if ($n -match 'melee') { return @{ Tag = 'Slippi'; Tip = 'Has its own online, Slippi: matchmaking and rollback, smoother than netplay.' } } }
        '^wii$' { if ($n -match 'mario kart wii|smash bros\.? brawl|mario strikers charged|city folk|let''s go to the city|battle revolution|mario & sonic|tatsunoko|monster hunter tri|call of duty|guitar hero|rock band|tetris party|bomberman|dragon ball|naruto|sonic & sega all-stars') { return @{ Tag = 'Wiimmfi'; Tip = 'Plays online with strangers on Wiimmfi. Needs your own Wii (or Wii U) NAND in Dolphin.' } } }
        '^(nds|ds)$' { if ($n -match 'mario kart ds|pokemon (diamond|pearl|platinum|heartgold|soulsilver|black|white)|tetris ds|metroid prime hunters|animal crossing|bomberman|star fox command|clubhouse games|42 all-time|advance wars|bleach') { return @{ Tag = 'Wiimmfi'; Tip = 'Plays online on Wiimmfi from melonDS (the DNS step on the card).' } } }
        '^wiiu$' { if ($n -match 'mario kart 8|splatoon|smash bros|minecraft|mario maker|pikmin 3|xenoblade') { return @{ Tag = 'Pretendo'; Tip = 'Plays online on Pretendo. Needs files from your own Wii U.' } } }
        '^ps3$' { return @{ Tag = 'RPCN'; Tip = 'May play online through RPCS3''s RPCN. The RPCN page lists which games do.' } }
        '^3ds$' { if ($n -match 'mario kart 7|pokemon|smash bros|animal crossing') { return @{ Tag = 'Online'; Tip = 'Some online through Azahar rooms or Pretendo; best on a real 3DS.' } } }
    }
    return $null
}
function Get-NetLogoPicture([string]$Path) {
    try {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $fs = [System.IO.File]::OpenRead($Path)
        try { $bmp.BeginInit(); $bmp.StreamSource = $fs; $bmp.DecodePixelHeight = 64; $bmp.CacheOption = 'OnLoad'; $bmp.EndInit(); $bmp.Freeze() } finally { $fs.Dispose() }
        return $bmp
    } catch { return $null }
}
function New-NetGameList([string[]]$Systems, [string]$Label = 'Games on this drive for two or more') {
    $games = @(Get-NetplayGames $Systems)
    if ($games.Count -eq 0) { return $null }
    $exp = New-Object System.Windows.Controls.Expander
    $exp.Margin = '0,8,0,0'; $exp.FontSize = 13; $exp.Foreground = (New-Brush $ColText)
    $own = @($games | Where-Object { $null -ne $_.Online }).Count
    $exp.Header = ('{0}  ({1}{2})' -f $Label, $games.Count, $(if ($own -gt 0) { ', ' + $own + ' with their own online' } else { '' }))
    $exp.Tag = $games
    $wp = New-Object System.Windows.Controls.WrapPanel; $wp.Margin = '0,6,0,0'
    $exp.Content = $wp
    # drawn the first time it is opened, so the tab stays quick
    $exp.Add_Expanded({ param($s2, $e2)
        $w = $s2.Content
        if ($w.Children.Count -gt 0) { return }
        foreach ($g in @($s2.Tag)) {
            $b = New-Object System.Windows.Controls.Border
            $b.Background = (New-Brush '#FF1B1D26'); $b.CornerRadius = '6'; $b.Padding = '8,6'; $b.Margin = '0,0,8,8'; $b.Width = 150
            $sp = New-Object System.Windows.Controls.StackPanel
            $pic = $null; if ($g.Logo -ne '') { $pic = Get-NetLogoPicture $g.Logo }
            if ($null -ne $pic) {
                $img = New-Object System.Windows.Controls.Image; $img.Source = $pic; $img.Height = 40; $img.Stretch = 'Uniform'
                [void]$sp.Children.Add($img)
            }
            $nt = New-Text $g.Name $ColText 11; $nt.TextTrimming = 'CharacterEllipsis'; $nt.HorizontalAlignment = 'Center'; $nt.Margin = '0,4,0,0'
            [void]$sp.Children.Add($nt)
            $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Center'; $row.Margin = '0,3,0,0'
            [void]$row.Children.Add((New-Text ('{0}P' -f $g.Players) $ColDim 10))
            if ($null -ne $g.Online) {
                $tg = New-Object System.Windows.Controls.Border
                $tg.Background = (New-Brush '#FFE5B83B'); $tg.CornerRadius = '3'; $tg.Padding = '5,0'; $tg.Margin = '6,0,0,0'
                $tg.Child = (New-Text $g.Online.Tag '#FF111116' 10 $true)
                [void]$row.Children.Add($tg)
                $b.ToolTip = $g.Online.Tip
            } else { $b.ToolTip = $g.Name }
            [void]$sp.Children.Add($row)
            $b.Child = $sp
            [void]$w.Children.Add($b)
        }
    })
    return $exp
}
# Step-by-step, in its own window, numbered big. ("Let's make it so I can click
# on these menus and see exactly what to click.")
function Show-NetSteps([string]$Title, [string[]]$Steps, [string]$Note = '', $Help = $null) {
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $Title; $w.Width = 600; $w.SizeToContent = 'Height'; $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    try { Set-WizardIcon $w } catch { }
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    [void]$sp.Children.Add((New-Text $Title $ColText 18 $true))
    $i = 0
    foreach ($st in $Steps) {
        $i++
        $row = New-Object System.Windows.Controls.DockPanel; $row.Margin = '0,12,0,0'
        $nb = New-Object System.Windows.Controls.Border; $nb.Width = 30; $nb.Height = 30; $nb.CornerRadius = '15'; $nb.Background = (New-Brush '#FFE5B83B'); $nb.VerticalAlignment = 'Top'; $nb.Margin = '0,0,12,0'
        $nt = New-Text ([string]$i) '#FF111116' 14 $true; $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'; $nb.Child = $nt
        [System.Windows.Controls.DockPanel]::SetDock($nb, 'Left'); [void]$row.Children.Add($nb)
        $t = New-Text $st $ColText 14; $t.TextWrapping = 'Wrap'; $t.VerticalAlignment = 'Center'
        [void]$row.Children.Add($t)
        [void]$sp.Children.Add($row)
    }
    if ($Note -ne '') { $n = New-Text $Note $ColDim 12; $n.TextWrapping = 'Wrap'; $n.Margin = '0,16,0,0'; [void]$sp.Children.Add($n) }
    # (2026-11-30) trouble-shooting folds away: there when it does not work, quiet when it does
    if ($null -ne $Help) {
        $hx = New-Object System.Windows.Controls.Expander; $hx.Margin = '0,14,0,0'; $hx.FontSize = 13; $hx.Foreground = (New-Brush $ColText)
        $hx.Header = $(if ($Help.Title) { $Help.Title } else { 'Can''t connect?' })
        $hsp = New-Object System.Windows.Controls.StackPanel; $hsp.Margin = '18,6,0,0'
        $ht = New-Text $Help.Text $ColDim 13; $ht.TextWrapping = 'Wrap'; [void]$hsp.Children.Add($ht)
        if ($Help.Link) {
            $hb = New-Object System.Windows.Controls.Button; $hb.Content = $Help.LinkText; $hb.Tag = $Help.Link; $hb.Padding = '12,4'; $hb.Margin = '0,8,0,0'; $hb.HorizontalAlignment = 'Left'
            $hb.Add_Click({ param($s2, $e2) Open-NetplayLink ([string]$s2.Tag) })
            [void]$hsp.Children.Add($hb)
        }
        $hx.Content = $hsp
        [void]$sp.Children.Add($hx)
    }
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'Got it'; $ok.Padding = '18,6'; $ok.HorizontalAlignment = 'Right'; $ok.Margin = '0,18,0,0'
    $ok.Add_Click({ $script:stepsWin.Close() })
    [void]$sp.Children.Add($ok)
    $w.Content = $sp
    $script:stepsWin = $w
    [void]$w.ShowDialog()
}
# Parsec: installed here for them, quietly, with Windows' own installer (winget).
function Install-ParsecForMe {
    $wg = ''
    try { $c = Get-Command winget.exe -ErrorAction SilentlyContinue; if ($null -ne $c) { $wg = $c.Source } } catch { }
    if ($wg -eq '') {
        [void](Show-Choice $WizardName "This computer cannot install Parsec by itself, so its download page opens instead. Run what it downloads, then come back here." @('OK'))
        Open-NetplayLink 'https://parsec.app/downloads'; return
    }
    Log 'netplay: installing Parsec (winget)'
    $script:parsecProc = Start-Process -FilePath $wg -ArgumentList @('install', '--id', 'Parsec.Parsec', '-e', '--silent', '--scope', 'user', '--accept-package-agreements', '--accept-source-agreements') -WindowStyle Hidden -PassThru
    Enter-Working 'installing Parsec (a minute or two)'
    $script:parsecTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:parsecTimer.Interval = [TimeSpan]::FromSeconds(1)
    $script:parsecTimer.Add_Tick({
        try { if (-not $script:parsecProc.HasExited) { return } } catch { }
        $script:parsecTimer.Stop(); Exit-Working
        $ok = ((Get-ParsecExe) -ne '')
        Log ('netplay: Parsec install ' + $(if ($ok) { 'done' } else { 'did not finish (exit ' + $script:parsecProc.ExitCode + ')' }))
        if ($ok) { [void](Show-Choice $WizardName "Parsec is installed.`n`nPress Open Parsec and make your free account (once). Then How to play shows the rest." @('OK')) }
        else { [void](Show-Choice $WizardName "Parsec did not finish installing.`n`nIts download page opens next; run what it downloads." @('OK')); Open-NetplayLink 'https://parsec.app/downloads' }
        Render-Netplay
    })
    $script:parsecTimer.Start()
}

# ===========================================================================
#  CONSOLE FILES (NAND)                                            (2026-11-30)
# ===========================================================================
#  Steven: "add a place somewhere in the wizard that mentions what requires
#  NANDs to function, and allow you to click there to add one." One window:
#  what a NAND is, what on this setup uses one, whether it is here, and a
#  button to add it. Opened from the Netplay cards and the Wii Menu section.
function Get-CemuDataDir {
    $p = Join-Path $Root 'emulators\cemu\portable'
    if (Test-Path -LiteralPath $p) { return $p }
    return (Join-Path $Root 'emulators\cemu')
}
function Test-WiiUConsoleFiles { $d = Get-CemuDataDir; return ((Test-Path -LiteralPath (Join-Path $d 'otp.bin')) -and (Test-Path -LiteralPath (Join-Path $d 'seeprom.bin'))) }
function Test-WiiConsoleFiles { try { . (Join-Path $ScriptsDir 'WiiMenu.ps1'); return [bool](Test-WiiMenuInstalled $Root) } catch { return $false } }
function Add-WiiUConsoleFiles {
    if (Test-ProgramRunning @('Cemu')) { [void](Show-Choice $WizardName 'Cemu is open. Close the Wii U game first, then try again.' @('OK')); return }
    try {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Pick otp.bin and seeprom.bin from your Wii U (hold Ctrl to pick both)'
        $dlg.Filter = 'Wii U console files (otp.bin, seeprom.bin)|otp.bin;seeprom.bin|All files (*.*)|*.*'
        $dlg.Multiselect = $true
        $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
        if (-not $dlg.ShowDialog()) { return }
        $files = @($dlg.FileNames)
    } catch { return }
    $d = Get-CemuDataDir; $got = @()
    foreach ($f in $files) {
        $n = [System.IO.Path]::GetFileName($f).ToLower()
        if (@('otp.bin', 'seeprom.bin') -notcontains $n) { continue }
        $len = (Get-Item -LiteralPath $f).Length
        if (($n -eq 'otp.bin' -and $len -ne 1024) -or ($n -eq 'seeprom.bin' -and $len -ne 512)) { [void](Show-Choice $WizardName ("{0} is not the right size for a Wii U file ({1} bytes), so it was left out." -f $n, $len) @('OK')); continue }
        try { Copy-Item -LiteralPath $f -Destination (Join-Path $d $n) -Force; $got += $n } catch { Log ('nand: wii u copy - ' + $_.Exception.Message) }
    }
    Log ('nand: wii u files added: ' + ($got -join ', '))
    if (Test-WiiUConsoleFiles) { [void](Show-Choice $WizardName "Both Wii U files are in.`n`nLast step, once: in Cemu, Options > General settings > Account, pick your account and set Network Service to Pretendo." @('OK')) }
    elseif ($got.Count -gt 0) { [void](Show-Choice $WizardName ("Added {0}. The other one is still needed." -f ($got -join ' and ')) @('OK')) }
}
function Show-NandWindow {
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = 'Console files (NAND)'; $w.Width = 660; $w.SizeToContent = 'Height'; $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    try { Set-WizardIcon $w } catch { }
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    $hd = New-Object System.Windows.Controls.StackPanel; $hd.Orientation = 'Horizontal'
    $g0 = New-Glyph 'E8F1' 20 '#FFE5B83B'; $g0.Margin = '0,0,10,0'; [void]$hd.Children.Add($g0)
    [void]$hd.Children.Add((New-Text 'Console files (NAND)' $ColText 18 $true))
    [void]$sp.Children.Add($hd)
    $it = New-Text 'A NAND is a copy of a console''s own built-in memory: its system software, its settings, and the ID that makes it that one console. A few things here only work with the files from a console you own, because Nintendo''s software cannot come with the wizard and online services only let real consoles in. Each person needs their own: two people online with the same one at the same time can get them both blocked.' $ColDim 13
    $it.TextWrapping = 'Wrap'; $it.Margin = '0,8,0,6'
    [void]$sp.Children.Add($it)
    $rows = @(
        @{ Title = 'Wii (Dolphin)'; Uses = 'Wii Menu when a Wii game starts, and Wiimmfi online with strangers.'; Have = (Test-WiiConsoleFiles); How = 'From a Wii with the Homebrew Channel: BootMii makes nand.bin and keys.bin. A Wii U''s Wii mode works too.'
           Buttons = @(@('I have nand.bin...', { $script:nandWin.Close(); Invoke-WiiMenuNandBin }), @('A Dolphin Wii folder...', { $script:nandWin.Close(); Invoke-WiiMenuImport })) },
        @{ Title = 'Wii U (Cemu)'; Uses = 'Online on Pretendo: Mario Kart 8, Splatoon and more.'; Have = (Test-WiiUConsoleFiles); How = 'From a Wii U with Aroma: the dumping tool saves otp.bin and seeprom.bin.'
           Buttons = @(,@('Add otp.bin and seeprom.bin...', { $script:nandWin.Close(); Add-WiiUConsoleFiles })) }   # the leading comma keeps a one-button list a list
    )
    foreach ($r in $rows) {
        $card = New-Object System.Windows.Controls.Border
        $card.Background = (New-Brush $ColPanel); $card.CornerRadius = '6'; $card.Padding = '14,10'; $card.Margin = '0,10,0,0'
        $cs = New-Object System.Windows.Controls.StackPanel
        $top = New-Object System.Windows.Controls.StackPanel; $top.Orientation = 'Horizontal'
        [void]$top.Children.Add((New-Text $r.Title $ColText 15 $true))
        $bd = New-Object System.Windows.Controls.Border; $bd.CornerRadius = '3'; $bd.Padding = '6,1'; $bd.Margin = '10,2,0,0'
        $bd.Background = (New-Brush $(if ($r.Have) { $ColOnline } else { '#FF555560' }))
        $bd.Child = (New-Text $(if ($r.Have) { 'ADDED' } else { 'NOT ADDED' }) '#FF111116' 11 $true)
        [void]$top.Children.Add($bd)
        [void]$cs.Children.Add($top)
        $u = New-Text ('Used for: ' + $r.Uses) $ColText 13; $u.TextWrapping = 'Wrap'; $u.Margin = '0,4,0,0'; [void]$cs.Children.Add($u)
        $h = New-Text ('Where it comes from: ' + $r.How) $ColDim 12; $h.TextWrapping = 'Wrap'; $h.Margin = '0,2,0,0'; [void]$cs.Children.Add($h)
        $br = New-Object System.Windows.Controls.StackPanel; $br.Orientation = 'Horizontal'; $br.Margin = '0,8,0,0'
        foreach ($b0 in $r.Buttons) { $b = New-Object System.Windows.Controls.Button; $b.Content = $b0[0]; $b.Padding = '12,4'; $b.Margin = '0,0,8,0'; $b.Add_Click($b0[1]); [void]$br.Children.Add($b) }
        [void]$cs.Children.Add($br)
        $card.Child = $cs
        [void]$sp.Children.Add($card)
    }
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'Close'; $ok.Padding = '18,6'; $ok.HorizontalAlignment = 'Right'; $ok.Margin = '0,16,0,0'
    $ok.Add_Click({ $script:nandWin.Close() })
    [void]$sp.Children.Add($ok)
    $w.Content = $sp
    $script:nandWin = $w
    [void]$w.ShowDialog()
    try { if ($null -ne $script:netplayPanel) { Render-Netplay } } catch { }
}

function Get-NetplayJoinHint([string]$System) {
    switch -regex ($System) {
        '^(nes|snes|n64|gb|gbc|gba|megadrive|genesis|mastersystem|pcengine|fbneo|mame|psx)$' { return 'How to join: open RetroBat, press the NETPLAY GAMES button on the console list, and pick their room once they host it.' }
        '^(gamecube|wii)$' { return 'How to join: press "Open Dolphin for netplay" below, then Tools > Start NetPlay > Connect, and type the code from their note.' }
        '^(ps3)$'          { return 'How to join: in RPCS3 they are an RPCN friend (Configuration > RPCN > Friends); join from the game''s own online menu.' }
        '^(3ds)$'          { return 'How to join: open Azahar below, Multiplayer > Direct Connect, with their address.' }
        '^(steam)$'        { return 'How to join: they send a Remote Play Together invite from Steam. Accept it in Steam.' }
        '^$'               { return 'How to join: ask them which game, then use the card for that console below.' }
        default            { return 'How to join: Parsec, below. They share a link from Parsec and you click it.' }
    }
}

function Render-Netplay {
    $panel = $script:netplayPanel
    if ($null -eq $panel) { return }
    $panel.Children.Clear()
    if (-not $script:netplayOk) {
        [void]$panel.Children.Add((New-Text 'Program\scripts\NetplayEngine.ps1 is missing, so this tab is empty.' $ColDim 14))
        return
    }
    $intro = New-Text 'Play with friends who are not in the room. Everyone needs this wizard (the same games and the same emulators are what keep two computers in step). Lowest lag first.' $ColText 14
    $intro.TextWrapping = 'Wrap'
    [void]$panel.Children.Add($intro)

    # Play-together invites (2026-10-12): the same strip as the Profile tab,
    # plus how to join for the console the invite names.
    try {
        if ($script:socialOk) {
            $prof = Read-SocialProfile $Ws
            if ($null -ne $prof -and -not $prof.Guest) {
                $now = Get-SocialNowUtc
                $pl = @(Get-SocialPlayersNow)
                Add-SocialInviteStrip $panel $prof $pl $now
                foreach ($x in @(Get-SocialInvitesFor $prof $pl $now)) {
                    $how = Get-NetplayJoinHint $x.Invite.System
                    if ($how -ne '') { $ht = New-Text $how $ColDim 12; $ht.Margin = '12,4,0,0'; [void]$panel.Children.Add($ht) }
                }
            }
        }
    } catch { Log ("netplay: invites - {0}" -f $_.Exception.Message) }

    # --- the RetroBat settings ------------------------------------------------
    $s = Get-NetplaySettings $Root
    [void]$panel.Children.Add((New-SectionHeader 'Your netplay settings'))
    if (-not $s.Ok) {
        [void]$panel.Children.Add((New-Text 'RetroBat''s settings file could not be read.' $ColDim 13))
    }
    else {
        $want = Get-NetplayWantedName
        $nameRow = New-Object System.Windows.Controls.StackPanel; $nameRow.Orientation = 'Horizontal'
        [void]$nameRow.Children.Add((New-Text ('Name friends see:  ' + $s.Nickname) $ColText 13))
        if ($want -ne '' -and $want -ne $s.Nickname) {
            $ub = New-NetButton 'Use my profile name' { Set-NetplayFromTab @{ Nickname = (Get-NetplayWantedName) } }
            $ub.Margin = '12,0,0,0'; $ub.Padding = '8,1'
            [void]$nameRow.Children.Add($ub)
        }
        elseif ($want -eq '') {
            [void]$nameRow.Children.Add((New-Text '   (make a profile on the Social page and this follows it)' $ColDim 12))
        }
        [void]$panel.Children.Add($nameRow)

        # private / public: two buttons, the chosen one lit
        $rt = New-Object System.Windows.Controls.StackPanel; $rt.Orientation = 'Horizontal'; $rt.Margin = '0,10,0,0'
        [void]$rt.Children.Add((New-Text 'Rooms I host:  ' $ColText 13))
        foreach ($opt in @(@('Private', $true), @('Public', $false))) {
            $b = New-Object System.Windows.Controls.Button
            $b.Content = $opt[0]; $b.Padding = '12,3'; $b.FontSize = 13; $b.Margin = '0,0,6,0'; $b.Tag = $opt[1]
            if ([bool]$opt[1] -eq $s.Private) {
                $b.Background = (New-Brush '#FF2A3A2E'); $b.BorderBrush = (New-Brush '#FF2FA84F'); $b.BorderThickness = '2'
            }
            $b.Add_Click({ param($s2, $e2) Set-NetplayFromTab @{ Private = [bool]$s2.Tag } })
            [void]$rt.Children.Add($b)
        }
        [void]$panel.Children.Add($rt)
        $pd = $(if ($s.Private) { 'Private: only people with this wizard can join your rooms, and you can join theirs.' }
                else { 'Public: anybody with the same game can join. While this is on you can join public rooms only, so switch back to Private to join a friend''s.' })
        $pt = New-Text $pd $ColDim 12; $pt.TextWrapping = 'Wrap'; $pt.Margin = '0,4,0,0'
        [void]$panel.Children.Add($pt)

        $rc = New-Object System.Windows.Controls.CheckBox
        $rc.Content = 'Friends cannot join? Use a relay server (always connects, a little more lag)'
        $rc.IsChecked = ($s.Relay -ne ''); $rc.Foreground = (New-Brush $ColText); $rc.FontSize = 13; $rc.Margin = '0,10,0,0'
        $rc.Add_Click({ param($s2, $e2) Set-NetplayFromTab @{ Relay = [bool]$s2.IsChecked } })
        [void]$panel.Children.Add($rc)
        $rt2 = New-Text 'Off is direct, the lowest lag. Turn it on when the host''s internet will not let anyone in, which happens with some routers. It only matters for whoever hosts.' $ColDim 12
        $rt2.TextWrapping = 'Wrap'; $rt2.Margin = '22,2,0,0'
        [void]$panel.Children.Add($rt2)
        if (-not $s.Enabled) {
            $eb = New-NetButton 'Turn netplay on in RetroBat' { Set-NetplayFromTab @{ Enabled = $true } }
            $eb.Margin = '0,10,0,0'; $eb.HorizontalAlignment = 'Left'
            [void]$panel.Children.Add($eb)
        }
    }

    # --- one card per console --------------------------------------------------
    #  v2 (2026-11-30, Steven): games fold away with logos; no special set-ups
    #  here (a tag on the game says when it has its own online instead); "How to
    #  play" shows exactly what to press; launch buttons right on the card.
    [void]$panel.Children.Add((New-SectionHeader 'By console'))
    $script:netGamesCache = @{}   # read fresh each time the tab is drawn
    $playB = New-NetButton 'PLAY (opens RetroBat)' { Invoke-PlayButton }
    $raHow = New-NetButton 'How to play' { Show-NetSteps 'Arcade, NES, SNES, Genesis, N64 and PS1' @(
        'Both of you press PLAY, so RetroBat is open on both computers.',
        'Host: pick the game, press the button shown for GAME OPTIONS (bottom of the screen), then START A NETPLAY GAME and HOST A NETPLAY GAME. The game opens and waits.',
        'Friend: on the list of consoles, press the NETPLAY GAMES button shown along the bottom. Your friend''s room is in the list; pick it.',
        'Play. The host is player 1.') 'Each computer runs the game and only the buttons travel, so it feels almost like the same room.' @{ Text = 'The host ticks "Friends cannot join? Use a relay server" near the top of this page, then hosts again. That always connects, with a little more lag. Still nothing: both press PLAY again so you are on the same RetroBat version.' } }
    [void]$panel.Children.Add((New-NetCard 'Arcade, NES, SNES, Genesis, N64 and PS1' 'BEST - lowest lag' $ColOnline @(
        'Built into RetroBat. Each computer runs the game and only the buttons travel. Nothing to set up: both of you press PLAY.') @($playB, $raHow) (New-NetGameList @('fbneo', 'mame', 'nes', 'snes', 'megadrive', 'n64', 'psx'))))

    $dol = New-NetButton 'Open Dolphin for netplay' { Open-DolphinNetplay }
    $dolHow = New-NetButton 'How to play' { Show-NetSteps 'GameCube and Wii' @(
        'Both of you press "Open Dolphin for netplay" on this card (it fills in your name).',
        'Host: in Dolphin, Tools > Start NetPlay > Host tab. Pick the game and press Host. A code shows at the top: send it to your friend.',
        'Friend: Tools > Start NetPlay > Connect tab. Paste the code and press Connect.',
        'Host presses Start. Use controllers; real Wii Remotes cannot travel over netplay.') 'If a controller does nothing, start any GameCube game from RetroBat once and quit, then try again.' }
    [void]$panel.Children.Add((New-NetCard 'GameCube and Wii' 'GREAT' $ColOnline @(
        'Dolphin''s own netplay, in Dolphin''s window (RetroBat cannot start it). One button opens it ready to go.') @($dol, $dolHow) (New-NetGameList @('gamecube', 'wii'))))

    # Wii and DS online with strangers (Wiimmfi). Wii honestly needs a console's NAND.
    $wfHow = New-NetButton 'How to play' { Show-NetSteps 'Wii and DS online (Wiimmfi)' @(
        'DS: start the game in RetroBat, open its Nintendo WFC Settings, make a connection, set Auto-obtain DNS to No and the Primary DNS to 167.235.229.36. Then go online from the game''s menu.',
        'Wii: Wiimmfi only lets in real consoles, so each player needs the NAND from their own Wii or Wii U (vWii). Put it in Dolphin once: Tools > Manage NAND > Import BootMii NAND Backup.',
        'Wii, after that: the game is patched for Wiimmfi as it starts (being set up), then go online from the game''s own menu.') 'Games tagged Wiimmfi in the lists below have players online. Wiimmfi is fan-run and free.' }
    $wiiHave = Test-WiiConsoleFiles
    $wfN = New-NetButton $(if ($wiiHave) { 'Wii NAND added' } else { 'Wii NAND file still needed' }) { Show-NandWindow }
    [void]$panel.Children.Add((New-NetCard 'Wii and DS online, with strangers' $(if ($wiiHave) { 'WIIMMFI' } else { 'WII NAND STILL NEEDED' }) $ColAway @(
        'Real online races and battles: Mario Kart Wii and DS, Smash Bros. Brawl, Pokemon trades. DS works with one setting in the game; Wii needs the NAND from your own console. To play Wii games with friends you know, the GameCube and Wii card above needs nothing.') @($wfHow, $wfN) (New-NetGameList @('nds') 'DS games for two or more')))

    # 3DS: kept, but the handhelds are really for a real 3DS.
    $az = New-NetButton 'Open Azahar' { Open-NetplayProgram (Get-AzaharExe $Root) 'Azahar' }
    $azHow = New-NetButton 'How to play' { Show-NetSteps '3DS' @(
        'Both of you press Open Azahar on this card.',
        'Host: Multiplayer > Host Room, give it a name, press Host Room.',
        'Friend: Multiplayer > Direct Connect, type the host''s address, press Connect.',
        'Start the game and use its local wireless (download play, trades, races).') '' @{ Text = 'The host''s router has to let friends in: port 24872 (UDP) opened ("port forwarding") to the host''s computer. Each router does it a little differently; this page finds yours.'; Link = 'https://portforward.com/router.htm'; LinkText = 'Router help (opens a web page)' } }
    [void]$panel.Children.Add((New-NetCard '3DS' 'EXPERIMENTAL' $ColAway @(
        'Azahar links 3DS games the way local wireless did. Best on a real 3DS; here when you want it.') @($az, $azHow) (New-NetGameList @('3ds'))))

    # PS3: RPCS3's own online service, RPCN
    $rx = ''
    try { $rx = Get-Rpcs3Exe $Root } catch { }
    $psB = @()
    $psL = @('RPCS3 has its own free online service, RPCN: over 100 PS3 games play online again.')
    $fwS = Get-Ps3FirmwareStatus
    $psL += $(switch ($fwS.State) { 'ready' { 'PS3 firmware: in place (bios\PS3UPDAT.PUP). The first PS3 game installs it.' } 'downloading' { 'PS3 firmware: downloading from Sony in the background...' } 'failed' { 'PS3 firmware: could not download (' + $fwS.Why + '). Try again below.' } default { 'PS3 firmware: comes from Sony the first time this setup has PS3 games.' } })
    if ($rx -eq '') {
        $psL += 'RPCS3 is not on this drive yet; it comes with the PS3 set-up.'
    } else {
        $on = $false
        try { $on = Get-Rpcs3Online $Root } catch { }
        if (-not $on) {
            $psB += (New-NetButton 'Switch RPCS3 to RPCN' {
                if (Test-ProgramRunning @('rpcs3')) { [void](Show-Choice $WizardName 'RPCS3 is open. Close the PS3 game first, then press this again.' @('OK')); return }
                $msg = ''
                try { $msg = Set-Rpcs3Online $Root $Ws } catch { $msg = 'Could not change RPCS3: ' + $_.Exception.Message }
                Log ('netplay: ' + $msg)
                [void](Show-Choice $WizardName $msg @('OK'))
                Render-Netplay
            })
        }
        $psB += (New-NetButton 'Open RPCS3' { Open-NetplayProgram (Get-Rpcs3Exe $Root) 'RPCS3' })
        $psB += (New-NetButton 'How to play' { Show-NetSteps 'PS3 online (RPCN)' @(
            'Once: press Open RPCS3, then Configuration > RPCN > Create Account. Confirm the email it sends.',
            'Add friends there too (Configuration > RPCN > Friends) by their RPCN name.',
            'Play: start the game from RetroBat as usual and use the game''s own online menu.') 'The RPCN page lists which games play online.' })
    }
    if ($fwS.State -eq 'failed' -or $fwS.State -eq 'none') { $psB += (New-NetButton 'Get the PS3 firmware' { Start-Ps3FirmwareFetch -Force; Start-Sleep -Milliseconds 600; Render-Netplay }) }
    $psB += (New-NetButton 'Games that work online' { Open-NetplayLink 'https://rpcs3.net/rpcn' })
    [void]$panel.Children.Add((New-NetCard 'PS3 online' $(if ($rx -eq '') { 'NOT SET UP YET' } else { 'GOOD - real online' }) $(if ($rx -eq '') { '#FF555560' } else { $ColOnline }) $psL $psB (New-NetGameList @('ps3'))))

    # Steam: only where Steam is connected here (they will know Steam already)
    $steamOn = $false
    if ($script:steamOk) { try { $steamOn = [bool](Get-SteamProfileState -Root $Root).Connected } catch { } }
    if ($steamOn) {
        [void]$panel.Children.Add((New-NetCard 'Steam games' 'REMOTE PLAY TOGETHER' $ColOnline @(
            'In a Steam game: Shift+Tab, right-click a friend, Remote Play Together. Friends do not need to own the game.') @()))
    }

    # Parsec: found, or installed for them
    $pex = ''
    try { $pex = Get-ParsecExe } catch { }
    $pbs = @()
    if ($pex -ne '') {
        $pbs += (New-NetButton 'Open Parsec' { Open-NetplayProgram (Get-ParsecExe) 'Parsec' })
        $pbs += (New-NetButton 'How to play' { Show-NetSteps 'Parsec' @(
            'Once: open Parsec and make a free account (or sign in).',
            'Host: start the game from RetroBat. In Parsec, press Share (the arrow at the top), then Copy Link, and send the link to your friend.',
            'Friend: click the link. Parsec opens on their computer showing your screen; their controller works as player 2.',
            'Host: accept them when Parsec asks. Play.') 'Works with any game; a little more lag than real netplay.' })
        $pl0 = 'Parsec is installed here.'
    } else {
        $pbs += (New-NetButton 'Install Parsec for me' { Install-ParsecForMe })
        $pl0 = 'Parsec is not on this computer yet. One button installs it (free, about a minute).'
    }
    [void]$panel.Children.Add((New-NetCard 'PS2, Xbox, Xbox 360, Wii U, Dreamcast and anything else' 'PARSEC - share a screen' $ColPlaying @(
        'One person runs the game, friends see their screen and use their own controllers.', $pl0) $pbs (New-NetGameList @('ps2', 'xbox', 'xbox360', 'wiiu', 'dreamcast'))))

    $wuHave = Test-WiiUConsoleFiles
    $wuN = New-NetButton $(if ($wuHave) { 'Wii U NAND files added' } else { 'Wii U NAND files still needed' }) { Show-NandWindow }
    $pr = New-NetButton 'About Pretendo' { Open-NetplayLink 'https://pretendo.network' }
    [void]$panel.Children.Add((New-NetCard 'Wii U online' $(if ($wuHave) { 'PRETENDO' } else { 'WII U NAND FILES STILL NEEDED' }) $(if ($wuHave) { $ColOnline } else { $ColAway }) @(
        'Mario Kart 8, Splatoon and more online again through Pretendo, in Cemu. Needs two files from your own Wii U and a free Pretendo account. Without them, use Parsec above.') @($wuN, $pr) (New-NetGameList @('wiiu') 'Wii U games for two or more')))
}

# ===========================================================================
#  THE PROFILE TAB                                               (2026-10-10)
# ===========================================================================
#  Who is using this drive, their friends, and what everybody is playing.
#  The engine is scripts\SocialEngine.ps1; the background half (check-ins,
#  popups) is scripts\Social-Helper.ps1.
#
#  THE TAB NEVER WAITS ON THE NETWORK to draw. It draws from the last list
#  that arrived (social\cache\players.json) at once, and fetches a fresh one
#  in a second runspace, redrawing when it lands.
#
#  CHANGES ARE WRITTEN TO profile\profile.ini ONLY. The helper notices the
#  file change within ten seconds and sends it, so a click here never hangs
#  on GitHub. The one exception is making a profile: the name has to be
#  checked against everybody else's first, and a custom picture uploaded.
#
#  IT CAN NEVER BE THE PROBLEM. No SocialEngine.ps1, no token, no internet:
#  the tab says so in a line and everything else works as before.
# ---------------------------------------------------------------------------
$script:socialPs     = $null
$script:socialBeat   = $null
$script:noFfmpeg     = $false
$script:socialHandle = $null
$script:socialTimer  = $null
$script:socialFetched = $null
$script:socialNote   = ''
$script:socialSearch = ''
$script:AvatarIcons  = @('nes', 'snes', 'n64', 'gamecube', 'wiiremote', 'gamepad', 'switch', 'gameboy', 'gba', 'ds',
                         'xbox', 'xboxone', 'xboxseries', 'playstation', 'ps4', 'ps5', 'pad', 'mouse',
                         'gbc', '3ds', 'arcade', 'dreamcast', 'dreamcastpad', 'genesis', 'genesispad')
$ColOnline = '#FF2FA84F'; $ColAway = '#FFE5B83B'; $ColBusy = '#FFE0524D'; $ColPlaying = '#FF6C8CFF'

function Get-SocialDotColour([string]$Kind) {
    switch ($Kind) {
        'playing' { return $ColPlaying }
        'online'  { return $ColOnline }
        'away'    { return $ColAway }
        'busy'    { return $ColBusy }
        default   { return '#FF555560' }
    }
}

# A small picture from Windows' own icon font (Segoe MDL2 Assets, on every
# Windows 10 and 11). Codes: E70F pencil, E898 upload, E896 download, EA18
# shield. ASCII-only files cannot hold the characters, so they are built here.
function New-Glyph([string]$Code, [double]$Size, [string]$Colour = '') {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = [string][char][Convert]::ToInt32($Code, 16)
    $t.FontFamily = New-Object System.Windows.Media.FontFamily('Segoe MDL2 Assets')
    $t.FontSize = $Size; $t.VerticalAlignment = 'Center'
    if ($Colour -ne '') { $t.Foreground = (New-Brush $Colour) }
    return $t
}

# A section header with an icon in front.
function New-IconHeader([string]$Code, [string]$Text) {
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'; $sp.Margin = '0,18,0,4'
    $g = New-Glyph $Code 16 $ColText; $g.Margin = '0,0,8,0'
    [void]$sp.Children.Add($g)
    $t = New-Text $Text $ColText 15 $true
    [void]$sp.Children.Add($t)
    return $sp
}

# The little pencil that opens an edit window.
function New-PencilButton([scriptblock]$OnClick, [string]$Tip) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = (New-Glyph 'E70F' 12 $ColDim)
    $b.Padding = '5,3'; $b.Margin = '6,0,0,0'; $b.VerticalAlignment = 'Center'; $b.Cursor = 'Hand'
    $b.Background = (New-Brush '#00000000'); $b.BorderThickness = '0'; $b.ToolTip = $Tip
    $b.Add_Click($OnClick)
    return $b
}

# $Tag is deliberately NOT typed. It was [string] until 2026-10-11, which
# quietly turned a report handed to the Read button into the words
# "@{Number=...}", so Read opened an empty window and Done did nothing.
function New-SocialButton([string]$Text, [scriptblock]$OnClick, $Tag = '') {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $Text; $b.Padding = '10,3'; $b.FontSize = 13; $b.Margin = '6,0,0,0'
    $b.VerticalAlignment = 'Center'; $b.Tag = $Tag
    $b.Add_Click($OnClick)
    return $b
}

# ---------------------------------------------------------------------------
#  Messages from an admin (2026-11-30, v2). Steven: "give them the opportunity
#  to thumbs up or respond to me ... messages to be something that the PLAY
#  button will stall at ... a notification icon so they will think to go look."
# ---------------------------------------------------------------------------
function Get-UnreadAdminMessages {
    try {
        if (-not $script:socialOk) { return @() }
        $prof = Read-SocialProfile $Ws
        if ($null -eq $prof -or $prof.Guest) { return @() }
        return @(Get-SocialMessagesFor $prof (Get-SocialCachedExtras $Ws) | Where-Object { -not (Test-SocialMessageSeen $Ws $_.Id 'read') })
    } catch { return @() }
}
# Returns 'play' or 'cancel' at PLAY, '' otherwise.
function Show-MessagesWindow([bool]$AtPlay = $false) {
    $msgs = @(Get-UnreadAdminMessages)
    if ($msgs.Count -eq 0) { return $(if ($AtPlay) { 'play' } else { '' }) }
    $prof = Read-SocialProfile $Ws
    $players = @(); try { $players = @(Get-SocialPlayersNow) } catch { }
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = 'Messages'; $w.Width = 620; $w.SizeToContent = 'Height'; $w.MaxHeight = 760
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    try { Set-WizardIcon $w } catch { }
    $script:msgAnswer = 'cancel'
    $outer = New-Object System.Windows.Controls.StackPanel; $outer.Margin = '22'
    $hdr = New-Object System.Windows.Controls.StackPanel; $hdr.Orientation = 'Horizontal'; $hdr.Margin = '0,0,0,12'
    $bg = New-Glyph 'E7ED' 20 '#FFE5B83B'; $bg.Margin = '0,0,10,0'; [void]$hdr.Children.Add($bg)
    [void]$hdr.Children.Add((New-Text $(if ($msgs.Count -eq 1) { 'A message for you' } else { "$($msgs.Count) messages for you" }) $ColText 18 $true))
    [void]$outer.Children.Add($hdr)
    $list = New-Object System.Windows.Controls.StackPanel
    foreach ($m in $msgs) {
        $fromP = @($players | Where-Object { $null -ne $_ -and $_.Id -eq $m.From }) | Select-Object -First 1
        $card = New-Object System.Windows.Controls.Border
        $card.Background = (New-Brush '#FF2E2A1E'); $card.BorderBrush = (New-Brush '#FFE5B83B'); $card.BorderThickness = '1'; $card.CornerRadius = '6'; $card.Padding = '14,10'; $card.Margin = '0,0,0,10'
        $sp = New-Object System.Windows.Controls.StackPanel
        $top = New-Object System.Windows.Controls.StackPanel; $top.Orientation = 'Horizontal'
        if ($null -ne $fromP) { try { [void]$top.Children.Add((New-SocialAvatar $fromP 26)) } catch { } }
        $when = $(if ($null -ne $m.When) { '   ' + $m.When.ToLocalTime().ToString('MMM d, h:mm tt') } else { '' })
        [void]$top.Children.Add((New-Text ('From ' + $(if ($null -ne $fromP) { $fromP.Username } else { 'an admin' }) + $when) '#FFE5B83B' 13 $true))
        [void]$sp.Children.Add($top)
        $tx = New-Text ([string]$m.Text) $ColText 15; $tx.TextWrapping = 'Wrap'; $tx.Margin = '0,6,0,8'
        [void]$sp.Children.Add($tx)
        $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
        $note = New-Text '' $ColDim 12; $note.VerticalAlignment = 'Center'; $note.Margin = '10,0,0,0'
        $mk = { param($label, $kind) $b = New-SocialButton $label { param($s2, $e2)
                $t = $s2.Tag; $txt = ''
                if ($t.Kind -eq 'text') { $txt = (Show-TextInput 'Answer' 'Your answer (a few words):' '').Trim(); if ($txt -eq '') { return } }
                if ($t.Kind -ne 'read') {
                    Enter-Working 'sending your answer'
                    $ok = $false; try { $ok = Send-SocialMessageReply $Ws (Read-SocialProfile $Ws) ([string]$t.Msg.Id) $t.Kind $txt } catch { } finally { Exit-Working }
                    if (-not $ok) { $t.Note.Text = 'Could not send it. Try again in a minute.'; return }
                }
                Add-SocialMessageSeen $Ws ([string]$t.Msg.Id) 'read'
                $t.Note.Text = $(if ($t.Kind -eq 'up') { 'Sent ' + [char]::ConvertFromUtf32(0x1F44D) } elseif ($t.Kind -eq 'text') { 'Answer sent.' } else { 'Done.' })
                foreach ($c in $t.Row.Children) { if ($c -is [System.Windows.Controls.Button]) { $c.IsEnabled = $false } }
                Update-MessageBell
            } ([pscustomobject]@{ Kind = $kind; Msg = $m; Note = $note; Row = $row })
            $b.Margin = '0,0,8,0'; return $b }
        [void]$row.Children.Add((& $mk ([char]::ConvertFromUtf32(0x1F44D)) 'up'))
        [void]$row.Children.Add((& $mk 'Answer...' 'text'))
        [void]$row.Children.Add($note)
        [void]$sp.Children.Add($row)
        $card.Child = $sp
        [void]$list.Children.Add($card)
    }
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'; $sv.MaxHeight = 560; $sv.Content = $list
    [void]$outer.Children.Add($sv)
    $btns = New-Object System.Windows.Controls.StackPanel; $btns.Orientation = 'Horizontal'; $btns.HorizontalAlignment = 'Right'; $btns.Margin = '0,6,0,0'
    if ($AtPlay) {
        $pb = New-SocialButton 'PLAY' { $script:msgAnswer = 'play'; $script:msgWin.Close() }; $pb.FontWeight = 'Bold'; $pb.Padding = '20,6'
        $lb = New-SocialButton 'Read later, PLAY' { $script:msgAnswer = 'play'; $script:msgWin.Close() }
        $cb = New-SocialButton 'Cancel' { $script:msgAnswer = 'cancel'; $script:msgWin.Close() }
        foreach ($x in @($lb, $cb, $pb)) { [void]$btns.Children.Add($x) }
    } else {
        $cb = New-SocialButton 'Close' { $script:msgWin.Close() }; $cb.Padding = '18,6'
        [void]$btns.Children.Add($cb)
    }
    [void]$outer.Children.Add($btns)
    $w.Content = $outer
    $script:msgWin = $w
    [void]$w.ShowDialog()
    Update-MessageBell
    try { if ($null -ne $script:socialPanel) { Render-Social } } catch { }
    return $(if ($AtPlay) { $script:msgAnswer } else { '' })
}
# The bell in the title bar: shows only when something is waiting, with how many.
function Update-MessageBell {
    try {
        if ($null -eq $script:tbBell) { return }
        $n = @(Get-UnreadAdminMessages).Count
        $script:tbBellCount.Text = $(if ($n -gt 9) { '9+' } else { [string]$n })
        $script:tbBell.Visibility = $(if ($n -gt 0) { 'Visible' } else { 'Collapsed' })
        $script:tbBell.ToolTip = $(if ($n -eq 1) { 'A message for you' } else { "$n messages for you" })
    } catch { }
}

# A person's picture: a pixel icon from wizard\profile-<name>.png, or their
# own picture (this drive's own from profile\avatar.png, a friend's from the
# cache). Nothing at all when neither can be found.
function New-SocialAvatar($Player, [int]$Size, [bool]$Mine = $false) {
    $img = New-Object System.Windows.Controls.Image
    $img.Width = $Size; $img.Height = $Size; $img.Margin = '0,0,10,0'; $img.VerticalAlignment = 'Center'
    try {
        $path = ''
        $av = [string]$Player.Avatar
        if ($av -like 'custom:*') {
            if ($Mine) { $path = (Get-SocialPaths $Ws).Avatar }
            else {
                $P = Get-SocialPaths $Ws
                $tagPart = $av.Substring(7)
                $path = Join-SocialPath (Join-SocialPath $P.Cache 'avatars') ($Player.Id + '-' + $tagPart + '.png')
            }
        }
        else {
            # 'wiimote' was the old, broken Wii Remote (gone 2026-10-14); the
            # new one is 'wiiremote'.
            $path = Join-Path $WizardDir ('profile-' + (($av -replace '^icon:', '') -replace '^wiimote$', 'wiiremote') + '.png')
            [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
        }
        $bmp = Get-PixelBitmap $path
        if ($null -ne $bmp) { $img.Source = $bmp }
    } catch { }
    return $img
}

function Get-SocialPlayersNow {
    if ($null -ne $script:socialFetched) { return @($script:socialFetched) }
    try { return @(Get-SocialCachedPlayers $Ws) } catch { return @() }
}

# --- the background fetch ---------------------------------------------------
function Start-SocialFetch {
    if (-not $script:socialOk) { return }
    if ($null -ne $script:socialHandle) { return }
    $prof = $null
    try { $prof = Read-SocialProfile $Ws } catch { }
    if ($null -eq $prof -or $prof.Guest) { return }
    try {
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        try { $iss.ExecutionPolicy = 'Bypass' } catch { }
        $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($iss)
        $rs.Open()
        $ps = [System.Management.Automation.PowerShell]::Create()
        $ps.Runspace = $rs
        # Custom pictures are fetched here too, once per change, so the list
        # can show them from the cache without waiting.
        [void]$ps.AddScript('param($lib, $ws) . $lib; $r = Get-SocialPlayers $ws; if ($r.Ok) { foreach ($p in @($r.Players)) { if ($p.Avatar -like ''custom:*'') { [void](Get-SocialAvatarFile $ws $p) } }; ''ok'' } else { $r.Message }')
        [void]$ps.AddArgument($script:socialLib)
        [void]$ps.AddArgument($Ws)
        $script:socialPs = $ps
        $script:socialHandle = $ps.BeginInvoke()
        $script:socialTicks = 0
        if ($null -eq $script:socialTimer) {
            $script:socialTimer = New-Object System.Windows.Threading.DispatcherTimer
            $script:socialTimer.Interval = [TimeSpan]::FromMilliseconds(600)
            $script:socialTimer.Add_Tick({ Invoke-SocialFetchTick })
        }
        $script:socialTimer.Start()
    }
    catch {
        Log ("profile: could not start a fetch - {0}" -f $_.Exception.Message)
        $script:socialHandle = $null
    }
}

function Invoke-SocialFetchTick {
    try {
        $script:socialTicks++
        if ($null -eq $script:socialHandle) { $script:socialTimer.Stop(); return }
        if (-not $script:socialHandle.IsCompleted) {
            if ($script:socialTicks -gt 100) { $script:socialTimer.Stop(); $script:socialNote = 'No answer from GitHub.'; $script:socialHandle = $null; Render-Social }
            return
        }
        $script:socialTimer.Stop()
        $out = ''
        try { $out = [string](@($script:socialPs.EndInvoke($script:socialHandle)) -join '') } catch { $out = $_.Exception.Message }
        try { $script:socialPs.Runspace.Dispose(); $script:socialPs.Dispose() } catch { }
        $script:socialPs = $null; $script:socialHandle = $null
        if ($out -eq 'ok') {
            $script:socialFetched = @(Get-SocialCachedPlayers $Ws)
            $script:socialNote = 'Updated ' + (Get-Date -Format 'h:mm tt') + '.'
            $ex = Get-SocialCachedExtras $Ws
            $n = ''
            try { $n = Update-SocialFromOnline $Ws $script:socialFetched $ex } catch { Log "profile: online sync - $_" }
            if ($n -ne '') { $script:socialNote = $n; Log ("profile: " + $n) }
            Sync-AdminTab $ex
            # (2026-11-30) a fresh list: the bell, and the Admin page (Restore shows up straight away)
            Update-MessageBell
            try { if ($null -ne $script:adminPanel -and $script:adminPanel.IsVisible) { Render-Admin } } catch { }
        }
        else { $script:socialNote = $(if ($out) { $out } else { 'Could not reach GitHub.' }) + ' Showing the last list.' }
        Render-Social
    }
    catch { Log ("profile tick: {0}" -f $_.Exception.Message) }
}

# When the window opens: start the helper (only one ever runs), keep it told
# that the wizard is open, fetch now and every two minutes.
# The helper's Join button, with the wizard already open: it writes
# social\goto.txt and the open window turns to that tab (2026-10-12).
function Start-GotoWatch {
    if ($null -ne $script:gotoTimer) { return }
    try {
        $script:gotoTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:gotoTimer.Interval = [TimeSpan]::FromMilliseconds(1500)
        $script:gotoTimer.Add_Tick({
            try {
                $f = Join-Path $Ws 'Cache\social\goto.txt'
                if (-not (Test-Path -LiteralPath $f)) { return }
                $t = ([System.IO.File]::ReadAllText($f)).Trim().ToLower()
                Remove-Item -LiteralPath $f -Force
                $ti = Get-TabIndex $t
                if ($ti -gt 0) {
                    Start-SocialFetch
                    Render-Netplay
                    $script:tabs.SelectedIndex = $ti
                    if ($script:win.WindowState -eq 'Minimized') { $script:win.WindowState = 'Normal' }
                    $script:win.Activate()
                }
            } catch { }
        })
        $script:gotoTimer.Start()
    } catch { }
}

function Start-SocialSession {
    # (3.3) box art for games with none, looked for in the background as the
    # wizard opens (at most once a day), so it is usually ready by PLAY
    if ($script:autoArtOk) { try { if (Start-AutoArt $Root $Ws) { Log 'box art: looking for games with no pictures' } } catch { } }
    if (-not $script:socialOk) { return }
    Start-GotoWatch
    $prof = $null
    try { $prof = Read-SocialProfile $Ws } catch { }
    if ($null -eq $prof -or $prof.Guest) { return }
    Start-SocialHelper
    Start-SocialFetch
    if ($null -ne $script:socialBeat) { return }   # already ticking (first-run setup started it)
    try {
        $script:socialBeat = New-Object System.Windows.Threading.DispatcherTimer
        $script:socialBeat.Interval = [TimeSpan]::FromSeconds(60)
        $script:socialBeatCount = 0
        $script:socialBeat.Add_Tick({
            try {
                Set-SocialAlive
                $script:socialBeatCount++
                if ($script:socialBeatCount % 2 -eq 0) { Start-SocialFetch }
            } catch { }
        })
        $script:socialBeat.Start()
    } catch { }
}

function Set-SocialAlive {
    try {
        $P = Get-SocialPaths $Ws
        New-SocialDir $P.SocialDir
        [System.IO.File]::WriteAllText((Join-Path $P.SocialDir 'wizard-alive.txt'), (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    } catch { }
}

function Start-SocialHelper {
    try {
        Set-SocialAlive
        $helper = Join-Path $ScriptsDir 'Social-Helper.ps1'
        if (-not (Test-Path -LiteralPath $helper)) { return }
        # (2026-11-30) A helper started before the social code was updated keeps the
        # old code (and wrote the players list without messages or deleted profiles).
        # Older than the code: it is stopped here, and the new one below takes over.
        try {
            $newest = @($helper, (Join-Path $ScriptsDir 'SocialEngine.ps1') | ForEach-Object { (Get-Item -LiteralPath $_).LastWriteTime } | Sort-Object -Descending)[0]
            foreach ($hp in @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { [string]$_.CommandLine -like '*Social-Helper.ps1*' })) {
                if ($null -ne $hp.CreationDate -and $hp.CreationDate -lt $newest) {
                    Stop-Process -Id $hp.ProcessId -Force -ErrorAction SilentlyContinue
                    Log ('profile: stopped an out-of-date helper (started {0})' -f $hp.CreationDate)
                    Start-Sleep -Milliseconds 500
                }
            }
        } catch { Log ('profile: helper age check - ' + $_.Exception.Message) }
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $helper
        # Its working folder is NOT on the drive: it may run for hours, and a
        # program sitting in a folder on the drive stops it ejecting safely.
        Start-Process -FilePath $ps -ArgumentList $argLine -WindowStyle Hidden -WorkingDirectory $env:TEMP
        Log 'profile: helper started (it exits at once if one is already running)'
    }
    catch { Log ("profile: could not start the helper - {0}" -f $_.Exception.Message) }
}

# --- saving a change ----------------------------------------------------------
function Save-SocialProfile($Prof) {
    try { Write-SocialProfile $Ws $Prof; return $true }
    catch {
        Log ("profile: could not write profile.ini - {0}" -f $_.Exception.Message)
        [void](Show-Choice $WizardName "Your profile could not be saved.`n`nDetails are in wizard.log." @('OK'))
        return $false
    }
}

# --- drawing the tab -----------------------------------------------------------
function Render-Social {
    $panel = $script:socialPanel
    if ($null -eq $panel) { return }
    $panel.Children.Clear()

    if (-not $script:socialOk) {
        [void]$panel.Children.Add((New-Text 'Program\scripts\SocialEngine.ps1 is missing, so there is no Social page in this setup.' $ColDim 14))
        return
    }
    $prof = $null
    try { $prof = Read-SocialProfile $Ws } catch { Log "profile: $_" }

    # --- nobody logged in: the login screen ------------------------------------
    if ($null -eq $prof -or $prof.Guest) {
        Render-SocialLogin $panel $prof
        return
    }

    # (2026-11-30, Steven) deleted by an admin: say so plainly, with a way to ask why
    $blocked = $false
    try { $blocked = (@((Get-SocialCachedExtras $Ws).Removed) -contains [string]$prof.Id) } catch { }
    if ($blocked) {
        $bb = New-Object System.Windows.Controls.Border
        $bb.Background = (New-Brush '#FF3A1E22'); $bb.BorderBrush = (New-Brush '#FFE0524D'); $bb.BorderThickness = '1'; $bb.CornerRadius = '8'; $bb.Padding = '20,16'; $bb.Margin = '0,10,0,0'
        $bsp = New-Object System.Windows.Controls.StackPanel
        $bh = New-Object System.Windows.Controls.StackPanel; $bh.Orientation = 'Horizontal'
        $bg1 = New-Glyph 'E72E' 18 '#FFE0524D'; $bg1.Margin = '0,0,10,0'; [void]$bh.Children.Add($bg1)
        [void]$bh.Children.Add((New-Text ('Signed in as ' + $prof.Username) $ColText 15 $true))
        [void]$bsp.Children.Add($bh)
        $bt = New-Text 'Admin has disabled your social features and blocked your account. Bummer dude.' $ColText 15; $bt.TextWrapping = 'Wrap'; $bt.Margin = '0,10,0,4'
        [void]$bsp.Children.Add($bt)
        [void]$bsp.Children.Add((New-Text 'Your games and saves are untouched. If you think it is a mistake, send the admin a message.' $ColDim 13))
        $brow = New-Object System.Windows.Controls.StackPanel; $brow.Orientation = 'Horizontal'; $brow.Margin = '0,12,0,0'
        $sm = New-SocialButton 'Send a message' {
            $txt = (Show-TextInput 'Message the admin' 'What would you like to tell the admin?' '').Trim()
            if ($txt -eq '') { return }
            Enter-Working 'sending your message'
            $ok = $false; try { $ok = Send-SocialMessageReply $Ws (Read-SocialProfile $Ws) 'blockedacc' 'text' $txt } catch { } finally { Exit-Working }
            [void](Show-Choice $WizardName $(if ($ok) { 'Sent. The admin will see it.' } else { 'It could not be sent. Try again in a minute.' }) @('OK'))
        }
        $sm.Margin = '0,0,8,0'; [void]$brow.Children.Add($sm)
        $so = New-SocialButton 'Sign out' { Invoke-SocialLogout }
        [void]$brow.Children.Add($so)
        [void]$bsp.Children.Add($brow)
        $bb.Child = $bsp
        [void]$panel.Children.Add($bb)
        return
    }

    $token = Get-SocialToken $Ws
    $now = Get-SocialNowUtc
    $players = @(Get-SocialPlayersNow)

    # (2026-11-30) messages from an admin wait here until answered with a thumbs up
    try {
        $exM = Get-SocialCachedExtras $Ws
        foreach ($m in @(Get-SocialMessagesFor $prof $exM)) {
            if (Test-SocialMessageSeen $Ws $m.Id 'read') { continue }
            $fromP = @($players | Where-Object { $null -ne $_ -and $_.Id -eq $m.From }) | Select-Object -First 1
            $mb = New-Object System.Windows.Controls.Border
            $mb.Background = (New-Brush '#FF2E2A1E'); $mb.BorderBrush = (New-Brush '#FFE5B83B'); $mb.BorderThickness = '1'
            $mb.CornerRadius = '6'; $mb.Padding = '14,10'; $mb.Margin = '0,4,0,8'
            $dp = New-Object System.Windows.Controls.DockPanel
            $okB = New-SocialButton 'Take a look' { [void](Show-MessagesWindow $false) }
            [System.Windows.Controls.DockPanel]::SetDock($okB, 'Right')
            [void]$dp.Children.Add($okB)
            $msp = New-Object System.Windows.Controls.StackPanel
            [void]$msp.Children.Add((New-Text ('Message from ' + $(if ($null -ne $fromP) { $fromP.Username } else { 'an admin' })) '#FFE5B83B' 13 $true))
            $mtx = New-Text ([string]$m.Text) $ColText 14; $mtx.TextWrapping = 'Wrap'
            [void]$msp.Children.Add($mtx)
            [void]$dp.Children.Add($msp)
            $mb.Child = $dp
            [void]$panel.Children.Add($mb)
        }
    } catch { Log ("profile: messages - " + $_.Exception.Message) }

    # ===== THE PROFILE CARD (rebuilt 2026-10-12) ============================
    #  Steven: "revamp the whole tab to look really professional, similar to
    #  Steam's profile or Discord's." One card across the top: picture, name,
    #  status, and the three favourite games beside them. Underneath, games
    #  on the left and friends on the right, then the settings.
    $self = Get-SocialSelfPresence $prof $players $now ($token -ne '')
    $incog = $false
    try { $incog = Test-SocialIncognito $Ws } catch { }
    if ($incog) { $self = [pscustomobject]@{ Kind = 'offline'; Line = 'Incognito: friends see you as offline, this session only' } }

    $card = New-Object System.Windows.Controls.Border
    $card.Background = (New-Brush '#FF262636'); $card.Padding = '18,16'; $card.CornerRadius = '6'; $card.Margin = '0,4,0,0'
    $cg = New-Object System.Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto')) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = $(if ($w -eq '*') { New-Object System.Windows.GridLength(1, 'Star') } else { [System.Windows.GridLength]::Auto })
        [void]$cg.ColumnDefinitions.Add($cd)
    }

    # the picture: click it to change it
    $avCol = New-Object System.Windows.Controls.StackPanel; $avCol.VerticalAlignment = 'Top'
    $avBtn = New-Object System.Windows.Controls.Button
    try { $avBtn.Style = $script:win.TryFindResource('IconButton') } catch { }
    $avImg = New-SocialAvatar $prof 72 $true; $avImg.Margin = '0'
    $avBtn.Content = $avImg; $avBtn.ToolTip = 'Change your picture'; $avBtn.Cursor = 'Hand'
    $avBtn.Add_Click({ Invoke-SocialPicture })
    [void]$avCol.Children.Add($avBtn)
    $avHint = New-Text 'change' $ColDim 11; $avHint.HorizontalAlignment = 'Center'
    [void]$avCol.Children.Add($avHint)
    [System.Windows.Controls.Grid]::SetColumn($avCol, 0)
    [void]$cg.Children.Add($avCol)

    # name, status, the line under it
    $mid = New-Object System.Windows.Controls.StackPanel; $mid.Margin = '16,2,16,0'; $mid.VerticalAlignment = 'Top'
    $nr = New-Object System.Windows.Controls.StackPanel; $nr.Orientation = 'Horizontal'
    $dot = New-Object System.Windows.Shapes.Ellipse
    $dot.Width = 12; $dot.Height = 12; $dot.Margin = '0,0,9,0'; $dot.VerticalAlignment = 'Center'
    $dot.Fill = (New-Brush (Get-SocialDotColour $self.Kind))
    [void]$nr.Children.Add($dot)
    $nm = New-Text $prof.Username $ColText 22 $true; $nm.TextWrapping = 'NoWrap'
    [void]$nr.Children.Add($nm)
    # v3 polish (Steven, 2026-10-14): the pencil edits the WHOLE profile
    # - picture, name, status and the short line - in one window, and the
    # card just shows them: the line in small type under the name, then
    # what you are up to.
    $pen = New-PencilButton { Show-ProfileEditWindow } 'Edit your profile'
    $pen.Margin = '12,2,0,0'
    [void]$nr.Children.Add($pen)
    [void]$mid.Children.Add($nr)
    if ([string]$prof.Text -ne '') {
        $ln = New-Text ([string]$prof.Text) $ColText 13; $ln.FontStyle = 'Italic'; $ln.Margin = '21,3,0,0'
        [void]$mid.Children.Add($ln)
    }
    # The status line ends with the same short line; it is already shown
    # just above, so it is taken off here (Steven saw it twice, 2026-10-14).
    $sline = [string]$self.Line
    if ([string]$prof.Text -ne '' -and $sline.EndsWith(' - ' + [string]$prof.Text)) { $sline = $sline.Substring(0, $sline.Length - 3 - ([string]$prof.Text).Length) }
    $sl = New-Text $sline $ColDim 12; $sl.Margin = '21,2,0,0'
    [void]$mid.Children.Add($sl)
    if ($prof.NameReq -ne '') {
        $rq = New-Object System.Windows.Controls.StackPanel; $rq.Orientation = 'Horizontal'; $rq.Margin = '21,4,0,0'
        [void]$rq.Children.Add((New-Text ("New name '{0}' is waiting for an admin." -f $prof.NameReq) $ColAway 12))
        $cx = New-SocialButton 'Cancel request' { $p = Read-SocialProfile $Ws; $p.NameReq = ''; [void](Save-SocialProfile $p); Render-Social }
        $cx.FontSize = 11; $cx.Padding = '6,1'
        [void]$rq.Children.Add($cx)
        [void]$mid.Children.Add($rq)
    }
    if ($incog) {
        $ir = New-Object System.Windows.Controls.StackPanel; $ir.Orientation = 'Horizontal'; $ir.Margin = '0,8,0,0'
        [void]$ir.Children.Add((New-Text 'Incognito this session.' $ColAway 12))
        $ib = New-SocialButton 'Show me online' { try { Set-SocialIncognito $Ws $false; Touch-SocialProfile } catch { }; Render-Social }
        $ib.FontSize = 11; $ib.Padding = '6,1'
        [void]$ir.Children.Add($ib)
        [void]$mid.Children.Add($ir)
    }
    [System.Windows.Controls.Grid]::SetColumn($mid, 1)
    [void]$cg.Children.Add($mid)

    # the three favourites
    $fc = New-Object System.Windows.Controls.StackPanel; $fc.VerticalAlignment = 'Top'
    $fl = New-Text 'FAVORITES' $ColDim 11 $true; $fl.Margin = '2,0,0,6'
    [void]$fc.Children.Add($fl)
    $fr = New-Object System.Windows.Controls.StackPanel; $fr.Orientation = 'Horizontal'
    $favs = @(Get-SocialFavs $Root $prof)
    for ($i = 0; $i -lt 3; $i++) { [void]$fr.Children.Add((New-FavSlot $favs[$i] $i)) }
    [void]$fc.Children.Add($fr)
    [System.Windows.Controls.Grid]::SetColumn($fc, 2)
    [void]$cg.Children.Add($fc)

    $card.Child = $cg
    [void]$panel.Children.Add($card)

    if ($prof.Pw -eq '') {
        $pw = New-Text 'No password yet. Set one (Settings, below) so nobody else can log in as you.' $ColAway 12
        $pw.Margin = '2,8,0,0'
        [void]$panel.Children.Add($pw)
    }
    if ($token -eq '') {
        $w = New-Text 'This setup has no key for the friends list (social\social-token.txt), so nothing can be sent or read.' $ColAway 13
        $w.Margin = '2,8,0,0'
        [void]$panel.Children.Add($w)
    }

    $view = $null
    try { $view = Get-SocialView $prof $players $now } catch { Log "profile view: $_" }
    if ($null -eq $view) { $view = [pscustomobject]@{ Friends = @(); Incoming = @(); Outgoing = @() } }

    # invites, to me and from me
    Add-SocialInviteStrip $panel $prof $players $now

    # ===== games left, friends right =========================================
    $cols = New-Object System.Windows.Controls.Grid; $cols.Margin = '0,6,0,0'
    foreach ($w in @('*', '18', '*')) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = $(if ($w -eq '*') { New-Object System.Windows.GridLength(1, 'Star') } else { New-Object System.Windows.GridLength([double]$w) })
        [void]$cols.ColumnDefinitions.Add($cd)
    }
    $left = New-Object System.Windows.Controls.StackPanel
    $right = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Controls.Grid]::SetColumn($left, 0); [System.Windows.Controls.Grid]::SetColumn($right, 2)
    [void]$cols.Children.Add($left); [void]$cols.Children.Add($right)
    [void]$panel.Children.Add($cols)

    Add-SocialMyGames $left $prof

    # --- requests ------------------------------------------------------------
    if (@($view.Incoming).Count -gt 0) {
        [void]$right.Children.Add((New-ProfileHeader 'FRIEND REQUESTS'))
        foreach ($p in @($view.Incoming)) {
            $row = New-SocialPersonRow $p $now $false 170
            [void]$row.Children.Add((New-SocialButton 'Accept' { param($s2, $e2) Invoke-SocialAction 'accept' ([string]$s2.Tag) } $p.Id))
            [void]$row.Children.Add((New-SocialButton 'Decline' { param($s2, $e2) Invoke-SocialAction 'decline' ([string]$s2.Tag) } $p.Id))
            [void]$right.Children.Add($row)
        }
    }

    # --- friends -------------------------------------------------------------
    $onlineN = @($view.Friends | Where-Object { (Get-SocialPresence $_ $now).Kind -ne 'offline' }).Count
    [void]$right.Children.Add((New-ProfileHeader ('FRIENDS  -  {0} ONLINE' -f $onlineN)))
    if (@($view.Friends).Count -eq 0) {
        [void]$right.Children.Add((New-Text 'No friends yet. Find somebody by name below.' $ColDim 13))
    }
    # online first, then by name
    $sorted = @($view.Friends | Sort-Object @{ Expression = { if ((Get-SocialPresence $_ $now).Kind -eq 'offline') { 1 } else { 0 } } }, @{ Expression = { $_.Username.ToLower() } })
    foreach ($p in $sorted) {
        $row = New-SocialPersonRow $p $now $false 170
        $ib = New-SocialButton 'Invite' { param($s2, $e2) Invoke-SocialInvite @([string]$s2.Tag) } $p.Id
        $ib.FontSize = 11; $ib.Padding = '7,2'; $ib.ToolTip = 'Ask them to play netplay with you now'
        [void]$row.Children.Add($ib)
        $pc = New-SocialButton 'Profile' { param($s2, $e2) Show-SocialFriendCard ([string]$s2.Tag) } $p.Id
        $pc.FontSize = 11; $pc.Padding = '7,2'
        [void]$row.Children.Add($pc)
        [void]$right.Children.Add($row)
    }
    if ($onlineN -gt 1) {
        $all = New-SocialButton 'Invite everyone online' {
            $ids = @(@(Get-SocialView (Read-SocialProfile $Ws) @(Get-SocialPlayersNow) (Get-SocialNowUtc)).Friends | Where-Object { (Get-SocialPresence $_ (Get-SocialNowUtc)).Kind -ne 'offline' } | ForEach-Object { $_.Id })
            Invoke-SocialInvite $ids
        }
        $all.Margin = '42,8,0,0'; $all.HorizontalAlignment = 'Left'; $all.FontSize = 12
        [void]$right.Children.Add($all)
    }

    if (@($view.Outgoing).Count -gt 0) {
        [void]$right.Children.Add((New-ProfileHeader 'WAITING FOR THEM TO ACCEPT'))
        foreach ($p in @($view.Outgoing)) {
            $row = New-SocialPersonRow $p $now $false 170
            [void]$row.Children.Add((New-SocialButton 'Cancel' { param($s2, $e2) Invoke-SocialAction 'cancel' ([string]$s2.Tag) } $p.Id))
            [void]$right.Children.Add($row)
        }
    }

    # --- add a friend --------------------------------------------------------
    [void]$right.Children.Add((New-ProfileHeader 'ADD A FRIEND'))
    $af = New-Object System.Windows.Controls.StackPanel; $af.Orientation = 'Horizontal'
    $q = New-Object System.Windows.Controls.TextBox
    $q.Width = 190; $q.FontSize = 13; $q.Padding = '4,2'; $q.Text = $script:socialSearch; $q.ToolTip = 'Their username'
    $script:socialSearchBox = $q
    $q.Add_KeyDown({ param($s2, $e2) if ($e2.Key -eq 'Return') { $script:socialSearch = [string]$script:socialSearchBox.Text; Render-Social } })
    [void]$af.Children.Add($q)
    [void]$af.Children.Add((New-SocialButton 'Search' { $script:socialSearch = [string]$script:socialSearchBox.Text; Render-Social }))
    [void]$right.Children.Add($af)
    if ($script:socialSearch.Trim() -ne '') {
        $hits = @(Find-SocialPlayers $prof $players $script:socialSearch)
        if ($hits.Count -eq 0) { $nh = New-Text 'Nobody by that name. Names come from the last list that arrived; Refresh fetches a new one.' $ColDim 12; $nh.Margin = '0,6,0,0'; [void]$right.Children.Add($nh) }
        foreach ($p in $hits) {
            $row = New-SocialPersonRow $p $now $false 170
            $fIds = @($view.Friends | ForEach-Object { $_.Id }); $oIds = @($view.Outgoing | ForEach-Object { $_.Id }); $iIds = @($view.Incoming | ForEach-Object { $_.Id })
            if     ($fIds -contains $p.Id) { [void]$row.Children.Add((New-Text '   Friends' $ColDim 12)) }
            elseif ($oIds -contains $p.Id) { [void]$row.Children.Add((New-Text '   Request sent' $ColDim 12)) }
            elseif ($iIds -contains $p.Id) { [void]$row.Children.Add((New-SocialButton 'Accept' { param($s2, $e2) Invoke-SocialAction 'accept' ([string]$s2.Tag) } $p.Id)) }
            else { [void]$row.Children.Add((New-SocialButton 'Add friend' { param($s2, $e2) Invoke-SocialAction 'add' ([string]$s2.Tag) } $p.Id)) }
            [void]$right.Children.Add($row)
        }
    }

    # ===== settings ==========================================================
    $set = New-Object System.Windows.Controls.Border
    $set.Background = (New-Brush $ColPanel); $set.Padding = '16,12'; $set.CornerRadius = '6'; $set.Margin = '0,22,0,0'
    $ss = New-Object System.Windows.Controls.StackPanel
    $sh = New-ProfileHeader 'SETTINGS'; $sh.Margin = '0,0,0,6'
    [void]$ss.Children.Add($sh)
    $wp = New-Object System.Windows.Controls.WrapPanel
    $mk = {
        param([string]$Text, [bool]$On, [scriptblock]$Click, [string]$Tip)
        $c = New-Object System.Windows.Controls.CheckBox
        $c.Content = $Text; $c.IsChecked = $On; $c.Foreground = (New-Brush $ColText); $c.FontSize = 13
        $c.Margin = '0,4,22,4'; $c.ToolTip = $Tip
        $c.Add_Click($Click)
        return $c
    }
    [void]$wp.Children.Add((& $mk 'Show what I am playing' $prof.ShowGame { param($s2, $e2) $p = Read-SocialProfile $Ws; $p.ShowGame = [bool]$s2.IsChecked; [void](Save-SocialProfile $p) } 'Friends see the game you are in'))
    [void]$wp.Children.Add((& $mk 'Popups when friends come online' $prof.Popups { param($s2, $e2) $p = Read-SocialProfile $Ws; $p.Popups = [bool]$s2.IsChecked; [void](Save-SocialProfile $p) } 'A small note in the corner of the screen'))
    [void]$wp.Children.Add((& $mk 'Stay reachable after closing' $prof.Reach { param($s2, $e2) $p = Read-SocialProfile $Ws; $p.Reach = [bool]$s2.IsChecked; [void](Save-SocialProfile $p); Log ("profile: stay reachable = {0}" -f $p.Reach) } 'Invites still pop up after the wizard and RetroBat are closed, until the computer restarts or the drive is unplugged'))
    $askOn = $true
    try { $askOn = Get-SocialAskWho $Ws } catch { }
    [void]$wp.Children.Add((& $mk 'Ask "Who''s playing?" on PLAY' $askOn { param($s2, $e2) try { Set-SocialAskWho $Ws ([bool]$s2.IsChecked) } catch { } } 'Off: PLAY goes straight in as whoever is logged in'))
    [void]$ss.Children.Add($wp)
    $bt = New-Object System.Windows.Controls.StackPanel; $bt.Orientation = 'Horizontal'; $bt.Margin = '0,10,0,0'
    $rf = New-SocialButton 'Refresh' { $script:socialNote = 'Checking...'; $script:myGameStats = $null; Render-Social; Start-SocialFetch }
    $rf.Margin = '0'
    [void]$bt.Children.Add($rf)
    [void]$bt.Children.Add((New-SocialButton $(if ($prof.Pw -eq '') { 'Set a password' } else { 'Change password' }) { Invoke-SocialPassword }))
    [void]$bt.Children.Add((New-SocialButton 'Log out' { Invoke-SocialLogout }))
    $nt = New-Text ('  ' + $script:socialNote) $ColDim 12; $nt.VerticalAlignment = 'Center'
    [void]$bt.Children.Add($nt)
    [void]$ss.Children.Add($bt)
    $set.Child = $ss
    [void]$panel.Children.Add($set)
    Add-SocialDisclaimer $panel
}

# A small caps heading for the Profile tab's columns.
function New-ProfileHeader([string]$Text) {
    $t = New-Text $Text '#FFB4B8C8' 12 $true
    $t.Margin = '0,16,0,4'
    return $t
}

# One favourite slot: the game's picture, or a + to pick one.
function New-FavSlot($Fav, [int]$Index) {
    $b = New-Object System.Windows.Controls.Button
    $b.Width = 76; $b.Height = 76; $b.Margin = '0,0,8,0'; $b.Cursor = 'Hand'; $b.Tag = $Index
    $b.Background = (New-Brush '#FF1B1B26'); $b.BorderBrush = (New-Brush '#FF3A3A50'); $b.BorderThickness = '1'
    if ($null -eq $Fav) {
        $plus = New-Text '+' '#FF6A6A80' 30 $true
        $plus.HorizontalAlignment = 'Center'; $plus.VerticalAlignment = 'Center'
        $b.Content = $plus
        $b.ToolTip = 'Pick a favorite game'
    }
    else {
        $img = New-Object System.Windows.Controls.Image; $img.Width = 68; $img.Height = 68; $img.Stretch = 'Uniform'
        $src = $null
        if ($Fav.Image -ne '') {
            try {
                $bm = New-Object System.Windows.Media.Imaging.BitmapImage
                $bm.BeginInit(); $bm.UriSource = New-Object System.Uri($Fav.Image); $bm.CacheOption = 'OnLoad'; $bm.DecodePixelHeight = 136; $bm.EndInit()
                $src = $bm
            } catch { $src = $null }
        }
        if ($null -eq $src) {
            $src = Get-PixelBitmap (Get-ConsolePicPath $Fav.System)
            [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
        }
        if ($null -ne $src) { $img.Source = $src; $b.Content = $img } else { $b.Content = (New-Text $Fav.Name $ColText 11) }
        $b.ToolTip = ('{0}  -  click to change' -f $Fav.Name)
    }
    $b.Add_Click({ param($s2, $e2) Invoke-FavPick ([int]$s2.Tag) })
    return $b
}

# ---------------------------------------------------------------------------
#  PICKING A FAVOURITE                                          (2026-10-12)
# ---------------------------------------------------------------------------
#  The same three choices as the shortcut maker - console, game, picture -
#  using its own engine (scripts\ShortcutMaker.ps1), so the list is the same
#  one. Saved as "system|rom|picture" in profile.ini, paths inside roms\.
function Invoke-FavPick([int]$Index) {
    $prof = Read-SocialProfile $Ws
    if ($null -eq $prof -or $prof.Guest) { return }
    if (-not $script:shortcutMakerOk) {
        [void](Show-Choice $WizardName 'The game list comes from scripts\ShortcutMaker.ps1, which is missing in this setup.' @('OK'))
        return
    }
    $cur = @(Get-SocialFavs $Root $prof)[$Index]
    $r = Show-FavPicker $cur
    if ($null -eq $r) { return }
    $f = @($prof.Favs)
    while ($f.Count -lt 3) { $f += '' }
    $f[$Index] = [string]$r
    $prof.Favs = $f
    # and by name, so it is still sent online on a drive without the game (2026-11-04)
    $names = Get-SocialFavNames $prof
    $fv = $null; if ([string]$r -ne '') { $fv = Resolve-SocialFav $Root ([string]$r) }
    $names[$Index] = $(if ($null -ne $fv) { ConvertTo-SocialFavName ($fv.System + '|' + $fv.Name) } else { '' })
    if ($null -eq $prof.PSObject.Properties['FavNames']) { $prof | Add-Member -NotePropertyName FavNames -NotePropertyValue $names } else { $prof.FavNames = $names }
    if (Save-SocialProfile $prof) { Log ("profile: favorite {0} = {1}" -f ($Index + 1), $(if ($r -eq '') { '(empty)' } else { $r.Split('|')[0] })) }
    Render-Social
}

# Returns the new slot text, '' to empty the slot, or $null for Cancel.
function Show-FavPicker($Current) {
    $script:fpResult = $null
    $script:fpPic = ''
    $script:fpGames = @()
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = 'Pick a favorite'; $w.Width = 620; $w.Height = 600
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.ResizeMode = 'NoResize'
    $script:fpWin = $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'

    $foot = New-Object System.Windows.Controls.StackPanel; $foot.Orientation = 'Horizontal'; $foot.HorizontalAlignment = 'Right'; $foot.Margin = '0,12,0,0'
    if ($null -ne $Current) {
        $clr = New-Object System.Windows.Controls.Button; $clr.Content = 'Empty this slot'; $clr.Padding = '14,6'; $clr.FontSize = 14; $clr.Margin = '0,0,8,0'
        $clr.Add_Click({ $script:fpResult = ''; $script:fpWin.Close() })
        [void]$foot.Children.Add($clr)
    }
    $cn = New-Object System.Windows.Controls.Button; $cn.Content = 'Cancel'; $cn.Padding = '14,6'; $cn.FontSize = 14; $cn.Margin = '0,0,8,0'
    $cn.Add_Click({ $script:fpWin.Close() })
    [void]$foot.Children.Add($cn)
    $script:fpSave = New-Object System.Windows.Controls.Button; $script:fpSave.Content = 'Save'; $script:fpSave.Padding = '18,6'; $script:fpSave.FontSize = 14; $script:fpSave.FontWeight = 'Bold'
    $script:fpSave.IsEnabled = $false
    $script:fpSave.Add_Click({ Complete-FavPick })
    [void]$foot.Children.Add($script:fpSave)
    [System.Windows.Controls.DockPanel]::SetDock($foot, 'Bottom'); [void]$dp.Children.Add($foot)

    $body = New-Object System.Windows.Controls.StackPanel
    $l1 = New-Text 'Console' $ColText 14 $true; [void]$body.Children.Add($l1)
    $script:fpSys = New-Object System.Windows.Controls.ComboBox; $script:fpSys.FontSize = 14; $script:fpSys.Margin = '0,4,0,12'
    [void]$body.Children.Add($script:fpSys)
    $l2 = New-Text 'Game' $ColText 14 $true; [void]$body.Children.Add($l2)
    $script:fpGame = New-Object System.Windows.Controls.ComboBox; $script:fpGame.FontSize = 14; $script:fpGame.Margin = '0,4,0,12'
    [void]$body.Children.Add($script:fpGame)
    $l3 = New-Text 'Picture' $ColText 14 $true; [void]$body.Children.Add($l3)
    $l3b = New-Text 'Pick the one that looks best as a small square.' $ColDim 12; $l3b.Margin = '0,0,0,6'
    [void]$body.Children.Add($l3b)
    $script:fpPics = New-Object System.Windows.Controls.WrapPanel
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'; $sv.Height = 250
    $sv.Content = $script:fpPics
    [void]$body.Children.Add($sv)
    [void]$dp.Children.Add($body)
    $w.Content = $dp

    $script:fpSys.Add_SelectionChanged({ Update-FavPickGames })
    $script:fpGame.Add_SelectionChanged({ Update-FavPickPics })
    try {
        $systems = @(Get-ScSystems -Root $Root)
        $pick = 0; $i = 0
        foreach ($s in $systems) {
            $item = New-Object System.Windows.Controls.ComboBoxItem
            $item.Content = $s.FullName; $item.Tag = $s.Name
            [void]$script:fpSys.Items.Add($item)
            if ($null -ne $Current -and $s.Name -eq $Current.System) { $pick = $i }
            $i++
        }
        $script:fpWant = $Current
        if ($systems.Count -gt 0) { $script:fpSys.SelectedIndex = $pick }
    } catch { Log ("favorite picker: {0}" -f $_.Exception.Message) }
    [void]$w.ShowDialog()
    return $script:fpResult
}

function Update-FavPickGames {
    $script:fpGame.Items.Clear(); $script:fpPics.Children.Clear(); $script:fpSave.IsEnabled = $false
    $it = $script:fpSys.SelectedItem
    if ($null -eq $it) { return }
    $sys = [string]$it.Tag
    $script:fpGames = @(Get-ScGames -Root $Root -System $sys)
    $pick = 0; $i = 0
    foreach ($g in $script:fpGames) {
        [void]$script:fpGame.Items.Add($g.Name)
        if ($null -ne $script:fpWant -and $script:fpWant.System -eq $sys -and (Get-SocialRelPath $Root $sys $g.RomPath) -eq $script:fpWant.Rom) { $pick = $i }
        $i++
    }
    if ($script:fpGames.Count -gt 0) { $script:fpGame.SelectedIndex = $pick }
}

function Update-FavPickPics {
    $script:fpPics.Children.Clear(); $script:fpPic = ''; $script:fpSave.IsEnabled = $false
    $i = $script:fpGame.SelectedIndex
    if ($i -lt 0 -or $i -ge @($script:fpGames).Count) { return }
    $g = $script:fpGames[$i]
    $sys = [string]$script:fpSys.SelectedItem.Tag
    $imgs = @(Get-ScGameImages -Root $Root -System $sys -FileBase $g.FileBase)
    $script:fpSave.IsEnabled = $true
    if ($imgs.Count -eq 0) {
        [void]$script:fpPics.Children.Add((New-Text 'No pictures for this game, so the console''s picture is used.' $ColDim 13))
        return
    }
    $want = ''
    if ($null -ne $script:fpWant -and $script:fpWant.Image -ne '') { $want = $script:fpWant.Image }
    $first = $null
    foreach ($im in $imgs) {
        $b = New-Object System.Windows.Controls.Button
        $b.Width = 104; $b.Height = 104; $b.Margin = '0,0,8,8'; $b.Tag = $im.Path; $b.ToolTip = $im.Label
        $b.Background = (New-Brush '#FF1B1B26'); $b.BorderThickness = '3'; $b.BorderBrush = (New-Brush '#FF1B1B26')
        $pic = New-Object System.Windows.Controls.Image; $pic.Stretch = 'Uniform'; $pic.Width = 92; $pic.Height = 92
        try {
            $bm = New-Object System.Windows.Media.Imaging.BitmapImage
            $bm.BeginInit(); $bm.UriSource = New-Object System.Uri($im.Path); $bm.CacheOption = 'OnLoad'; $bm.DecodePixelHeight = 184; $bm.EndInit()
            $pic.Source = $bm
        } catch { }
        $b.Content = $pic
        $b.Add_Click({ param($s2, $e2) Select-FavPickPic ([string]$s2.Tag) })
        [void]$script:fpPics.Children.Add($b)
        if ($null -eq $first) { $first = $im.Path }
        if ($want -ne '' -and $im.Path -eq $want) { $first = $im.Path }
    }
    Select-FavPickPic $first
}

function Select-FavPickPic([string]$Path) {
    $script:fpPic = $Path
    foreach ($c in @($script:fpPics.Children)) {
        if ($c -is [System.Windows.Controls.Button]) {
            $c.BorderBrush = (New-Brush $(if ([string]$c.Tag -eq $Path) { '#FF2FA84F' } else { '#FF1B1B26' }))
        }
    }
}

function Complete-FavPick {
    $i = $script:fpGame.SelectedIndex
    if ($i -lt 0) { return }
    $g = $script:fpGames[$i]
    $sys = [string]$script:fpSys.SelectedItem.Tag
    $rom = Get-SocialRelPath $Root $sys $g.RomPath
    if ($rom -eq '') { return }
    $pic = ''
    if ($script:fpPic -ne '') { $pic = Get-SocialRelPath $Root $sys $script:fpPic }
    $script:fpResult = ('{0}|{1}|{2}' -f $sys, $rom, $pic)
    $script:fpWin.Close()
}

# ---------------------------------------------------------------------------
#  PLAY TOGETHER                                                (2026-10-12)
# ---------------------------------------------------------------------------
#  Steven: "banners showing for requests to start netplay sessions
#  together". The invite goes in this drive's own online file (the engine
#  explains the rules), the friends' helpers show it as a banner with Join,
#  and both tabs here show what is live.
function Invoke-SocialInvite([string[]]$Ids) {
    $ids = @($Ids | Where-Object { $_ })
    if ($ids.Count -eq 0) { return }
    $names = @()
    foreach ($x in @(Get-SocialPlayersNow)) { if ($ids -contains $x.Id) { $names += $x.Username } }
    $r = Show-InviteDialog ($names -join ', ')
    if ($null -eq $r) { return }
    try {
        [void](Write-SocialInvite $Ws $ids $r.Game $r.System $r.Note $r.Code)
        Touch-SocialProfile
        Log ("profile: invited {0} friend(s) to play {1}" -f $ids.Count, $r.Game)
        $script:socialNote = 'Invite sent. It shows up for them within a minute.'
    }
    catch { Log ("profile: invite failed - {0}" -f $_.Exception.Message); $script:socialNote = 'The invite could not be saved.' }
    Render-Social
    Render-Netplay
}

# What to play: the game running now if there is one, or one picked from the
# list, plus an optional line and a code (a Dolphin host code, say).
function Show-InviteDialog([string]$Who) {
    $script:invResult = $null
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = 'Invite to play'; $w.Width = 520; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.ResizeMode = 'NoResize'
    $script:invWin = $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '20'
    [void]$sp.Children.Add((New-Text ("Invite {0} to play now" -f $Who) $ColText 16 $true))
    $h = New-Text 'They get a banner with a Join button, even with the wizard closed. It lasts 15 minutes.' $ColDim 12; $h.Margin = '0,4,0,12'
    [void]$sp.Children.Add($h)
    [void]$sp.Children.Add((New-Text 'Console' $ColText 13 $true))
    $script:invSys = New-Object System.Windows.Controls.ComboBox; $script:invSys.FontSize = 13; $script:invSys.Margin = '0,4,0,10'
    $item0 = New-Object System.Windows.Controls.ComboBoxItem; $item0.Content = 'Anything - let''s just play'; $item0.Tag = ''
    [void]$script:invSys.Items.Add($item0)
    try {
        foreach ($s in @(Get-GamesSystems)) {
            $it = New-Object System.Windows.Controls.ComboBoxItem; $it.Content = $s.FullName; $it.Tag = $s.Name
            [void]$script:invSys.Items.Add($it)
        }
    } catch { }
    $script:invSys.SelectedIndex = 0
    [void]$sp.Children.Add($script:invSys)
    [void]$sp.Children.Add((New-Text 'Game (optional)' $ColText 13 $true))
    $script:invGame = New-Object System.Windows.Controls.TextBox; $script:invGame.FontSize = 13; $script:invGame.Padding = '4,2'; $script:invGame.Margin = '0,4,0,10'; $script:invGame.MaxLength = 60
    [void]$sp.Children.Add($script:invGame)
    [void]$sp.Children.Add((New-Text 'Note or room code (optional)' $ColText 13 $true))
    $script:invNote = New-Object System.Windows.Controls.TextBox; $script:invNote.FontSize = 13; $script:invNote.Padding = '4,2'; $script:invNote.Margin = '0,4,0,4'; $script:invNote.MaxLength = 60
    [void]$sp.Children.Add($script:invNote)
    $h2 = New-Text 'For GameCube and Wii, host in Dolphin first and put its code here.' $ColDim 11
    [void]$sp.Children.Add($h2)
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,14,0,0'
    $c = New-Object System.Windows.Controls.Button; $c.Content = 'Cancel'; $c.Padding = '14,6'; $c.FontSize = 14; $c.Margin = '0,0,8,0'
    $c.Add_Click({ $script:invWin.Close() })
    $ok = New-Object System.Windows.Controls.Button; $ok.Content = 'Send invite'; $ok.Padding = '18,6'; $ok.FontSize = 14; $ok.FontWeight = 'Bold'
    $ok.Add_Click({
        $it = $script:invSys.SelectedItem
        $note = Get-SocialClean ([string]$script:invNote.Text) 60
        $script:invResult = [pscustomobject]@{
            System = $(if ($null -ne $it) { [string]$it.Tag } else { '' })
            Game = Get-SocialClean ([string]$script:invGame.Text) 60
            Note = $note; Code = ''
        }
        if ($script:invResult.Game -eq '' -and $null -ne $it -and [string]$it.Tag -ne '') { $script:invResult.Game = [string]$it.Content }
        $script:invWin.Close()
    })
    [void]$row.Children.Add($c); [void]$row.Children.Add($ok)
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    [void]$w.ShowDialog()
    return $script:invResult
}

# The live invites, as a strip: friends asking me (Join / No thanks), and the
# one I sent (who said yes, Cancel). Used by the Profile and Netplay tabs.
function Add-SocialInviteStrip($panel, $prof, $players, [DateTime]$now) {
    try {
        foreach ($x in @(Get-SocialInvitesFor $prof $players $now)) {
            $b = New-Object System.Windows.Controls.Border
            $b.Background = (New-Brush '#FF2A2440'); $b.BorderBrush = (New-Brush $ColPlaying); $b.BorderThickness = '1'
            $b.CornerRadius = '4'; $b.Padding = '12,8'; $b.Margin = '0,10,0,0'
            $row = New-Object System.Windows.Controls.DockPanel
            $btns = New-Object System.Windows.Controls.StackPanel; $btns.Orientation = 'Horizontal'
            $tag = ('{0}|{1}' -f $x.From.Id, $x.Invite.Id)
            $j = New-SocialButton 'Join' { param($s2, $e2) Invoke-SocialInviteAnswer ([string]$s2.Tag) $true } $tag
            $j.FontWeight = 'Bold'
            [void]$btns.Children.Add($j)
            [void]$btns.Children.Add((New-SocialButton 'No thanks' { param($s2, $e2) Invoke-SocialInviteAnswer ([string]$s2.Tag) $false } $tag))
            [System.Windows.Controls.DockPanel]::SetDock($btns, 'Right'); [void]$row.Children.Add($btns)
            $what = $(if ($x.Invite.Game -ne '') { $x.Invite.Game } else { 'something' })
            $line = ("{0} wants to play {1}" -f $x.From.Username, $what)
            if ($x.Invite.Note -ne '') { $line += ('  -  "{0}"' -f $x.Invite.Note) }
            $mine = Read-SocialReply $Ws $now
            if ($null -ne $mine -and $mine.Inv -eq $x.Invite.Id) { $line += $(if ($mine.Ans -eq 'yes') { '   (you said yes)' } else { '   (you said no)' }) }
            $t = New-Text $line '#FFCFE6FF' 13 $true; $t.VerticalAlignment = 'Center'
            [void]$row.Children.Add($t)
            $b.Child = $row
            [void]$panel.Children.Add($b)
        }
        $inv = Read-SocialInvite $Ws $now
        if ($null -ne $inv) {
            $b = New-Object System.Windows.Controls.Border
            $b.Background = (New-Brush '#FF22302A'); $b.CornerRadius = '4'; $b.Padding = '12,8'; $b.Margin = '0,10,0,0'
            $row = New-Object System.Windows.Controls.DockPanel
            $cx = New-SocialButton 'Cancel invite' { try { Clear-SocialInvite $Ws; Touch-SocialProfile } catch { }; Render-Social; Render-Netplay }
            [System.Windows.Controls.DockPanel]::SetDock($cx, 'Right'); [void]$row.Children.Add($cx)
            $left = [int][math]::Max(1, $script:SocialInviteMinutes - ($now - $inv.At).TotalMinutes)
            $names = @(); $yes = @(); $no = @()
            foreach ($p in @($players)) { if (@($inv.To) -contains $p.Id) { $names += $p.Username } }
            foreach ($r in @(Get-SocialRepliesFor $prof $players $inv)) { if ($r.Yes) { $yes += $r.From.Username } else { $no += $r.From.Username } }
            $line = ('Invite sent to {0}  -  {1} min left' -f ($names -join ', '), $left)
            if ($yes.Count -gt 0) { $line += ('.  Joining: ' + ($yes -join ', ')) }
            if ($no.Count -gt 0) { $line += ('.  Not now: ' + ($no -join ', ')) }
            $t = New-Text $line '#FFBFE8C8' 13; $t.VerticalAlignment = 'Center'
            [void]$row.Children.Add($t)
            $b.Child = $row
            [void]$panel.Children.Add($b)
        }
    } catch { Log ("invites strip: {0}" -f $_.Exception.Message) }
}

function Invoke-SocialInviteAnswer([string]$Tag, [bool]$Yes) {
    $i = $Tag.IndexOf('|')
    if ($i -lt 1) { return }
    try {
        Write-SocialReply $Ws $Tag.Substring(0, $i) $Tag.Substring($i + 1) $Yes
        Add-SocialSeen $Ws ('inv:' + $Tag.Replace('|', ':'))
        Touch-SocialProfile
        Log ("profile: answered an invite: {0}" -f $(if ($Yes) { 'yes' } else { 'no' }))
    } catch { Log ("profile: could not answer - {0}" -f $_.Exception.Message) }
    Render-Social
    if ($Yes) {
        Render-Netplay
        $ti = Get-TabIndex 'netplay'
        if ($ti -gt 0) { $script:tabs.SelectedIndex = $ti }
    }
}

# ---------------------------------------------------------------------------
#  PLAYED GAMES ON THE PROFILE   (Steven, 2026-10-11)
# ---------------------------------------------------------------------------
#  From RetroBat's own records (time played, last played, the favourite star),
#  read by Get-SocialGameStats in SocialEngine.ps1. Cached for the session;
#  Refresh and Hide read them again.
$script:myGameStats = $null
$script:localArt = @{}

function Get-MyGameStats {
    if ($null -eq $script:myGameStats) {
        try {
            # (2026-10-17) the logged-in person's own play time, not the drive's
            $led = $null
            $pid0 = 'guest'
            try { $me = Read-SocialProfile $Ws; $pid0 = $(if ($null -ne $me -and -not $me.Guest) { [string]$me.Id } else { 'guest' }); $led = Update-SocialPlayLedger $Root $Ws $pid0 } catch { Log ('profile: play ledger - ' + $_.Exception.Message) }
            # (2026-11-04) plus their time on other drives, from the last copy here
            $oth = $null
            if ($pid0 -ne 'guest') { try { $oth = Get-SocialOtherPlaytime $Ws $pid0 $false } catch { } }
            $script:myGameStats = Get-SocialGameStats $Root (Get-SocialHiddenGames $Ws) 3 3 6 $led $oth
        }
        catch { Log ("profile: could not read play times - {0}" -f $_.Exception.Message); $script:myGameStats = @{ Top = @(); Recent = @(); Fav = @(); All = @() } }
    }
    return $script:myGameStats
}

# The console's pixel picture, for a game with no box art.
# One list for every place that shows a console's picture (2026-10-17: the
# Wii Remote and GamePad split in two, and Xbox and PlayStation added).
$script:ConsolePics = @{ nes = 'nes'; snes = 'snes'; n64 = 'n64'; gamecube = 'gamecube'; wii = 'wiiremote'; wiiu = 'gamepad'; switch = 'switch'
                         gb = 'gameboy'; gbc = 'gbc'; gba = 'gba'; nds = 'ds'; '3ds' = '3ds'
                         dreamcast = 'dreamcast'; megadrive = 'genesis'; genesis = 'genesis'; fbneo = 'arcade'; mame = 'arcade'; arcade = 'arcade'
                         xbox = 'xbox'; xbox360 = 'xboxone'; psx = 'playstation'; ps2 = 'playstation'; ps3 = 'playstation' }
function Get-ConsolePicPath([string]$System) {
    $n = $(if ($script:ConsolePics.ContainsKey($System)) { $script:ConsolePics[$System] } else { 'pc' })
    # (3.3) Steam gets profile-steam.png once there is one; the PC till then
    if ($System -eq 'steam' -and (Test-Path -LiteralPath (Join-Path $WizardDir 'profile-steam.png'))) { $n = 'steam' }
    return (Join-Path $WizardDir ('profile-' + $n + '.png'))
}

# Puts a pixel picture into an Image that has to fit a box. Small enough:
# its real size, pixels kept square. Bigger (the 2026-10-17 controller
# pictures are drawn larger than the old ones): shrunk smoothly to fit.
function Set-FitPicture($Img, $Bmp, [int]$MaxW, [int]$MaxH) {
    if ($null -eq $Img -or $null -eq $Bmp) { return }
    $Img.Source = $Bmp
    $pw = [int]$Bmp.PixelWidth; $ph = [int]$Bmp.PixelHeight
    if ($pw -le $MaxW -and $ph -le $MaxH) {
        $Img.Stretch = 'None'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($Img, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
    }
    else {
        $f = [math]::Min($MaxW / [double]$pw, $MaxH / [double]$ph)
        $Img.Stretch = 'Uniform'; $Img.Width = [math]::Floor($pw * $f); $Img.Height = [math]::Floor($ph * $f)
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($Img, [System.Windows.Media.BitmapScalingMode]::HighQuality)
    }
}

# Box art for a game a FRIEND played: this drive's own copy of that game, if
# it has one (same console, same name), else ''.
function Get-LocalGameArt([string]$System, [string]$Name) {
    if (-not $script:localArt.ContainsKey($System)) {
        $map = @{}
        $sd = Join-Path (Join-Path $Root 'roms') $System
        $gl = Join-Path $sd 'gamelist.xml'
        if (Test-Path -LiteralPath $gl) {
            try {
                [xml]$x = [System.IO.File]::ReadAllText($gl)
                foreach ($g in @($x.SelectNodes('/gameList/game'))) {
                    if ($null -eq $g) { continue }
                    $nn = $g.SelectSingleNode('name'); $im = $g.SelectSingleNode('image')
                    if ($null -eq $nn -or $null -eq $im) { continue }
                    $rel = ([string]$im.InnerText).Trim()
                    if ($rel.StartsWith('./')) { $rel = $rel.Substring(2) }
                    $full = Join-Path $sd ($rel -replace '/', '\')
                    $map[([string]$nn.InnerText).Trim().ToLower()] = $full
                }
            } catch { }
        }
        $script:localArt[$System] = $map
    }
    $m = $script:localArt[$System]
    $k = $Name.ToLower()
    if ($m.ContainsKey($k) -and (Test-Path -LiteralPath $m[$k])) { return $m[$k] }
    return ''
}

# One game: art, name, a detail line, and an optional button.
function New-GameTile([string]$Name, [string]$System, [string]$Detail, [string]$Image, $Button = $null, [int]$TextWidth = 300, [int]$ArtSize = 44) {
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = '0,4,0,0'
    $img = New-Object System.Windows.Controls.Image; $img.Height = $ArtSize; $img.Width = $ArtSize; $img.Stretch = 'Uniform'; $img.Margin = '0,0,10,0'
    $src = $null
    if ($Image -and (Test-Path -LiteralPath $Image)) {
        try {
            $b = New-Object System.Windows.Media.Imaging.BitmapImage
            $b.BeginInit(); $b.UriSource = New-Object System.Uri($Image); $b.CacheOption = 'OnLoad'; $b.DecodePixelHeight = 88; $b.EndInit()
            $src = $b
        } catch { $src = $null }
    }
    if ($null -eq $src) {
        $src = Get-PixelBitmap (Get-ConsolePicPath $System)
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor)
    }
    if ($null -ne $src) { $img.Source = $src; [void]$row.Children.Add($img) }
    $tx = New-Object System.Windows.Controls.StackPanel; $tx.VerticalAlignment = 'Center'; $tx.Width = $TextWidth
    $t1 = New-Text $Name $ColText 13 $true; $t1.TextWrapping = 'NoWrap'; $t1.TextTrimming = 'CharacterEllipsis'; $t1.ToolTip = $Name
    [void]$tx.Children.Add($t1)
    $t2 = New-Text $Detail $ColDim 12; $t2.TextWrapping = 'NoWrap'; $t2.TextTrimming = 'CharacterEllipsis'
    [void]$tx.Children.Add($t2)
    [void]$row.Children.Add($tx)
    if ($null -ne $Button) { [void]$row.Children.Add($Button) }
    return $row
}

function Format-GameDetail($G, [string]$Kind) {
    $con = @(@(Get-GamesSystems) | Where-Object Name -eq $G.System | ForEach-Object FullName)
    $c = $(if ($con.Count -gt 0) { $con[0] } else { $G.System.ToUpper() })
    if ($Kind -eq 'top') { return ('{0}  -  {1} played' -f $c, (Format-SocialPlaytime $G.Minutes)) }
    if ($Kind -eq 'recent') {
        $w = ''
        if ($G.Last -is [DateTime]) { $w = ([DateTime]$G.Last).ToString('ddd d MMM') }
        elseif ([string]$G.Last -ne '') { try { $w = ([DateTime]::ParseExact([string]$G.Last, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)).ToString('ddd d MMM') } catch { } }
        return ('{0}  -  last played {1}' -f $c, $w)
    }
    return $c
}

# "Your games" (cleaned up 2026-10-12): recently played and most played, three
# each, compact, with a small x to keep one off the profile. RetroBat's star
# list is gone; the three favourites in the card at the top replaced it.
function Add-SocialMyGames($panel, $prof) {
    $st = Get-MyGameStats
    [void]$panel.Children.Add((New-ProfileHeader 'RECENTLY PLAYED'))
    if (@($st.All).Count -eq 0) {
        [void]$panel.Children.Add((New-Text 'Nothing played yet. RetroBat keeps track by itself once you play.' $ColDim 13))
    }
    foreach ($sec in @(@('RECENTLY PLAYED', 'recent', $st.Recent), @('MOST PLAYED', 'top', $st.Top))) {
        if ($sec[1] -eq 'top') {
            if (@($sec[2]).Count -eq 0) { continue }
            [void]$panel.Children.Add((New-ProfileHeader $sec[0]))
        }
        foreach ($g in @($sec[2])) {
            $hb = New-Object System.Windows.Controls.Button
            $hb.Content = (New-Glyph 'E711' 10 $ColDim); $hb.Padding = '6,4'; $hb.Margin = '4,0,0,0'
            $hb.Background = (New-Brush '#00000000'); $hb.BorderThickness = '0'; $hb.Cursor = 'Hand'; $hb.VerticalAlignment = 'Center'
            $hb.ToolTip = 'Keep this game off my profile'; $hb.Tag = ('{0}|{1}' -f $g.System, $g.Path)
            $hb.Add_Click({ param($s2, $e2) Invoke-SocialHideGame ([string]$s2.Tag) })
            [void]$panel.Children.Add((New-GameTile $g.Name $g.System (Format-GameDetail $g $sec[1]) $g.Image $hb 230 36))
        }
    }
    $n = @(@($prof.Share) | Where-Object { @($prof.Friends) -contains $_ }).Count
    $line = $(if ($n -eq 0) { 'Only you see these. Share them with a friend from their profile.' }
              elseif ($n -eq 1) { 'Shared with 1 friend.' }
              else { "Shared with $n friends." })
    $t = New-Text $line $ColDim 11; $t.Margin = '0,8,0,0'
    [void]$panel.Children.Add($t)
    $hidden = @((Get-SocialHiddenGames $Ws).Keys)
    if ($hidden.Count -gt 0) {
        $ub = New-SocialButton ("Show the {0} hidden game{1} again" -f $hidden.Count, $(if ($hidden.Count -eq 1) { '' } else { 's' })) {
            foreach ($k in @((Get-SocialHiddenGames $Ws).Keys)) { $i = $k.IndexOf('|'); if ($i -gt 0) { Set-SocialHiddenGame $Ws $k.Substring(0, $i) $k.Substring($i + 1) $false } }
            $script:myGameStats = $null; Touch-SocialProfile; Render-Social
        }
        $ub.FontSize = 11; $ub.Padding = '6,1'; $ub.Margin = '0,6,0,0'; $ub.HorizontalAlignment = 'Left'
        [void]$panel.Children.Add($ub)
    }
}

# A hide or unhide changes what the helper sends: touching profile.ini is how
# the helper hears about a change (it checks every 10 seconds).
function Touch-SocialProfile {
    try { $p = Read-SocialProfile $Ws; if ($null -ne $p -and -not $p.Guest) { [void](Save-SocialProfile $p) } } catch { }
}

function Invoke-SocialHideGame([string]$Key) {
    $i = $Key.IndexOf('|')
    if ($i -lt 1) { return }
    try {
        Set-SocialHiddenGame $Ws $Key.Substring(0, $i) $Key.Substring($i + 1) $true
        Log ("profile: hid a game from the profile ({0})" -f $Key.Substring(0, $i))
    } catch { Log ("profile: could not hide - {0}" -f $_.Exception.Message) }
    $script:myGameStats = $null
    Touch-SocialProfile
    Render-Social
}

# A friend's profile card: who they are, and their games if they share them
# with you. The checkbox shares YOUR games with THEM.
function Show-SocialFriendCard([string]$Id) {
    $pl = $null
    foreach ($x in @(Get-SocialPlayersNow)) { if ($x.Id -eq $Id) { $pl = $x } }
    $me = Read-SocialProfile $Ws
    if ($null -eq $pl -or $null -eq $me) { return }
    $now = Get-SocialNowUtc
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $pl.Username; $w.Width = 520; $w.Height = 600
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'
    $ok = New-Object System.Windows.Controls.Button
    $ok.Content = 'Close'; $ok.Padding = '18,6'; $ok.FontSize = 14; $ok.HorizontalAlignment = 'Right'; $ok.Margin = '0,12,0,0'
    $script:cardWin = $w
    $ok.Add_Click({ $script:cardWin.Close() })
    [System.Windows.Controls.DockPanel]::SetDock($ok, 'Bottom'); [void]$dp.Children.Add($ok)
    $sp = New-Object System.Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-SocialPersonRow $pl $now))
    # their three favourites, by name, with this drive's art when it has the game
    if (@($pl.Favs).Count -gt 0) {
        $fh = New-Text 'FAVORITES' $ColDim 11 $true; $fh.Margin = '0,14,0,4'
        [void]$sp.Children.Add($fh)
        foreach ($g in @($pl.Favs)) {
            $con = @(@(Get-GamesSystems) | Where-Object Name -eq $g.System | ForEach-Object FullName)
            [void]$sp.Children.Add((New-GameTile $g.Name $g.System $(if ($con.Count -gt 0) { $con[0] } else { $g.System.ToUpper() }) (Get-LocalGameArt $g.System $g.Name)))
        }
    }
    $acts = New-Object System.Windows.Controls.StackPanel; $acts.Orientation = 'Horizontal'; $acts.Margin = '0,12,0,0'
    $script:cardFriendId = $Id
    $ib = New-SocialButton 'Invite to play' { $script:cardWin.Close(); Invoke-SocialInvite @($script:cardFriendId) }
    $ib.Margin = '0'
    [void]$acts.Children.Add($ib)
    [void]$acts.Children.Add((New-SocialButton 'Remove friend' { $script:cardWin.Close(); Invoke-SocialAction 'remove' $script:cardFriendId }))
    [void]$sp.Children.Add($acts)
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Content = "Share my games with $($pl.Username)"; $cb.IsChecked = (@($me.Share) -contains $Id)
    $cb.Foreground = (New-Brush $ColText); $cb.FontSize = 13; $cb.Margin = '0,10,0,0'; $cb.Tag = $Id
    $cb.Add_Click({
        param($s2, $e2)
        $p = Read-SocialProfile $Ws
        $fid = [string]$s2.Tag
        if ([bool]$s2.IsChecked) { if (@($p.Share) -notcontains $fid) { $p.Share = @(@($p.Share) + $fid) } }
        else { $p.Share = @(@($p.Share) | Where-Object { $_ -ne $fid }) }
        if (Save-SocialProfile $p) { Log ("profile: sharing games with a friend = {0}" -f [bool]$s2.IsChecked) }
    })
    [void]$sp.Children.Add($cb)
    $G = $pl.Games
    if ($null -eq $G -or @($G.For) -notcontains $me.Id) {
        $nt = New-Text ("{0} has not shared their games with you." -f $pl.Username) $ColDim 13
        $nt.Margin = '0,16,0,0'; $nt.TextWrapping = 'Wrap'
        [void]$sp.Children.Add($nt)
    }
    else {
        foreach ($sec in @(@('Recently played', 'recent', $G.Recent), @('Most played', 'top', $G.Top))) {
            if (@($sec[2]).Count -eq 0) { continue }
            $h = New-Text $sec[0] $ColText 13 $true; $h.Margin = '0,12,0,0'
            [void]$sp.Children.Add($h)
            foreach ($g in @($sec[2])) {
                [void]$sp.Children.Add((New-GameTile $g.Name $g.System (Format-GameDetail $g $sec[1]) (Get-LocalGameArt $g.System $g.Name)))
            }
        }
    }
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'
    $sv.Content = $sp; [void]$dp.Children.Add($sv)
    $w.Content = $dp
    [void]$w.ShowDialog()
    Render-Social
}

function Add-SocialDisclaimer($panel) {
    $d = New-Text 'A side project with no real online protection. Shared with other people who use this wizard: your name, picture, status, friends list, what you are playing, and the games you choose to share. Nothing else leaves the drive.' '#FF777780' 11
    $d.TextWrapping = 'Wrap'; $d.Margin = '0,14,0,0'; $d.MaxWidth = 600; $d.HorizontalAlignment = 'Left'
    [void]$panel.Children.Add($d)
}

# One line in a list: picture, name, a coloured dot and what they are up to.
function New-SocialPersonRow($Player, [DateTime]$NowUtc, [bool]$NoPresence = $false, [int]$TextWidth = 330) {
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,8,0,0'
    [void]$row.Children.Add((New-SocialAvatar $Player 32))
    $txt = New-Object System.Windows.Controls.StackPanel; $txt.VerticalAlignment = 'Center'; $txt.Width = $TextWidth
    $nameRow = New-Object System.Windows.Controls.StackPanel; $nameRow.Orientation = 'Horizontal'
    $pr = Get-SocialPresence $Player $NowUtc
    if (-not $NoPresence) {
        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = 9; $dot.Height = 9; $dot.Margin = '0,0,6,0'; $dot.VerticalAlignment = 'Center'
        $dot.Fill = (New-Brush (Get-SocialDotColour $pr.Kind))
        [void]$nameRow.Children.Add($dot)
    }
    $un = New-Text $Player.Username $ColText 14 $true; $un.TextWrapping = 'NoWrap'; $un.TextTrimming = 'CharacterEllipsis'
    [void]$nameRow.Children.Add($un)
    [void]$txt.Children.Add($nameRow)
    if (-not $NoPresence) {
        $l = New-Text $pr.Line $ColDim 12; $l.TextWrapping = 'NoWrap'; $l.TextTrimming = 'CharacterEllipsis'; $l.ToolTip = $pr.Line
        [void]$txt.Children.Add($l)
    }
    [void]$row.Children.Add($txt)
    return $row
}

# --- actions --------------------------------------------------------------------
function Invoke-SocialAction([string]$What, [string]$Id) {
    $p = Read-SocialProfile $Ws
    if ($null -eq $p -or $p.Guest) { return }
    $name = $Id
    foreach ($x in @(Get-SocialPlayersNow)) { if ($x.Id -eq $Id) { $name = $x.Username } }
    $noShare = { param($pr, $i) $pr.Share = @(@($pr.Share) | Where-Object { $_ -ne $i }) }
    switch ($What) {
        { $_ -eq 'add' -or $_ -eq 'accept' } {
            Add-SocialFriend $p $Id
            # Steven, 2026-10-11: asked friend by friend.
            $sh = Show-Choice $WizardName ("Share your recent and favorite games with $name?`n`nThey would see your most played, recently played and favorite games on your profile. You can change this any time from their profile card, and hide any one game from your own.") @('Share', 'Not now')
            if ($sh -eq 'Share') { if (@($p.Share) -notcontains $Id) { $p.Share = @(@($p.Share) + $Id) } }
            else { & $noShare $p $Id }
        }
        'decline' { Deny-SocialRequest $p $Id; & $noShare $p $Id }
        'cancel'  { Remove-SocialFriend $p $Id; & $noShare $p $Id }
        'remove'  {
            $pick = Show-Choice $WizardName ("Remove $name from your friends?`n`nThey are not told. Either of you can send a new request later.") @('Remove', 'Keep')
            if ($pick -ne 'Remove') { return }
            Remove-SocialFriend $p $Id
            & $noShare $p $Id
        }
    }
    if (Save-SocialProfile $p) {
        Log ("profile: {0} {1}" -f $What, $name)
        $script:socialNote = 'Saved. Your friends see it within a minute or two.'
    }
    Render-Social
}

# No profile yet and the person picked guest (first run). Logged-in people
# log out instead (Invoke-SocialLogout).
function Invoke-SocialGuest {
    $p = $null
    try { $p = Read-SocialProfile $Ws } catch { }
    if ($null -ne $p -and -not $p.Guest) { Invoke-SocialLogout; return }
    if (Save-SocialProfile ([pscustomobject]@{ Guest = $true })) { Log 'profile: guest' }
    Render-Social
}

# Signs off (one last "offline" check-in), remembers the profile on this
# drive's login screen, and goes back to that screen. The profile itself
# lives online, so logging back in (here or on any drive) picks it all up.
function Invoke-SocialLogout {
    $p = Read-SocialProfile $Ws
    if ($null -eq $p -or $p.Guest) { return }
    $msg = "Log out?`n`nYou go offline and this setup goes back to the login screen. Your profile stays online, so you can log back in here or on any setup with the wizard."
    if ($p.Pw -eq '') { $msg += "`n`nYou have no password yet, so anybody could log in as you. Set one first if that matters." }
    if ((Show-Choice $WizardName $msg @('Log out', 'Cancel')) -ne 'Log out') { return }
    try {
        $gone = [pscustomobject]@{ State = 'offline'; InGame = $false; Game = ''; Console = ''; Since = '' }
        [void](Publish-SocialRecord $Ws $p $gone $WizardVersion)
    } catch { Log "profile: logout check-in - $_" }
    try { Add-SocialLogin $Ws $p } catch { Log "profile: could not remember the login - $_" }
    # Their own switches, favourites and hidden games wait in profile\people\
    # for the next time they log in here (2026-10-12).
    try { [void](Save-SocialPersonCopy $Ws); Clear-SocialInvite $Ws; Set-SocialIncognito $Ws $false } catch { Log "profile: could not put the profile away - $_" }
    if (Save-SocialProfile ([pscustomobject]@{ Guest = $true })) { Log ("profile: logged out {0}" -f $p.Username) }
    $script:socialNote = ''
    Sync-AdminTab
    Render-Social
}

# What this drive's own dot shows. Kind and Line, like Get-SocialPresence,
# but measured: grey unless this drive's own file online was written lately.
function Get-SocialSelfPresence($Prof, $Players, [DateTime]$NowUtc, [bool]$HasKey) {
    $mine = @($Players | Where-Object { $null -ne $_ -and $_.Id -eq $Prof.Id }) | Select-Object -First 1
    $live = $HasKey -and $null -ne $mine -and $null -ne $mine.Seen -and $mine.State -ne 'offline' -and
            (($NowUtc - $mine.Seen).TotalMinutes -le $script:SocialOnlineMinutes)
    $extra = $(if ($Prof.Text -ne '') { ' - ' + $Prof.Text } else { '' })
    if ($Prof.Status -eq 'invisible') { return [pscustomobject]@{ Kind = 'offline'; Line = 'Invisible: friends see you as offline' } }
    if (-not $live) {
        $why = $(if (-not $HasKey) { 'no key in this setup' } else { 'not connected yet (no internet, or it is still starting)' })
        return [pscustomobject]@{ Kind = 'offline'; Line = "Offline - $why" }
    }
    if ($mine.InGame) { return [pscustomobject]@{ Kind = 'playing'; Line = (Get-SocialPresence $mine $NowUtc).Line } }
    $word = @{ online = 'Online'; away = 'Away'; busy = 'Busy' }[$Prof.Status]
    return [pscustomobject]@{ Kind = $Prof.Status; Line = ($word + $extra) }
}

# --- the login screen -----------------------------------------------------------
$script:loginHits = $null
$script:loginNote = ''
function Render-SocialLogin($panel, $prof) {
    [void]$panel.Children.Add((New-SectionHeader 'Who is playing?'))
    $intro = 'Log in to see your friends, or make a profile. Profiles live online, so yours works on any drive with the wizard.'
    if ($null -ne $prof -and $prof.Guest) { $intro = 'Nobody is logged in, so nothing about you is sent anywhere. ' + $intro }
    $t = New-Text $intro $ColText 14; $t.Margin = '0,0,0,6'
    [void]$panel.Children.Add($t)

    $logins = @(Get-SocialLogins $Ws)
    if ($logins.Count -gt 0) {
        [void]$panel.Children.Add((New-SectionHeader 'Log back in'))
        foreach ($l in $logins) {
            $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = '0,6,0,0'
            # their own picture: from the cache, or fetched once from GitHub
            if ([string]$l.Avatar -like 'custom:*') { try { [void](Get-SocialAvatarFile $Ws $l) } catch { } }
            [void]$row.Children.Add((New-SocialAvatar $l 32))
            $nm = New-Text $l.Username $ColText 14 $true; $nm.Width = 200; $nm.VerticalAlignment = 'Center'
            [void]$row.Children.Add($nm)
            [void]$row.Children.Add((New-SocialButton 'Log in' { param($s2, $e2) Invoke-SocialLogin ([string]$s2.Tag) } $l.Id))
            $x = New-SocialButton 'Forget' { param($s2, $e2) Remove-SocialLogin $Ws ([string]$s2.Tag); Render-Social } $l.Id
            $x.FontSize = 11; $x.Padding = '6,1'; $x.ToolTip = 'Take it off this list (the profile itself stays)'
            [void]$row.Children.Add($x)
            [void]$panel.Children.Add($row)
        }
    }

    [void]$panel.Children.Add((New-SectionHeader 'Log in to another profile'))
    $fr = New-Object System.Windows.Controls.StackPanel; $fr.Orientation = 'Horizontal'
    $q = New-Object System.Windows.Controls.TextBox
    $q.Width = 220; $q.FontSize = 13; $q.Padding = '4,2'; $q.Text = $script:socialSearch
    $script:socialSearchBox = $q
    $q.Add_KeyDown({ param($s2, $e2) if ($e2.Key -eq 'Return') { Invoke-SocialLoginSearch } })
    [void]$fr.Children.Add($q)
    [void]$fr.Children.Add((New-SocialButton 'Search' { Invoke-SocialLoginSearch }))
    [void]$panel.Children.Add($fr)
    if ($script:loginNote -ne '') { $ln = New-Text $script:loginNote $ColDim 12; $ln.Margin = '0,4,0,0'; [void]$panel.Children.Add($ln) }
    foreach ($p in @($script:loginHits)) {
        if ($null -eq $p) { continue }
        $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = '0,6,0,0'
        [void]$row.Children.Add((New-SocialAvatar $p 32))
        $nm = New-Text $p.Username $ColText 14 $true; $nm.Width = 200; $nm.VerticalAlignment = 'Center'
        [void]$row.Children.Add($nm)
        [void]$row.Children.Add((New-SocialButton 'Log in' { param($s2, $e2) Invoke-SocialLogin ([string]$s2.Tag) } $p.Id))
        [void]$panel.Children.Add($row)
    }

    [void]$panel.Children.Add((New-SectionHeader 'New here?'))
    $row2 = New-Object System.Windows.Controls.StackPanel; $row2.Orientation = 'Horizontal'
    $mk = New-SocialButton 'Make my profile' { Invoke-SocialCreate }
    $mk.Margin = '0'; $mk.FontWeight = 'Bold'; $mk.Padding = '14,6'; $mk.FontSize = 14
    [void]$row2.Children.Add($mk)
    if ($null -eq $prof) {
        $gb = New-SocialButton 'Continue as guest' { Invoke-SocialGuest }
        $gb.Margin = '8,0,0,0'; $gb.Padding = '14,6'; $gb.FontSize = 14
        [void]$row2.Children.Add($gb)
    }
    [void]$panel.Children.Add($row2)
    Add-SocialDisclaimer $panel
}

# Logged out, the background fetch is off, so a search asks GitHub itself.
function Invoke-SocialLoginSearch {
    $script:socialSearch = [string]$script:socialSearchBox.Text
    $script:loginHits = @(); $script:loginNote = ''
    if ($script:socialSearch.Trim() -eq '') { Render-Social; return }
    $all = Get-SocialPlayers $Ws
    $list = $(if ($all.Ok) { @($all.Players) } else { @(Get-SocialCachedPlayers $Ws) })
    if (-not $all.Ok) { $script:loginNote = 'Could not reach GitHub; searched the last list this setup saw.' }
    $script:loginHits = @(Find-SocialPlayers ([pscustomobject]@{ Id = '' }) $list $script:socialSearch)
    if ($script:loginHits.Count -eq 0 -and $script:loginNote -eq '') { $script:loginNote = 'Nobody by that name.' }
    Render-Social
}

function Invoke-SocialLogin([string]$Id) {
    $all = Get-SocialPlayers $Ws
    if (-not $all.Ok) { [void](Show-Choice $WizardName "Logging in needs the internet, and GitHub could not be reached.`n`n$($all.Message)" @('OK')); return }
    $rec = @($all.Players | Where-Object { $null -ne $_ -and $_.Id -eq $Id }) | Select-Object -First 1
    if ($null -eq $rec) { [void](Show-Choice $WizardName 'That profile is not online any more.' @('OK')); return }
    $wasReset = Test-SocialPwReset $rec $all.Resets
    if ($rec.Pw -ne '' -and -not $wasReset) {
        while ($true) {
            $pw = Show-PasswordDialog 'Log in' ("Password for {0}:" -f $rec.Username) $false
            if ($null -eq $pw) { return }
            if (Test-SocialPassword $rec $pw) { break }
            # Forgot it? (Steven, 2026-10-25: "we need a password recovery option")
            $c = Show-Choice $WizardName 'That password is not right.' @('Try again', 'I forgot it', 'Cancel')
            if ($c -eq 'Try again') { continue }
            if ($c -eq 'I forgot it') { Invoke-SocialForgotPassword $rec }
            return
        }
    }
    $prof = Enter-SocialPerson $rec.Id $rec $true
    if ($null -eq $prof) { return }
    Log ("profile: logged in as {0} ({1})" -f $prof.Username, $prof.Id)
    Sync-SocialPersonSaves $prof.Id
    if ($wasReset -and $rec.Pw -ne '') {
        [void](Show-Choice $WizardName "An admin reset your password, so you got in without it.`n`nPick a new one now." @('OK'))
        Invoke-SocialPassword
    }
    $script:socialFetched = @($all.Players)
    $script:loginHits = $null; $script:socialSearch = ''; $script:loginNote = ''
    $script:socialNote = "Welcome back, $($prof.Username)!"
    Start-SocialSession
    Sync-AdminTab
    Render-Social
}

# Their saves and favourite stars come into place as they sign in, so the
# Saves page shows their own (2026-10-25). In the background: a switch can
# move hundreds of folders. RetroBat open: it waits for the next PLAY.
function Sync-SocialPersonSaves([string]$Id) {
    if (-not $script:socialOk -or $Id -eq '') { return }
    try {
        $r = Invoke-EngineWork 'getting your favourites ready' @('SocialEngine.ps1') 'Update-SocialPlayLedger $args[0] $args[1] $args[2] -Switch | Out-Null; Get-Content -LiteralPath (Join-SocialPath $args[1] ''People\saves-of\owner.txt'') -ErrorAction SilentlyContinue' @($Root, $Ws, $Id)
        Log ("profile: saves and favourites now belong to {0}" -f [string]$r)
        $script:myGameStats = $null
        try { Initialize-Saves; Render-SaveConsoleList; Render-SaveGames } catch { }
    } catch { Log ('profile: could not switch saves - ' + $_.Exception.Message) }
}

# Makes $Id the person using this drive. The one who was here is put away in
# profile\people\ first, and $Id's own copy (switches, favourites, hidden
# games, picture) comes back if this drive has one. $Rec, the online file,
# when there is one, wins for what lives online: name, picture, friends,
# password. Returns the profile, or $null. Used by the login screen and by
# "Who's playing?" (2026-10-12).
function Enter-SocialPerson([string]$Id, $Rec, [bool]$Trusted) {
    try {
        $cur = Read-SocialProfile $Ws
        if ($null -ne $cur -and -not $cur.Guest -and $cur.Id -ne $Id) {
            [void](Save-SocialPersonCopy $Ws)
            Clear-SocialInvite $Ws
        }
    } catch { Log ("profile: could not put the last person away - {0}" -f $_.Exception.Message) }
    try { Set-SocialIncognito $Ws $false } catch { }
    $prof = $null
    try { if (Restore-SocialPersonCopy $Ws $Id) { $prof = Read-SocialProfile $Ws } } catch { }
    $P = Get-SocialPaths $Ws
    if ($null -ne $Rec) {
        $needPic = $false
        if ($null -eq $prof -or $prof.Guest -or $prof.Id -ne $Id) { $prof = New-SocialProfileFromRecord $Rec; $needPic = $true }
        else {
            $prof.Username = $Rec.Username; $prof.Friends = @($Rec.Friends)
            $prof.Pw = $Rec.Pw; $prof.PwSet = $Rec.PwSet; $prof.NameReq = $Rec.NameReq
            if ($Rec.Avatar -ne $prof.Avatar) { $prof.Avatar = $Rec.Avatar; $needPic = $true }
        }
        if ($prof.Avatar -like 'custom:*' -and ($needPic -or -not (Test-Path -LiteralPath $P.Avatar))) {
            $f = ''
            try { $f = Get-SocialAvatarFile $Ws $Rec } catch { }
            if ($f -ne '') { New-SocialDir $P.ProfileDir; Copy-Item -LiteralPath $f -Destination $P.Avatar -Force }
            else { $prof.Avatar = 'icon:gameboy' }
        }
        # 2026-11-04: the three favourites come back too, looked up on this drive by name
        try { $prof = Merge-SocialFavsFromRecord $Root $prof $Rec } catch { Log ("profile: favourites from online - {0}" -f $_.Exception.Message) }
        # and their play time on other drives, so the profile shows it at once
        try { [void](Get-SocialOtherPlaytime $Ws $Id $true) } catch { Log ("profile: play time from online - {0}" -f $_.Exception.Message) }
    }
    if ($null -eq $prof -or $prof.Guest -or $prof.Id -ne $Id) { return $null }
    if (-not (Save-SocialProfile $prof)) { return $null }
    try { Add-SocialLogin $Ws $prof $Trusted } catch { }
    $script:myGameStats = $null
    return $prof
}

# Making a profile: a name, a picture, a check that nobody has the name, and
# a password (skippable; the tab keeps asking for one).
function Invoke-SocialCreate {
    $ed = Show-SocialEditor 'Make my profile' '' 'icon:gameboy'
    if (-not $ed.Ok) { Render-Social; return }
    if (-not (Test-SocialNameFree $ed.Name '')) { Render-Social; return }
    $prof = New-SocialProfile $ed.Name $ed.Avatar
    # whoever was here before is put away first (with their picture), as with a login
    try { $cur = Read-SocialProfile $Ws; if ($null -ne $cur -and -not $cur.Guest) { [void](Save-SocialPersonCopy $Ws); Clear-SocialInvite $Ws } } catch { }
    try { $P0 = Get-SocialPaths $Ws; if (Test-Path -LiteralPath $P0.Avatar) { Remove-Item -LiteralPath $P0.Avatar -Force } } catch { }
    Complete-SocialPicture $prof $ed
    $pw = Show-PasswordDialog 'Pick a password' "A password lets you log in on other drives and stops friends logging in as you.`n`nIt is a light lock: do not use a password you use anywhere else." $true
    if ($null -ne $pw) { $prof.Pw = Get-SocialPasswordHash $prof.Id $pw; $prof.PwSet = Format-SocialTime (Get-SocialNowUtc) }
    if (Save-SocialProfile $prof) {
        try { Add-SocialLogin $Ws $prof $true } catch { }
        Log ("profile: made '{0}' ({1})" -f $prof.Username, $prof.Id)
        $script:socialNote = 'Welcome! Find friends by name below.'
        Start-SocialSession
    }
    Render-Social
}

function Invoke-SocialPicture {
    $prof = Read-SocialProfile $Ws
    if ($null -eq $prof -or $prof.Guest) { return }
    $ed = Show-SocialEditor 'Change picture' $prof.Username $prof.Avatar $true
    if (-not $ed.Ok) { return }
    $prof.Avatar = $ed.Avatar
    Complete-SocialPicture $prof $ed
    [void](Save-SocialProfile $prof)
    try { Add-SocialLogin $Ws $prof } catch { }
    Render-Social
}

# THE EDIT-PROFILE WINDOW (v3 polish, 2026-10-14). Everything about you in
# one place. The picture saves the moment it is chosen (it has to be sent to
# GitHub anyway); the rest saves with Save. A new name is still a REQUEST an
# admin approves, exactly like before.
function Show-ProfileEditWindow {
    $prof = Read-SocialProfile $Ws
    if ($null -eq $prof -or $prof.Guest) { return }
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = 'Edit your profile'; $w.Width = 500; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg)
    try { if ($null -ne $script:win -and $script:win.IsVisible) { $w.Owner = $script:win; $w.WindowStartupLocation = 'CenterOwner' } } catch { }
    $script:peWin = $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '24,20,24,20'

    function Add-PeLabel([string]$t) { $l = New-Text $t $ColDim 12 $true; $l.Margin = '0,14,0,5'; [void]$sp.Children.Add($l) }

    # picture
    $pr = New-Object System.Windows.Controls.StackPanel; $pr.Orientation = 'Horizontal'
    $script:peAvatarHost = New-Object System.Windows.Controls.Border
    $script:peAvatarHost.Child = (New-SocialAvatar $prof 64 $true)
    [void]$pr.Children.Add($script:peAvatarHost)
    $pb = New-Object System.Windows.Controls.Button
    $pb.Content = 'Change picture...'; $pb.Padding = '14,5'; $pb.FontSize = 13; $pb.VerticalAlignment = 'Center'; $pb.Margin = '8,0,0,0'
    $pb.Add_Click({
        $p = Read-SocialProfile $Ws
        $ed = Show-SocialEditor 'Change picture' $p.Username $p.Avatar $true
        if (-not $ed.Ok) { return }
        $p.Avatar = $ed.Avatar
        Complete-SocialPicture $p $ed
        [void](Save-SocialProfile $p)
        try { Add-SocialLogin $Ws $p } catch { }
        $script:peAvatarHost.Child = (New-SocialAvatar $p 64 $true)
    })
    [void]$pr.Children.Add($pb)
    [void]$sp.Children.Add($pr)

    # name
    Add-PeLabel 'NAME'
    $script:peName = New-Object System.Windows.Controls.TextBox
    $script:peName.FontSize = 15; $script:peName.MaxLength = 20
    $script:peName.Text = $(if ($prof.NameReq -ne '') { $prof.NameReq } else { $prof.Username })
    [void]$sp.Children.Add($script:peName)
    $nh = New-Text 'A new name goes to an admin first, then it changes everywhere.' $ColDim 12; $nh.Margin = '2,4,0,0'
    [void]$sp.Children.Add($nh)

    # status
    Add-PeLabel 'STATUS'
    $script:peStatus = New-Object System.Windows.Controls.ComboBox
    $script:peStatus.FontSize = 14; $script:peStatus.Width = 180; $script:peStatus.HorizontalAlignment = 'Left'
    # Each choice wears its own dot colour, the one friends will see.
    foreach ($o in @(@('online', 'Online'), @('away', 'Away'), @('busy', 'Busy'), @('invisible', 'Invisible'))) {
        $it = New-Object System.Windows.Controls.ComboBoxItem
        $it.Tag = $o[0]
        $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
        $dot = New-Object System.Windows.Shapes.Ellipse
        $dot.Width = 10; $dot.Height = 10; $dot.Margin = '0,0,8,0'; $dot.VerticalAlignment = 'Center'
        $dot.Fill = (New-Brush (Get-SocialDotColour $(if ($o[0] -eq 'invisible') { 'offline' } else { $o[0] })))
        [void]$row.Children.Add($dot)
        $tx = New-Object System.Windows.Controls.TextBlock; $tx.Text = $o[1]; $tx.VerticalAlignment = 'Center'
        [void]$row.Children.Add($tx)
        $it.Content = $row
        [void]$script:peStatus.Items.Add($it)
        if ($o[0] -eq $prof.Status) { $script:peStatus.SelectedItem = $it }
    }
    if ($null -eq $script:peStatus.SelectedItem) { $script:peStatus.SelectedIndex = 0 }
    [void]$sp.Children.Add($script:peStatus)

    # the short line
    Add-PeLabel 'A SHORT LINE UNDER YOUR NAME'
    $script:peLine = New-Object System.Windows.Controls.TextBox
    $script:peLine.FontSize = 15; $script:peLine.MaxLength = 40; $script:peLine.Text = $prof.Text
    [void]$sp.Children.Add($script:peLine)
    $lh = New-Text 'Like "down for Smash". Leave it empty for none.' $ColDim 12; $lh.Margin = '2,4,0,0'
    [void]$sp.Children.Add($lh)

    # Cancel / Save
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,20,0,0'
    $cb = New-Object System.Windows.Controls.Button
    $cb.Content = 'Cancel'; $cb.Padding = '16,7'; $cb.FontSize = 14
    $cb.Add_Click({ $script:peWin.Close() })
    [void]$row.Children.Add($cb)
    $sb = New-Object System.Windows.Controls.Button
    $sb.Content = 'Save'; $sb.Padding = '20,7'; $sb.FontSize = 14; $sb.FontWeight = 'Bold'; $sb.Margin = '8,0,0,0'; $sb.IsDefault = $true
    $sb.Add_Click({
        $p = Read-SocialProfile $Ws
        if ($null -eq $p) { $script:peWin.Close(); return }
        $p.Status = [string]$script:peStatus.SelectedItem.Tag
        if (@('online', 'away', 'busy', 'invisible') -notcontains $p.Status) { $p.Status = 'online' }
        $p.Text = Get-SocialClean ([string]$script:peLine.Text) 40
        $new = ([string]$script:peName.Text).Trim()
        if ($new -ne '' -and $new -ne $p.Username -and $new -ne $p.NameReq) {
            if (-not (Test-SocialNameFree $new $p.Id)) { return }   # it said why; the window stays open
            $p.NameReq = $new
            $script:socialNote = 'Name request sent. It changes once an admin approves it.'
            try { [void](Send-SocialNotify $Ws 'Name request' ("{0} wants to be called {1}" -f $p.Username, $new)) } catch { }
            Log ("profile: asked for the name {0}" -f $new)
        }
        if (Save-SocialProfile $p) { Log 'profile: edited' }
        $script:peWin.Close()
    })
    [void]$row.Children.Add($sb)
    [void]$sp.Children.Add($row)

    $w.Content = $sp
    [void]$w.ShowDialog()
    Render-Social
}

# A new name is a request: an admin approves it, then this drive's wizard
# (or its helper) changes the name when it sees the answer.
function Invoke-SocialNameRequest {
    $prof = Read-SocialProfile $Ws
    if ($null -eq $prof -or $prof.Guest) { return }
    $new = (Show-TextInput $WizardName "Ask for a new name.`n`nAn admin approves it, then it changes everywhere. 3 to 20 letters, numbers, spaces, dots and dashes." $prof.Username).Trim()
    if ($new -eq '' -or $new -eq $prof.Username) { return }
    if (-not (Test-SocialNameFree $new $prof.Id)) { return }
    $prof.NameReq = $new
    if (Save-SocialProfile $prof) {
        Log ("profile: asked for the name {0}" -f $new)
        $script:socialNote = 'Request sent. Your name changes once an admin approves it.'
        [void](Send-SocialNotify $Ws 'Name request' ("{0} wants to be called {1}" -f $prof.Username, $new))
    }
    Render-Social
}

# Sends the admins a request to reset this person's password. It shows up
# on their Admin page under Reports, and as a phone alert if they set one up.
function Invoke-SocialForgotPassword($Rec) {
    if (-not $script:bugOk) { [void](Show-Choice $WizardName 'Ask the person who runs this setup to reset your password on their Admin page.' @('OK')); return }
    $who = [string]$Rec.Username
    $body = "## Forgotten password`n`n**$who** ($($Rec.Id)) asked for a password reset from a setup's login screen.`n`nReset it on the Admin page: Forgotten passwords, Reset someone's password, then type **$who**."
    $r = $null
    try { $r = Send-BugReport $Ws ("[password] $who forgot their password") $body } catch { }
    try { Send-SocialNotify $Ws 'Password reset' "$who forgot their password" | Out-Null } catch { }
    $msg = $(if ($null -ne $r -and $r.Ok) { "Sent. An admin will reset it; then you can log in without a password once and pick a new one." } else { "Saved, and it goes to the admins the next time there is internet. An admin will reset it; then you can log in without a password once and pick a new one." })
    Log ("profile: password reset asked for {0}" -f $who)
    [void](Show-Choice $WizardName $msg @('OK'))
}

function Invoke-SocialPassword {
    $prof = Read-SocialProfile $Ws
    if ($null -eq $prof -or $prof.Guest) { return }
    $pw = Show-PasswordDialog 'Password' "A light lock: it stops friends logging in as you, and lets you log in on other drives.`n`nDo not use a password you use anywhere else." $true
    if ($null -eq $pw) { return }
    $prof.Pw = Get-SocialPasswordHash $prof.Id $pw
    $prof.PwSet = Format-SocialTime (Get-SocialNowUtc)
    if (Save-SocialProfile $prof) { $script:socialNote = 'Password saved.'; Log 'profile: password set'; try { Add-SocialLogin $Ws $prof $true } catch { } }
    Render-Social
}

# Returns the password, or $null when cancelled. $Confirm asks twice and
# wants at least 4 letters.
function Show-PasswordDialog([string]$Title, [string]$Message, [bool]$Confirm) {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $Title; $w.Width = 440; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    $m = New-Text $Message $ColText 14; $m.Margin = '0,0,0,12'
    [void]$sp.Children.Add($m)
    $b1 = New-Object System.Windows.Controls.PasswordBox; $b1.FontSize = 15; $b1.Padding = '6,4'
    [void]$sp.Children.Add($b1)
    $b2 = New-Object System.Windows.Controls.PasswordBox; $b2.FontSize = 15; $b2.Padding = '6,4'; $b2.Margin = '0,8,0,0'
    if ($Confirm) { [void]$sp.Children.Add((New-Text 'Once more:' $ColDim 12)); [void]$sp.Children.Add($b2) }
    $err = New-Text '' $ColAway 12; $err.Margin = '0,6,0,0'
    [void]$sp.Children.Add($err)
    $script:pwWin = $w; $script:pwB1 = $b1; $script:pwB2 = $b2; $script:pwErr = $err; $script:pwConfirm = $Confirm; $script:pwResult = $null
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,14,0,0'
    foreach ($label in @('Cancel', 'OK')) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $label; $b.Tag = $label; $b.Margin = '8,0,0,0'; $b.Padding = '16,7'; $b.FontSize = 14
        if ($label -eq 'OK') { $b.IsDefault = $true }
        $b.Add_Click({
            param($s2, $e2)
            if ([string]$s2.Tag -eq 'OK') {
                $a = [string]$script:pwB1.Password
                if ($script:pwConfirm) {
                    if ($a.Length -lt 4) { $script:pwErr.Text = 'At least 4 letters.'; return }
                    if ($a -ne [string]$script:pwB2.Password) { $script:pwErr.Text = 'The two do not match.'; return }
                }
                $script:pwResult = $a
            }
            $script:pwWin.Close()
        })
        [void]$row.Children.Add($b)
    }
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    $w.Add_ContentRendered({ $script:pwB1.Focus() })
    [void]$w.ShowDialog()
    return $script:pwResult
}

# ===========================================================================
#  ADMIN TAB                                                     (2026-10-10)
# ===========================================================================
#  Steven: "add an admin role that unlocks extra things so I can review
#  people's reports, and potentially in the future let someone else be an
#  admin too." The tab is added after Help only for a person on the admins
#  list (admin\admins.txt in the private repo), and taken away again when
#  they come off it. Nothing else in the wizard changes for an admin.
#  It loads nothing until it is used: GitHub is asked when Refresh is pressed.
# ---------------------------------------------------------------------------
$script:adminTab = $null
$script:adminArt = $null
$script:adminReports = $null
$script:adminTopic = $null
$script:adminNote = ''
$script:adminLibJob = $null

function Sync-AdminTab($Extras = $null) {
    try {
        # Shown to an admin even without the admin tools: then the page is
        # one button that downloads them.
        if (-not $script:socialOk -or $null -eq $script:tabs) { return }
        if ($null -eq $Extras) { $Extras = Get-SocialCachedExtras $Ws }
        $prof = $null
        try { $prof = Read-SocialProfile $Ws } catch { }
        $is = Test-SocialIsAdmin $prof $Extras
        # An admin without the admin tools gets the offer bar at the top, not
        # the tab: the tab comes once the tools are here (Steven, 2026-10-17:
        # only show it "if someone shows they have the admin update available").
        if ($null -ne $script:adminBar) {
            $script:adminBar.Visibility = $(if ($is -and -not $script:adminUiOk -and -not $script:adminBarLater) { 'Visible' } else { 'Collapsed' })
        }
        if (-not $script:adminUiOk) { return }
        if ($is -and $null -eq $script:adminTab) {
            $ti = New-Object System.Windows.Controls.TabItem
            $hdr = New-Object System.Windows.Controls.StackPanel; $hdr.Orientation = 'Horizontal'
            # The tab's own pixel sword (wizard\tab-admin.png) like every
            # other tab, and the plain shield glyph only if that is missing.
            $ib = Get-PixelBitmap (Join-Path $WizardDir 'tab-admin.png')
            if ($null -ne $ib) {
                $g = New-Object System.Windows.Controls.Image
                $g.Source = $ib; $g.Stretch = 'None'; $g.VerticalAlignment = 'Center'; $g.Margin = '2,0,7,0'
                [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($g, 'NearestNeighbor')
            }
            else { $g = New-Glyph 'EA18' 14; $g.Margin = '2,0,7,0' }
            [void]$hdr.Children.Add($g)
            $ht = New-Object System.Windows.Controls.TextBlock; $ht.Text = 'Admin'; $ht.VerticalAlignment = 'Center'; $ht.Margin = '0,0,4,0'
            [void]$hdr.Children.Add($ht)
            $ti.Header = $hdr
            $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '10'
            # The corner picture, built the SAME way as the XAML tabs: behind
            # the page, bottom right, never in the way of a click, and in
            # $script:pageArtImages so it grows with the window like the rest.
            # Made once per window; a tab removed and shown again reuses it.
            $grid = New-Object System.Windows.Controls.Grid
            if ($null -eq $script:adminArt) {
                $art = New-Object System.Windows.Controls.Image
                $art.Stretch = 'None'; $art.HorizontalAlignment = 'Right'; $art.VerticalAlignment = 'Bottom'
                $art.Margin = '0,0,10,4'; $art.IsHitTestVisible = $false
                [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($art, 'NearestNeighbor')
                $bmp = $null   # v3 polish: no sword (Steven, 2026-10-14)
                if ($null -ne $bmp) {
                    $art.Source = $bmp
                    Add-SpriteLoop $art (Join-Path $WizardDir 'page-admin-anim.png') ([int]$bmp.PixelWidth) ([int]$bmp.PixelHeight) 'page-admin'
                }
                $script:adminArt = $art
            }
            else { try { [void]([System.Windows.Controls.Panel]$script:adminArt.Parent).Children.Remove($script:adminArt) } catch { } }
            [void]$grid.Children.Add($script:adminArt)
            $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'
            $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '6,0,14,10'
            $sv.Content = $sp; [void]$grid.Children.Add($sv)
            [void]$dp.Children.Add($grid)
            $ti.Content = $dp
            $script:adminPanel = $sp
            [void]$script:tabs.Items.Add($ti)
            $script:adminTab = $ti
            if (@($script:TabOrder) -notcontains 'admin') { $script:TabOrder += 'admin' }
            # Its slot in the picture list lines up with its slot in the tab order.
            $ai = Get-TabIndex 'admin'
            $list = [System.Collections.ArrayList]@($script:pageArtImages)
            while ($list.Count -le $ai) { [void]$list.Add($null) }
            $list[$ai] = $script:adminArt
            $script:pageArtImages = $list.ToArray()
            Update-PlayScale -Force
            Log 'admin: tab shown'
            Render-Admin
        }
        elseif (-not $is -and $null -ne $script:adminTab) {
            if ($script:tabs.SelectedItem -eq $script:adminTab) { $script:tabs.SelectedIndex = 0 }
            $script:tabs.Items.Remove($script:adminTab)
            $script:adminTab = $null; $script:adminReports = $null; $script:adminTopic = $null
            Log 'admin: tab removed'
        }
        Update-Rail
    } catch { Log "admin: tab - $_" }
}

#  WITHOUT THE ADMIN TOOLS. The admin page's code is a download of its own
#  (scripts\AdminUI.ps1 + AdminEngine.ps1, see Install-UpdAdminPack). Without
#  it there is no Admin tab (an admin sees the offer bar instead), so these
#  two only keep the callers elsewhere in the wizard safe.
if (-not $script:adminUiOk) {
    function Invoke-AdminRefresh { }
    function Render-Admin { }
}

# Downloads the admin tools (in the background), then offers to reopen.
function Invoke-AdminPackGet {
    if (-not $script:updateOk) { [void](Show-Choice $WizardName 'The update engine is missing on this setup, so the admin tools cannot be downloaded.' @('OK')); return }
    $r = Invoke-EngineWork 'downloading the admin tools' @('UpdateEngine.ps1') 'Install-UpdAdminPack $args[0]' @($Ws)
    if ($null -eq $r) { $r = @{ Ok = $false; Message = 'No answer.' } }
    Log ("admin: tools download - " + $r.Message)
    if ($r.Ok) {
        if ($null -ne $script:adminBar) { $script:adminBar.Visibility = 'Collapsed' }
        $c = Show-Choice $WizardName ($r.Message + "`n`nThe wizard opens again to add the Admin page.") @('Reopen now', 'Later')
        if ($c -eq 'Reopen now') { Restart-WizardWindow 'admin' }
    }
    else { [void](Show-Choice $WizardName $r.Message @('OK')) }
}

# Checks the name with GitHub (one request). Offline, it is allowed with a
# warning: a clash only means two people share a name in a search.
function Test-SocialNameFree([string]$Name, [string]$MyId) {
    $why = Test-SocialUsername $Name
    if ($why -ne '') { [void](Show-Choice $WizardName ("That name will not work.`n`n" + $why) @('OK')); return $false }
    $all = Get-SocialPlayers $Ws
    if ($all.Ok) { $list = @($all.Players) } else { $list = @(Get-SocialCachedPlayers $Ws) }
    if (Test-SocialNameTaken $list $Name $MyId) {
        [void](Show-Choice $WizardName "Somebody already has that name. Pick another one." @('OK'))
        return $false
    }
    if (-not $all.Ok) { Log "profile: name checked against the cache only - $($all.Message)" }
    return $true
}

# A custom picture: square it, shrink it to 64 x 64, save it in profile\ and
# send it. Pixel art that is already small is scaled with hard edges, a photo
# smoothly.
# Where the picture sits in its square (Steven, 2026-10-17: "allow me to
# adjust how it shows the image (zoom, where the edges will be)"). Drag to
# move, the slider or the mouse wheel to zoom. Returns @{ X; Y; Side } in
# the picture's own pixels, or $null for Cancel.
function Show-PictureCrop([string]$File, [int]$SrcW, [int]$SrcH) {
    $V = 300.0
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.UriSource = New-Object System.Uri($File); $bi.CacheOption = 'OnLoad'; $bi.EndInit()
    $w = New-Object System.Windows.Window
    $w.Title = $WizardName; $w.SizeToContent = 'WidthAndHeight'; $w.ResizeMode = 'NoResize'
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    [void]$sp.Children.Add((New-Text 'Fit your picture' $ColText 17 $true))
    $h = New-Text 'Drag it to move it. Zoom with the slider or the mouse wheel. The square is what friends see.' $ColDim 13
    $h.Margin = '0,4,0,12'; $h.MaxWidth = 320
    [void]$sp.Children.Add($h)
    $frame = New-Object System.Windows.Controls.Border; $frame.BorderBrush = (New-Brush '#FFE5B83B'); $frame.BorderThickness = '2'; $frame.HorizontalAlignment = 'Center'
    $cv = New-Object System.Windows.Controls.Canvas; $cv.Width = $V; $cv.Height = $V; $cv.ClipToBounds = $true; $cv.Background = (New-Brush '#FF101014'); $cv.Cursor = 'SizeAll'
    $img = New-Object System.Windows.Controls.Image; $img.Source = $bi; $img.Stretch = 'Fill'
    if ([math]::Min($SrcW, $SrcH) -le 256) { [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, [System.Windows.Media.BitmapScalingMode]::NearestNeighbor) }
    [void]$cv.Children.Add($img)
    $frame.Child = $cv
    [void]$sp.Children.Add($frame)
    $sl = New-Object System.Windows.Controls.Slider; $sl.Minimum = 1; $sl.Maximum = 6; $sl.Value = 1; $sl.Margin = '0,12,0,0'; $sl.Width = $V
    [void]$sp.Children.Add($sl)
    $script:cr = @{ Img = $img; Cv = $cv; Sl = $sl; V = $V; W = $SrcW; H = $SrcH; Min = [double][math]::Min($SrcW, $SrcH); Ox = 0.0; Oy = 0.0; Drag = $false; Px = 0.0; Py = 0.0; Ok = $false; Win = $w }
    $script:cr.Place = {
        $c = $script:cr
        $S = $c.Sl.Value * $c.V / $c.Min
        $iw = $c.W * $S; $ih = $c.H * $S
        $c.Ox = [math]::Min(0.0, [math]::Max($c.V - $iw, $c.Ox)); $c.Oy = [math]::Min(0.0, [math]::Max($c.V - $ih, $c.Oy))
        $c.Img.Width = $iw; $c.Img.Height = $ih
        [System.Windows.Controls.Canvas]::SetLeft($c.Img, $c.Ox); [System.Windows.Controls.Canvas]::SetTop($c.Img, $c.Oy)
    }
    # start centred
    $S0 = $V / $script:cr.Min
    $script:cr.Ox = ($V - $SrcW * $S0) / 2; $script:cr.Oy = ($V - $SrcH * $S0) / 2
    & $script:cr.Place
    $sl.Add_ValueChanged({ param($s2, $e2)
        # zoom about the middle of the square
        $c = $script:cr
        $old = [double]$e2.OldValue; $new = [double]$e2.NewValue
        if ($old -le 0) { & $c.Place; return }
        $k = $new / $old; $m = $c.V / 2
        $c.Ox = $m - ($m - $c.Ox) * $k; $c.Oy = $m - ($m - $c.Oy) * $k
        & $c.Place
    })
    $cv.Add_MouseWheel({ param($s2, $e2) $script:cr.Sl.Value = [math]::Max(1, [math]::Min(6, $script:cr.Sl.Value + $(if ($e2.Delta -gt 0) { 0.25 } else { -0.25 }))) })
    $cv.Add_MouseLeftButtonDown({ param($s2, $e2) $p = $e2.GetPosition($script:cr.Cv); $script:cr.Drag = $true; $script:cr.Px = $p.X; $script:cr.Py = $p.Y; [void]$script:cr.Cv.CaptureMouse() })
    $cv.Add_MouseMove({ param($s2, $e2)
        if (-not $script:cr.Drag) { return }
        $p = $e2.GetPosition($script:cr.Cv)
        $script:cr.Ox += $p.X - $script:cr.Px; $script:cr.Oy += $p.Y - $script:cr.Py
        $script:cr.Px = $p.X; $script:cr.Py = $p.Y
        & $script:cr.Place
    })
    $cv.Add_MouseLeftButtonUp({ $script:cr.Drag = $false; $script:cr.Cv.ReleaseMouseCapture() })
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,14,0,0'
    foreach ($pair in @(@('Cancel', $false), @('Use this', $true))) {
        $b = New-Object System.Windows.Controls.Button; $b.Content = $pair[0]; $b.Tag = $pair[1]; $b.Padding = '16,7'; $b.FontSize = 14; $b.Margin = '8,0,0,0'
        $b.Add_Click({ param($s2, $e2) $script:cr.Ok = [bool]$s2.Tag; $script:cr.Win.Close() })
        [void]$row.Children.Add($b)
    }
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    [void]$w.ShowDialog()
    if (-not $script:cr.Ok) { return $null }
    $S = $script:cr.Sl.Value * $V / $script:cr.Min
    $side = $V / $S
    $x = [math]::Max(0, [math]::Min($SrcW - $side, -$script:cr.Ox / $S))
    $y = [math]::Max(0, [math]::Min($SrcH - $side, -$script:cr.Oy / $S))
    return @{ X = [math]::Round($x); Y = [math]::Round($y); Side = [math]::Round($side) }
}

function Complete-SocialPicture($Prof, $Ed) {
    if ($Ed.Avatar -ne 'custom:new') { return }
    $P = Get-SocialPaths $Ws
    New-SocialDir $P.ProfileDir
    $ok = $false
    try {
        Add-Type -AssemblyName System.Drawing
        $src = [System.Drawing.Image]::FromFile($Ed.File)
        try {
            $side = [math]::Min($src.Width, $src.Height)
            $sx = [int](($src.Width - $side) / 2); $sy = [int](($src.Height - $side) / 2)
            # (2026-10-17) Zoom in and move it about first; Cancel there
            # keeps the plain middle square, as before.
            $crop = $null
            try { $crop = Show-PictureCrop $Ed.File ([int]$src.Width) ([int]$src.Height) } catch { Log ('profile: crop window - ' + $_.Exception.Message) }
            if ($null -ne $crop) { $sx = [int]$crop.X; $sy = [int]$crop.Y; $side = [math]::Max(1, [int]$crop.Side) }
            $bmp = New-Object System.Drawing.Bitmap 64, 64
            $g = [System.Drawing.Graphics]::FromImage($bmp)
            # Pixel art (anything up to 256 across) keeps hard edges; a photo
            # is smoothed. Steven's own pixel mage was 138 x 150.
            if ($side -le 256) { $g.InterpolationMode = 'NearestNeighbor'; $g.PixelOffsetMode = 'Half' }
            else { $g.InterpolationMode = 'HighQualityBicubic' }
            $g.DrawImage($src, (New-Object System.Drawing.Rectangle 0, 0, 64, 64), (New-Object System.Drawing.Rectangle $sx, $sy, $side, $side), [System.Drawing.GraphicsUnit]::Pixel)
            $g.Dispose()
            $tmp = $P.Avatar + '.new'
            $bmp.Save($tmp, [System.Drawing.Imaging.ImageFormat]::Png)
            $bmp.Dispose()
        }
        finally { $src.Dispose() }
        Copy-Item -LiteralPath $tmp -Destination $P.Avatar -Force
        Remove-Item -LiteralPath $tmp -Force
        $ok = $true
    }
    catch { Log ("profile: picture could not be read - {0}" -f $_.Exception.Message) }
    if (-not $ok) {
        [void](Show-Choice $WizardName "That picture could not be opened, so your pixel icon stays.`n`nPNG, JPG, GIF and BMP all work." @('OK'))
        $Prof.Avatar = 'icon:gameboy'
        return
    }
    $tag = Publish-SocialAvatar $Ws $Prof
    if ($tag -eq '') {
        $Prof.Avatar = 'icon:gameboy'
        [void](Show-Choice $WizardName "Your picture could not be sent to GitHub (no internet?). A pixel icon is used for now; try again from Change name or picture." @('OK'))
    }
    else { $Prof.Avatar = $tag }
}

# The name and picture window. Returns @{ Ok; Name; Avatar; File } where Avatar
# is 'icon:<name>', the existing 'custom:...', or 'custom:new' with File set.
function Show-SocialEditor([string]$Title, [string]$Name, [string]$Avatar, [bool]$PictureOnly = $false) {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $Title; $w.Width = 560; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    $n1 = New-Text 'Your name' $ColText 15 $true
    $n2 = New-Text 'What friends search for. 3 to 20 letters, numbers, spaces, dots and dashes.' $ColDim 12
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Text = $Name; $tb.FontSize = 15; $tb.Margin = '0,6,0,0'; $tb.Padding = '4,3'; $tb.MaxLength = 20
    foreach ($el in @($n1, $n2, $tb)) { if ($PictureOnly) { $el.Visibility = 'Collapsed' }; [void]$sp.Children.Add($el) }
    $h = New-Text 'Picture' $ColText 15 $true; $h.Margin = $(if ($PictureOnly) { '0' } else { '0,18,0,0' })
    [void]$sp.Children.Add($h)
    $wrap = New-Object System.Windows.Controls.WrapPanel; $wrap.Margin = '0,10,0,0'
    $script:iconButtons = @()
    foreach ($n in $script:AvatarIcons) {
        $bmp = Get-PixelBitmap (Join-Path $WizardDir ('profile-' + $n + '.png'))
        if ($null -eq $bmp) { continue }
        $b = New-Object System.Windows.Controls.Button
        $b.Tag = 'icon:' + $n; $b.Margin = '0,0,8,8'; $b.Cursor = 'Hand'; $b.Width = 68; $b.Height = 60; $b.ToolTip = $n
        $img = New-Object System.Windows.Controls.Image
        Set-FitPicture $img $bmp 58 50
        $b.Content = $img
        $b.Add_Click({ param($s2, $e2) Select-ProfileIconButton ([string]$s2.Tag) })
        $script:iconButtons += $b
        [void]$wrap.Children.Add($b)
    }
    $own = New-Object System.Windows.Controls.Button
    $own.Tag = 'custom:new'; $own.Margin = '0,0,8,8'; $own.Padding = '10,6'; $own.FontSize = 12; $own.Height = 60
    $own.Content = 'My own picture...'
    if ($Avatar -like 'custom:*' -and $Avatar -ne 'custom:new') { $own.Tag = $Avatar; $own.Content = 'My own picture' }
    $script:socialOwnBtn = $own
    $own.Add_Click({
        param($s2, $e2)
        try {
            Add-Type -AssemblyName PresentationFramework
            $dlg = New-Object Microsoft.Win32.OpenFileDialog
            $dlg.Filter = 'Pictures|*.png;*.jpg;*.jpeg;*.gif;*.bmp'
            $dlg.Title = 'Choose a picture'
            if ($dlg.ShowDialog()) {
                $script:socialPicFile = $dlg.FileName
                $s2.Tag = 'custom:new'
                $s2.Content = 'My own: ' + (Split-Path -Leaf $dlg.FileName)
                Select-ProfileIconButton 'custom:new'
            }
        } catch { Log "profile: picture dialog - $_" }
    })
    $script:iconButtons += $own
    [void]$wrap.Children.Add($own)
    [void]$sp.Children.Add($wrap)
    [void]$sp.Children.Add((New-Text 'Your own picture is cut to a square and shrunk to 64 x 64 before it is sent.' $ColDim 12))

    $script:socialPicFile = ''
    $script:profEditIcon = $Avatar
    $script:profEditOk = $false
    $script:profEditWin = $w
    $script:profEditName = $tb
    Select-ProfileIconButton $Avatar

    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,14,0,0'
    $cancel = New-Object System.Windows.Controls.Button
    $cancel.Content = 'Cancel'; $cancel.Padding = '16,7'; $cancel.FontSize = 14
    $cancel.Add_Click({ $script:profEditOk = $false; $script:profEditWin.Close() })
    $save = New-Object System.Windows.Controls.Button
    $save.Content = 'Save'; $save.Padding = '16,7'; $save.FontSize = 14; $save.Margin = '8,0,0,0'
    $save.Add_Click({ $script:profEditOk = $true; $script:profEditWin.Close() })
    [void]$row.Children.Add($cancel); [void]$row.Children.Add($save)
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    [void]$w.ShowDialog()

    $out = @{ Ok = $script:profEditOk; Name = ([string]$script:profEditName.Text).Trim(); Avatar = [string]$script:profEditIcon; File = $script:socialPicFile }
    if ($out.Avatar -eq '') { $out.Avatar = 'icon:gameboy' }
    if ($out.Avatar -eq 'custom:new' -and $out.File -eq '') { $out.Avatar = 'icon:gameboy' }
    if ($out.Name -eq '') { $out.Ok = $false }
    return $out
}

# ===========================================================================
#  UPDATES                                                       (2026-10-10)
# ===========================================================================
#  The wizard only ever LOOKS. When the window opens it reads one tiny file on
#  GitHub (latest.ini) in the background and, if there is a newer version,
#  shows the bar at the top. Nothing downloads and nothing installs until
#  somebody presses Update now (Steven's call, 2026-10-10: no surprise waits
#  when the wizard is reopened). The button then closes the wizard and hands
#  over to scripts\Updater.ps1 in its own process, which downloads, checks,
#  installs and opens the wizard again.
#
#  THE LOOK RUNS IN A SECOND RUNSPACE so the window never waits on the
#  network. It only writes update\status.ini; this side reads that file on a
#  timer. The runspace never touches the window, which WPF would refuse.
#
#  IT CAN NEVER BE THE PROBLEM. Every part is wrapped. No UpdateEngine.ps1,
#  no internet, GitHub down: no bar, a line in the log, and everything else
#  works exactly as before.
# ---------------------------------------------------------------------------
$script:updPs     = $null
$script:updHandle = $null
$script:updTimer  = $null
$script:updateNote = $null

function Start-UpdatePeek {
    if (-not $script:updateOk) { return }
    if ($null -ne $script:updHandle) { return }   # one at a time
    try {
        Set-UpdateNote 'Checking GitHub...'
        $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
        try { $iss.ExecutionPolicy = 'Bypass' } catch { }
        $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace($iss)
        $rs.Open()
        $ps = [System.Management.Automation.PowerShell]::Create()
        $ps.Runspace = $rs
        # Bug reports saved while there was no internet go out on the same
        # trip. Guarded on its own: a problem there never touches the check.
        [void]$ps.AddScript('param($lib, $ws, $soc, $bug, $both) . $lib; [void](Invoke-UpdateCheck -Ws $ws -NoDownload); if ($both) { try { Update-UpdChannelInfo $ws } catch { } }; if ($bug -ne '''') { try { . $soc; . $bug; [void](Send-BugOutbox $ws) } catch { } }')
        [void]$ps.AddArgument($script:updLib)
        [void]$ps.AddArgument($Ws)
        [void]$ps.AddArgument($script:socialLib)
        [void]$ps.AddArgument($(if ($script:bugOk) { $script:bugLib } else { '' }))
        [void]$ps.AddArgument([bool]$script:adminOk)
        $script:updPs = $ps
        $script:updHandle = $ps.BeginInvoke()
        $script:updTicks = 0
        $script:updTimer = New-Object System.Windows.Threading.DispatcherTimer
        $script:updTimer.Interval = [TimeSpan]::FromMilliseconds(700)
        $script:updTimer.Add_Tick({ Invoke-UpdatePeekTick })
        $script:updTimer.Start()
    }
    catch {
        Log ("update check: could not start - {0}" -f $_.Exception.Message)
        $script:updHandle = $null
        Set-UpdateNote 'The update check could not start. Details in wizard.log.'
    }
}

function Invoke-UpdatePeekTick {
    try {
        $script:updTicks++
        if ($null -eq $script:updHandle) { $script:updTimer.Stop(); return }
        if (-not $script:updHandle.IsCompleted) {
            # About ninety seconds. The fetch itself gives up after sixty.
            if ($script:updTicks -gt 130) {
                $script:updTimer.Stop()
                Log 'update check: no answer, gave up waiting'
                Set-UpdateNote 'No answer from GitHub. Try again later.'
            }
            return
        }
        $script:updTimer.Stop()
        try { [void]$script:updPs.EndInvoke($script:updHandle) }
        catch { Log ("update check: {0}" -f $_.Exception.Message) }
        try { $script:updPs.Runspace.Dispose(); $script:updPs.Dispose() } catch { }
        $script:updPs = $null
        $script:updHandle = $null
        Show-UpdateState
        # The Admin page's Stable / Dev card shows what each channel holds,
        # which this same trip just looked up.
        if ($null -ne $script:adminPanel) { try { Render-Admin } catch { } }
    }
    catch { Log ("update check tick: {0}" -f $_.Exception.Message) }
}

# Reads update\status.ini and puts it on screen: the bar for a new version,
# one line on the Help tab for everything else.
function Show-UpdateState {
    $st = @{}
    try { $st = Read-UpdStatus $Ws } catch { }
    $state = [string]$st['state']
    $ver   = [string]$st['version']
    $msg   = [string]$st['message']
    Log ("update check: {0} (GitHub {1}, here {2})" -f $state, $ver, $WizardVersion)
    switch ($state) {
        { $_ -eq 'available' -or $_ -eq 'ready' } {
            if ($null -ne $script:updateBar) {
                $script:updateBarText.Text = $(if ($msg -ne '') { ("{0} Version {1} is ready to install. This setup has {2}." -f $msg, $ver, $WizardVersion) }
                                               else { ("Version {0} is out. This setup has {1}." -f $ver, $WizardVersion) })
                $script:updateBar.Visibility = 'Visible'
            }
            Set-FootAlert ("Update: v{0}" -f $ver) 'help'
            Set-UpdateNote ("Version {0} is out. Press Update now at the top." -f $ver)
        }
        'uptodate' {
            $line = "Up to date: version $WizardVersion."
            if ($msg -ne '') { $line += ' ' + $msg }
            Set-UpdateNote $line
        }
        'busy'    { Set-UpdateNote 'Already checking.' }
        default {
            if ($msg -ne '') { Set-UpdateNote $msg } else { Set-UpdateNote 'Could not check for updates.' }
        }
    }
}

function Set-UpdateNote([string]$Text) {
    if ($null -ne $script:updateNote) { try { $script:updateNote.Text = $Text } catch { } }
}

function Show-UpdateNotes {
    $st = @{}
    try { $st = Read-UpdStatus $Ws } catch { }
    $notes = [string]$st['notes']
    if ($notes -eq '') { $notes = 'No notes came with this version.' }
    else { $notes = '- ' + ($notes -replace ' \| ', "`n- ") }
    [void](Show-Choice $WizardName ("What's new in version {0}:`n`n{1}" -f [string]$st['version'], $notes) @('OK'))
}

# The two buttons that change files: Update now, and Go back one update. Both
# hand over to scripts\Updater.ps1 in its own process and close the wizard,
# because nothing should be replaced while this window holds it open.
function Invoke-WizardUpdate([string]$Mode, [switch]$NoAsk, [string]$Title = '', [string]$RevertChannel = '') {
    if (Test-RetroBatRunning) {
        [void](Show-Choice $WizardName 'RetroBat is open. Close it completely first, then try again.' @('OK'))
        return
    }
    $updater = Join-Path $ScriptsDir 'Updater.ps1'
    if (-not (Test-Path -LiteralPath $updater)) {
        [void](Show-Choice $WizardName 'Program\scripts\Updater.ps1 is missing, so this cannot be done from here.' @('OK'))
        return
    }
    if ($Mode -eq 'GoBack') {
        $info = $null
        try { $info = Get-UpdGoBackInfo $Ws } catch { }
        if ($null -eq $info) { [void](Show-Choice $WizardName 'There is no update to go back from.' @('OK')); return }
        $pick = Show-Choice $WizardName ("Go back from version {0} to {1}?`n`nThe wizard closes, puts the old files back and opens again. That version will not be offered again, but a newer one will." -f $info.To, $info.From) @('Go back', 'Cancel')
        if ($pick -ne 'Go back') { return }
    }
    elseif (-not $NoAsk) {
        $st = @{}
        try { $st = Read-UpdStatus $Ws } catch { }
        $pick = Show-Choice $WizardName ("Update to version {0} now?`n`nThe wizard closes, downloads what changed, installs it and opens again. Usually under a minute. Saves, games and settings are not touched, and the Help tab can go back one update." -f [string]$st['version']) @('Update now', 'Not now')
        if ($pick -ne 'Update now') { return }
    }
    try {
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $argLine = '-NoProfile -ExecutionPolicy Bypass -Command "& ''{0}'' -Mode {1} -WaitPid {2} -Relaunch"' -f ($updater -replace "'", "''"), $Mode, $PID
        if ($Title -ne '') { $argLine = $argLine.TrimEnd('"') + (" -Title '{0}'" -f ($Title -replace "'", "")) + '"' }
        if ($RevertChannel -ne '') { $argLine = $argLine.TrimEnd('"') + (' -RevertChannel ' + $RevertChannel) + '"' }
        Start-Process -FilePath $ps -ArgumentList $argLine -WindowStyle Hidden
        Log ("update: handed over to Updater.ps1, mode {0}" -f $Mode)
        $script:win.Close()
    }
    catch {
        Log ("update: could not start Updater.ps1 - {0}" -f $_.Exception.Message)
        [void](Show-Choice $WizardName "The updater could not be started.`n`nDetails are in wizard.log." @('OK'))
    }
}

# A problem inside the open window. Never closes it unless asked to.
$script:softCrashBusy = $false
function Invoke-SoftCrash($Ex) {
    if ($script:softCrashBusy) { return }
    $script:softCrashBusy = $true
    try {
        $inner = $Ex
        while ($null -ne $inner.InnerException) { $inner = $inner.InnerException }
        $msg = [string]$inner.Message
        $stack = ''
        try { if ($inner.ErrorRecord) { $stack = [string]$inner.ErrorRecord.ScriptStackTrace + "`n" + [string]$inner.ErrorRecord.InvocationInfo.PositionMessage } } catch { }
        # (2026-12-02) the outer error often carries the script line when the inner one does not
        try { if (-not $stack.Trim() -and $Ex.ErrorRecord) { $stack = [string]$Ex.ErrorRecord.ScriptStackTrace + "`n" + [string]$Ex.ErrorRecord.InvocationInfo.PositionMessage } } catch { }
        try { if (-not $stack.Trim()) { $stack = [string]$inner.StackTrace } } catch { }
        Log ("CAUGHT (window kept open): {0}" -f $msg)
        if ($stack) { Log $stack }
        $buttons = @('Keep going', 'Close the wizard')
        if ($script:bugOk) { $buttons = @('Send a report', 'Keep going', 'Close the wizard') }
        $pick = Show-Choice $WizardName ("Something went wrong:`n`n$msg`n`nThe wizard is still open. Sending a report helps get it fixed (it holds the error and the recent logs, with your Windows name taken out).") $buttons
        if ($pick -eq 'Send a report') {
            $body = New-BugReport $Ws 'Something went wrong in the wizard (sent from the error message).' $true ($msg + "`n" + $stack)
            $r = Send-BugReport $Ws (Get-BugTitle '' $msg) $body
            Log ("crash report: {0}" -f $r.Message)
            $pick = Show-Choice $WizardName ($r.Message) @('Keep going', 'Close the wizard')
        }
        if ($pick -eq 'Close the wizard') { try { $script:win.Close() } catch { } }
    }
    finally { $script:softCrashBusy = $false }
}

# ===========================================================================
#  REPORT A BUG                                                  (2026-10-10)
# ===========================================================================
#  The engine is scripts\BugReport.ps1. Sent to the private social repo as a
#  GitHub Issue; the person sees exactly what goes before it goes.
function Add-BugAction {
    if ($null -eq $script:helpPanel -or -not $script:bugOk) { return }
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,16,0,0'
    $b = New-Object System.Windows.Controls.Button
    $b.Content = 'Report a bug'; $b.Padding = '10,3'; $b.FontSize = 13; $b.VerticalAlignment = 'Top'
    $b.Add_Click({ Show-BugDialog 'bug' })
    [void]$row.Children.Add($b)
    $b2 = New-Object System.Windows.Controls.Button
    $b2.Content = 'Suggest something'; $b2.Padding = '10,3'; $b2.FontSize = 13; $b2.VerticalAlignment = 'Top'; $b2.Margin = '8,0,0,0'
    $b2.Add_Click({ Show-BugDialog 'idea' })
    [void]$row.Children.Add($b2)
    $t = New-Text 'Something broken? A feature or a game you would like? Say it here and it goes straight to whoever keeps this wizard.' $ColDim 13
    $t.Margin = '12,7,0,0'; $t.MaxWidth = 470; $t.TextWrapping = 'Wrap'
    [void]$row.Children.Add($t)
    [void]$script:helpPanel.Children.Add($row)
}

$script:BugKinds = @(
    @{ Key = 'bug';  Label = 'Bug - something is broken';     Head = 'What happened?';   Hint = 'What you were doing, and what went wrong. One line is fine.' },
    @{ Key = 'idea'; Label = 'Feature or idea';               Head = 'Your idea';        Hint = 'What would make the wizard or RetroBat better?' },
    @{ Key = 'game'; Label = 'Game request';                  Head = 'Which game?';      Hint = 'The game and its console. A reason helps, like "great 4-player party game".' }
)

function Update-BugKind {
    $k = $script:BugKinds[[math]::Max(0, $script:bugKindBox.SelectedIndex)]
    $script:bugHead.Text = $k.Head
    $script:bugHint.Text = $k.Hint
    # Logs are for bugs. A suggestion does not need them, so they start off.
    $script:bugLogs.IsChecked = ($k.Key -eq 'bug')
}

function Show-BugDialog([string]$Kind = 'bug') {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = 'Report a bug or suggest something'; $w.Width = 560; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    $kb = New-Object System.Windows.Controls.ComboBox
    $kb.FontSize = 13; $kb.Width = 260; $kb.HorizontalAlignment = 'Left'; $kb.Margin = '0,0,0,14'
    foreach ($k in $script:BugKinds) { [void]$kb.Items.Add($k.Label) }
    $script:bugKindBox = $kb
    [void]$sp.Children.Add($kb)
    $hd = New-Text '' $ColText 15 $true; $script:bugHead = $hd
    [void]$sp.Children.Add($hd)
    $hn = New-Text '' $ColDim 12; $script:bugHint = $hn
    [void]$sp.Children.Add($hn)
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.AcceptsReturn = $true; $tb.TextWrapping = 'Wrap'; $tb.Height = 110; $tb.FontSize = 14
    $tb.Margin = '0,8,0,0'; $tb.Padding = '4,3'; $tb.VerticalScrollBarVisibility = 'Auto'
    [void]$sp.Children.Add($tb)
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Content = 'Include the recent logs (they help a lot)'; $cb.IsChecked = $true
    $cb.Foreground = (New-Brush $ColText); $cb.FontSize = 13; $cb.Margin = '0,10,0,0'
    [void]$sp.Children.Add($cb)
    $n = New-Text 'Your Windows name and computer name are taken out of the logs first. Sent even in guest mode, only because you press Send.' $ColDim 12
    $n.TextWrapping = 'Wrap'; $n.Margin = '0,6,0,0'
    [void]$sp.Children.Add($n)
    $script:bugText = $tb; $script:bugLogs = $cb; $script:bugWin = $w; $script:bugChoice = ''
    $start = 0
    for ($i = 0; $i -lt $script:BugKinds.Count; $i++) { if ($script:BugKinds[$i].Key -eq $Kind) { $start = $i } }
    $kb.SelectedIndex = $start
    Update-BugKind
    $kb.Add_SelectionChanged({ Update-BugKind })
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,16,0,0'
    foreach ($label in @('See what is sent', 'Cancel', 'Send')) {
        $bb = New-Object System.Windows.Controls.Button
        $bb.Content = $label; $bb.Tag = $label; $bb.Padding = '14,6'; $bb.FontSize = 14; $bb.Margin = '8,0,0,0'
        $bb.Add_Click({
            param($s2, $e2)
            $script:bugChoice = [string]$s2.Tag
            if ($script:bugChoice -eq 'See what is sent') {
                $kk = $script:BugKinds[[math]::Max(0, $script:bugKindBox.SelectedIndex)].Key
                $body = New-BugReport $Ws ([string]$script:bugText.Text) ([bool]$script:bugLogs.IsChecked) '' $kk
                Show-BugPreview $body
                return
            }
            $script:bugWin.Close()
        })
        [void]$row.Children.Add($bb)
    }
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    [void]$w.ShowDialog()
    if ($script:bugChoice -ne 'Send') { return }
    $what = [string]$script:bugText.Text
    $kk = $script:BugKinds[[math]::Max(0, $script:bugKindBox.SelectedIndex)].Key
    $body = New-BugReport $Ws $what ([bool]$script:bugLogs.IsChecked) '' $kk
    $r = Send-BugReport $Ws (Get-BugTitle $what '' $kk) $body
    Log ("bug report: {0}" -f $r.Message)
    [void](Show-Choice $WizardName $r.Message @('OK'))
}

function Show-BugPreview([string]$Body) {
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = 'Exactly what is sent'; $w.Width = 720; $w.Height = 520
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Text = $Body; $tb.IsReadOnly = $true; $tb.FontFamily = 'Consolas'; $tb.FontSize = 12
    $tb.VerticalScrollBarVisibility = 'Auto'; $tb.HorizontalScrollBarVisibility = 'Auto'; $tb.Margin = '10'
    $w.Content = $tb
    [void]$w.ShowDialog()
}

# The Updates row on the Help tab: one line of status, Check for updates, and
# Go back one update when there is an update to go back from.
function Add-UpdateActions {
    if ($null -eq $script:helpPanel -or -not $script:updateOk) { return }
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,16,0,0'

    $b = New-Object System.Windows.Controls.Button
    $b.Content = 'Check for updates'
    $b.Padding = '10,3'; $b.FontSize = 13; $b.VerticalAlignment = 'Top'
    $b.Add_Click({ Start-UpdatePeek })
    [void]$row.Children.Add($b)

    $info = $null
    try { $info = Get-UpdGoBackInfo $Ws } catch { }
    if ($null -ne $info) {
        $b2 = New-Object System.Windows.Controls.Button
        $b2.Content = 'Go back one update'
        $b2.Padding = '10,3'; $b2.FontSize = 13; $b2.VerticalAlignment = 'Top'; $b2.Margin = '8,0,0,0'
        $b2.Add_Click({ Invoke-WizardUpdate 'GoBack' })
        [void]$row.Children.Add($b2)
    }

    $t = New-Text ("Version $WizardVersion.") $ColDim 13
    $t.Margin = '12,7,0,0'; $t.MaxWidth = 400; $t.TextWrapping = 'Wrap'
    $script:updateNote = $t
    [void]$row.Children.Add($t)
    [void]$script:helpPanel.Children.Add($row)
}


function Render-Help {
    # v3 polish (Steven, 2026-10-14): "make it look awesome". The book and the
    # name at the top with the website and the change list; what RetroBat is
    # and what the wizard is, side by side; ONE obvious way to send feedback;
    # then the tools; and the old how-it-works text folded away at the end.
    if ($null -eq $script:helpPanel) { return }
    $p = $script:helpPanel
    $p.Children.Clear()

    function New-HelpCard([string]$Edge = '#FF2E2B38') {
        $c = New-Object System.Windows.Controls.Border
        $c.Background = (New-Brush '#FF201E28'); $c.BorderBrush = (New-Brush $Edge); $c.BorderThickness = '2'
        $c.CornerRadius = '6'; $c.Padding = '20,16'; $c.Margin = '0,0,0,14'
        return $c
    }
    function New-HelpLink([string]$Text, [scriptblock]$OnClick, [double]$Size = 14) {
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.FontSize = $Size; $tb.FontWeight = 'Bold'
        $hl = New-Object System.Windows.Documents.Hyperlink
        $hl.Foreground = (New-Brush '#FFE5B83B')
        [void]$hl.Inlines.Add($Text)
        $hl.Add_Click($OnClick)
        [void]$tb.Inlines.Add($hl)
        return $tb
    }

    # --- the top ------------------------------------------------------------
    $hero = New-HelpCard '#FF6B5526'
    $hg = New-Object System.Windows.Controls.Grid
    foreach ($wd in @('Auto', '*')) {
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = $(if ($wd -eq '*') { New-Object System.Windows.GridLength(1, 'Star') } else { [System.Windows.GridLength]::Auto })
        [void]$hg.ColumnDefinitions.Add($cd)
    }
    # The book is made once per window and reused, so redrawing the page
    # never piles up animations.
    if ($null -eq $script:helpBook) {
        $script:helpBook = New-Object System.Windows.Controls.Image
        $script:helpBook.Stretch = 'None'; $script:helpBook.VerticalAlignment = 'Center'; $script:helpBook.Margin = '0,0,22,0'
        [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($script:helpBook, 'NearestNeighbor')
        Add-IconArt $script:helpBook 'icon-book' 3 'always'
        Update-PlayScale -Force
    }
    else { try { [void]([System.Windows.Controls.Panel]$script:helpBook.Parent).Children.Remove($script:helpBook) } catch { } }
    [System.Windows.Controls.Grid]::SetColumn($script:helpBook, 0)
    [void]$hg.Children.Add($script:helpBook)
    $ht = New-Object System.Windows.Controls.StackPanel; $ht.VerticalAlignment = 'Center'
    [void]$ht.Children.Add((New-Text 'The RetroBat Wizard' $ColText 28 $true))
    $vt = New-Text ("Version {0}" -f $WizardVersion) $ColDim 13; $vt.Margin = '0,2,0,12'
    [void]$ht.Children.Add($vt)
    $lr = New-Object System.Windows.Controls.StackPanel; $lr.Orientation = 'Horizontal'
    $site = New-Object System.Windows.Controls.Button
    $site.Content = 'Visit the website'; $site.FontSize = 15; $site.FontWeight = 'Bold'; $site.Padding = '18,8'
    $site.Background = (New-Brush '#FFE5B83B'); $site.Foreground = (New-Brush '#FF1B1B22'); $site.BorderBrush = (New-Brush '#FF7A5F18')
    $site.Add_Click({ try { Start-Process $script:SiteUrl } catch { Log ('help: website - ' + $_.Exception.Message) } })
    [void]$lr.Children.Add($site)
    $cl = New-HelpLink "What's new in each version" { try { Start-Process $script:ChangelogUrl } catch { } } 14
    $cl.Margin = '18,0,0,0'; $cl.VerticalAlignment = 'Center'
    [void]$lr.Children.Add($cl)
    [void]$ht.Children.Add($lr)
    [System.Windows.Controls.Grid]::SetColumn($ht, 1)
    [void]$hg.Children.Add($ht)
    $hero.Child = $hg
    [void]$p.Children.Add($hero)

    # --- what it is ------------------------------------------------------------
    $two = New-Object System.Windows.Controls.Primitives.UniformGrid; $two.Columns = 2
    foreach ($pair in @(
            @('What RetroBat is', 'RetroBat is the front end: the menus you scroll through on the TV. Behind it, emulators do the real work. They are programs that act like the old consoles, and they are what actually run the games. RetroBat ties them all together, so one menu and one controller reach every console.'),
            @('What the Wizard is', 'The Wizard turns RetroBat into a plug-and-play machine. Steven built it with Claude to live on one hard drive: plug it into a Windows computer, press Play, and everything is already set up, from the controllers to the saves. Nothing gets installed and it works on its own. Most of all it is made for getting people together, with the co-op and party games of the past, on one couch or online with friends.')
        )) {
        $c = New-HelpCard
        $c.Margin = $(if ($two.Children.Count -eq 0) { '0,0,7,14' } else { '7,0,0,14' })
        $st = New-Object System.Windows.Controls.StackPanel
        $h = New-Text $pair[0] '#FFE5B83B' 17 $true; $h.Margin = '0,0,0,8'
        [void]$st.Children.Add($h)
        $t = New-Text $pair[1] $ColText 14; $t.LineHeight = 21
        [void]$st.Children.Add($t)
        # 3.3 (Steven's flag): the how-it-works text opens in its own window
        # from here, instead of a fold at the bottom of the page.
        if ($pair[0] -eq 'What the Wizard is' -and $script:helpOk) {
            $hl = New-HelpLink 'How this setup works' { Show-HowItWorks } 14
            $hl.Margin = '0,12,0,0'
            [void]$st.Children.Add($hl)
        }
        $c.Child = $st
        [void]$two.Children.Add($c)
    }
    [void]$p.Children.Add($two)

    # --- feedback ------------------------------------------------------------
    if ($script:bugOk) {
        $fc = New-HelpCard '#FF6B5526'
        $fs = New-Object System.Windows.Controls.StackPanel
        [void]$fs.Children.Add((New-HelpLink 'Send feedback' { Show-BugDialog 'bug' } 20))
        $ft = New-Text 'Something broken, an idea, or a game you wish was on here? Say it and it goes straight to whoever looks after this wizard. You see exactly what gets sent before it goes.' $ColDim 14
        $ft.Margin = '0,6,0,0'
        [void]$fs.Children.Add($ft)
        $fc.Child = $fs
        [void]$p.Children.Add($fc)
    }

    # --- the tools -----------------------------------------------------------
    $th = New-Text 'TOOLS' $ColDim 12 $true; $th.Margin = '2,6,0,0'
    [void]$p.Children.Add($th)
    Add-HelpActions
}

# How this setup works, in its own window (3.3). The words are in
# scripts\HelpText.ps1, which Buttons\Show Help.bat prints too.
function Show-HowItWorks {
    try { Show-HowItWorksWindow } catch { Log ("help: how it works - {0}" -f $_.Exception.Message) }
}
function Show-HowItWorksWindow {
    $sections = @()
    try { $sections = @(Get-HelpSections -WizardName $WizardName -Version $WizardVersion) } catch { Log ("help: {0}" -f $_.Exception.Message) }
    if ($sections.Count -eq 0) { [void](Show-Choice $WizardName 'The help text (scripts\HelpText.ps1) is missing from this setup.' @('OK')); return }
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = 'How this setup works'; $w.Width = 680; $w.Height = 640
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg)
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '24,20,24,18'
    $ok = New-Object System.Windows.Controls.Button
    $ok.Content = 'Close'; $ok.Padding = '18,5'; $ok.FontSize = 14; $ok.HorizontalAlignment = 'Right'; $ok.Margin = '0,14,0,0'; $ok.IsDefault = $true; $ok.IsCancel = $true
    $ok.Add_Click({ $w.Close() }.GetNewClosure())
    [System.Windows.Controls.DockPanel]::SetDock($ok, 'Bottom'); [void]$dp.Children.Add($ok)
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'
    $body = New-Object System.Windows.Controls.StackPanel
    [void]$body.Children.Add((New-Text 'How this setup works' '#FFE5B83B' 22 $true))
    foreach ($sec in $sections) {
        $heading = [string]$sec.heading
        if ($heading -ne '') { $hh = New-Text $heading $ColText 14 $true; $hh.Margin = '0,16,0,4'; [void]$body.Children.Add($hh) }
        $tl = New-Text ((@($sec.lines) | ForEach-Object { [string]$_ }) -join ' ') $ColDim 14
        $tl.TextWrapping = 'Wrap'; $tl.LineHeight = 21; $tl.Margin = $(if ($heading -eq '') { '0,18,0,0' } else { '0' })
        [void]$body.Children.Add($tl)
    }
    $sv.Content = $body
    [void]$dp.Children.Add($sv)
    $w.Content = $dp
    try { if ($null -ne $script:win -and $script:win.IsVisible) { $w.Owner = $script:win; $w.WindowStartupLocation = 'CenterOwner' } } catch { }
    [void]$w.ShowDialog()
}


# MISSING GAMES (3.2, Steven's flag): games on this setup that RetroBat is
# not showing, each with the reason and a fix where one is safe. Looked for
# only when asked (it walks every console folder). scripts\MissingGames.ps1.
function Add-MissingGamesCard {
    if (-not (Test-Path -LiteralPath (Join-Path $ScriptsDir 'MissingGames.ps1'))) { return }
    $card = New-Object System.Windows.Controls.Border
    $card.Background = (New-Brush $ColPanel); $card.CornerRadius = '6'; $card.Padding = '14,10'; $card.Margin = '0,0,0,10'
    $inner = New-Object System.Windows.Controls.StackPanel
    [void]$inner.Children.Add((New-Text 'Orphaned games' $ColText 14 $true))
    $t = New-Text 'A game that is on this setup but not in RetroBat: in the wrong console folder, a file type that console does not read, or hidden. This looks through every console folder and says why, with a fix where one is safe. Files that belong to a game beside them are left out, and anything you mark Not orphaned stays out.' $ColDim 13
    $t.Margin = '0,3,0,0'; $t.TextWrapping = 'Wrap'
    [void]$inner.Children.Add($t)
    $b = New-Object System.Windows.Controls.Button
    $b.Content = 'Check for orphaned games'; $b.Padding = '12,5'; $b.FontSize = 13; $b.Margin = '0,8,0,2'; $b.HorizontalAlignment = 'Left'
    $b.Add_Click({ Invoke-MissingGames })
    [void]$inner.Children.Add($b)
    $card.Child = $inner
    [void]$script:healthPanel.Children.Add($card)
}

function Invoke-MissingGames {
    $r = Invoke-EngineWork 'looking for orphaned games' @('GameLibrary.ps1', 'MissingGames.ps1') 'Find-MissingGames $args[0] $args[1]' @($Root, $Ws)
    if ($null -eq $r) { [void](Show-Choice $WizardName 'That did not finish. Details are in wizard.log.' @('OK')); return }
    Log ("missing games: {0}" -f $r.Message)
    if (@($r.Items).Count -eq 0) { [void](Show-Choice $WizardName ([string]$r.Message) @('OK')); return }
    Show-MissingGames $r
}

function Show-MissingGames($Found) {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $WizardName; $w.Width = 760; $w.Height = 600
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'
    $hd = New-Text ([string]$Found.Message + ' Fixes move a file into the right console folder or show a hidden game again; nothing is ever deleted or replaced. Not orphaned hides one from this list for good (Settings\orphans-ignore.txt).') $ColText 14
    $hd.Margin = '0,0,0,10'; $hd.TextWrapping = 'Wrap'
    [System.Windows.Controls.DockPanel]::SetDock($hd, 'Top'); [void]$dp.Children.Add($hd)
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,12,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom')
    $script:mgWin = $w; $script:mgRows = @()
    $fixable = @($Found.Items | Where-Object { [string]$_.Fix -ne '' })
    if ($fixable.Count -gt 1) {
        $fa = New-Object System.Windows.Controls.Button; $fa.Content = ('Fix all {0}' -f $fixable.Count); $fa.Padding = '16,7'; $fa.FontSize = 14; $fa.Margin = '0,0,8,0'
        $fa.Add_Click({
            if (Test-RetroBatRunning) { [void](Show-Choice $WizardName 'RetroBat is open. Close it completely first: it rewrites its game lists when it exits.' @('OK')); return }
            foreach ($rw in @($script:mgRows)) { if ($rw.Button.IsEnabled) { Invoke-MissingFix $rw } }
        })
        [void]$row.Children.Add($fa)
    }
    $cl = New-Object System.Windows.Controls.Button; $cl.Content = 'Close'; $cl.Padding = '16,7'; $cl.FontSize = 14
    $cl.Add_Click({ $script:mgWin.Close() })
    [void]$row.Children.Add($cl)
    [void]$dp.Children.Add($row)
    $list = New-Object System.Windows.Controls.StackPanel
    foreach ($it in @($Found.Items)) {
        $bd = New-Object System.Windows.Controls.Border; $bd.Background = (New-Brush $ColPanel); $bd.CornerRadius = '6'; $bd.Padding = '12,8'; $bd.Margin = '0,0,0,6'
        $rp = New-Object System.Windows.Controls.DockPanel
        $info = New-Object System.Windows.Controls.StackPanel
        [void]$info.Children.Add((New-Text ('roms\' + [string]$it.Show) $ColText 13 $true))
        $why = New-Text ([string]$it.Reason) $ColDim 12; $why.TextWrapping = 'Wrap'
        [void]$info.Children.Add($why)
        $fb = $null
        # (2026-11-30) "it's not actually orphaned": leave it out of this list from now on
        $nb = New-Object System.Windows.Controls.Button; $nb.Padding = '10,3'; $nb.FontSize = 12; $nb.VerticalAlignment = 'Center'; $nb.Margin = '10,0,0,0'
        $nb.Content = 'Not orphaned'; $nb.ToolTip = 'It belongs here: leave it out of this check from now on'
        $nb.Tag = [pscustomobject]@{ Show = [string]$it.Show; Box = $bd }
        $nb.Add_Click({ param($s2, $e2)
            try {
                if (-not (Get-Command Add-MgIgnore -ErrorAction SilentlyContinue)) { . (Join-Path $ScriptsDir 'GameLibrary.ps1'); . (Join-Path $ScriptsDir 'MissingGames.ps1') }
                Add-MgIgnore $Ws $s2.Tag.Show; $s2.Tag.Box.Visibility = 'Collapsed'; Log ('orphaned games: not orphaned - ' + $s2.Tag.Show)
            } catch { Log ('orphaned games: ignore - ' + $_.Exception.Message) }
        })
        [System.Windows.Controls.DockPanel]::SetDock($nb, 'Right'); [void]$rp.Children.Add($nb)
        if ([string]$it.Fix -ne '') {
            $fb = New-Object System.Windows.Controls.Button; $fb.Padding = '10,3'; $fb.FontSize = 12; $fb.VerticalAlignment = 'Center'; $fb.Margin = '10,0,0,0'
            $fb.Content = $(if ($it.Fix -eq 'move') { 'Move to ' + [string]$it.To } else { 'Show it again' })
            [System.Windows.Controls.DockPanel]::SetDock($fb, 'Right'); [void]$rp.Children.Add($fb)
        }
        [void]$rp.Children.Add($info)
        $bd.Child = $rp
        [void]$list.Children.Add($bd)
        if ($null -ne $fb) {
            $rw = [pscustomobject]@{ Item = $it; Button = $fb; Why = $why }
            $fb.Tag = $rw
            $fb.Add_Click({ param($s2, $e2) Invoke-MissingFix $s2.Tag })
            $script:mgRows += $rw
        }
    }
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'; $sv.Content = $list
    [void]$dp.Children.Add($sv)
    $w.Content = $dp
    [void]$w.ShowDialog()
}

function Invoke-MissingFix($Row) {
    if (Test-RetroBatRunning) { [void](Show-Choice $WizardName 'RetroBat is open. Close it completely first: it rewrites its game lists when it exits.' @('OK')); return }
    if (-not (Get-Command Repair-MissingGame -ErrorAction SilentlyContinue)) { . (Join-Path $ScriptsDir 'GameLibrary.ps1'); . (Join-Path $ScriptsDir 'MissingGames.ps1') }
    $r = Repair-MissingGame $Row.Item
    Log ("missing games: fix {0} '{1}' - {2}" -f $Row.Item.Fix, $Row.Item.Show, $r.Message)
    $Row.Why.Text = [string]$r.Message
    $Row.Why.Foreground = (New-Brush $(if ($r.Ok) { $ColOnline } else { $ColAway }))
    if ($r.Ok) { $Row.Button.IsEnabled = $false }
}

# Breath of the Wild's own lines in Settings\game-settings.ini (3.2): Vulkan
# (video_renderer 1) and Cemu's async shaders (async_texture 1), under each
# BotW file found in roms\wiiu. Only adds what is missing, never inside the
# block PLAY writes. Returns how many lines were added.
function Set-BotwGameSettings {
    $added = 0
    try {
        $wiiu = Join-Path (Join-Path $Root 'roms') 'wiiu'
        $gsPath = Join-Path (Join-Path $Ws 'Settings') 'game-settings.ini'
        if (-not (Test-Path -LiteralPath $wiiu) -or -not (Test-Path -LiteralPath $gsPath)) { return 0 }
        $names = @()
        foreach ($f in @(Get-ChildItem -LiteralPath $wiiu -File -ErrorAction SilentlyContinue)) {
            if ($f.Name -match 'Breath of the Wild' -and $f.Extension -match '^\.(wux|wud|wua|iso|rpx)$') { $names += $f.Name }
        }
        foreach ($d in @(Get-ChildItem -LiteralPath $wiiu -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Breath of the Wild' })) {
            foreach ($r in @(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -Filter '*.rpx' -ErrorAction SilentlyContinue | Select-Object -First 1)) {
                $names += ($r.FullName.Substring($wiiu.TrimEnd('\', '/').Length + 1) -replace '\\', '/')
            }
        }
        if ($names.Count -eq 0) { return 0 }
        $t = [System.IO.File]::ReadAllText($gsPath)
        $nl = $(if ($t.Contains("`r`n")) { "`r`n" } else { "`n" })
        $new = @()
        foreach ($n in $names) {
            foreach ($kv in @(@('video_renderer', '1'), @('async_texture', '1'))) {
                $k = ('wiiu[{0}].{1}' -f $n, $kv[0])
                if ($t -notmatch ('(?m)^\s*' + [regex]::Escape($k) + '\s*=')) { $new += ($k + ' = ' + $kv[1]) }
            }
        }
        if ($new.Count -eq 0) { return 0 }
        $add = '; Breath of the Wild: Vulkan and async shaders (the Set up Breath of the Wild button)' + $nl + (($new | ForEach-Object { $_ + $nl }) -join '')
        $at = $t.IndexOf('; === BEGIN: written by PLAY')
        if ($at -ge 0) { $t = $t.Substring(0, $at) + $add + $t.Substring($at) }
        elseif ($t -match '(?m)^\[game-settings\]') { $t = $t.TrimEnd() + $nl + $add }
        else { $t = $t.TrimEnd() + $nl + $nl + '[game-settings]' + $nl + $add }
        $arch = Join-Path (Join-Path $Ws 'Backups') 'Archive'
        if (-not (Test-Path -LiteralPath $arch)) { [void](New-Item -ItemType Directory -Path $arch -Force) }
        Copy-Item -LiteralPath $gsPath -Destination (Join-Path $arch ('game-settings_botw_{0}.ini' -f (Get-Date -Format 'yyyy-MM-dd_HHmmss'))) -Force
        [System.IO.File]::WriteAllText($gsPath, $t)
        $added = $new.Count
        Log ("botw: {0} line(s) added to game-settings.ini: {1}" -f $added, ($new -join ' | '))
    }
    catch { Log ("botw: game settings not written - {0}" -f $_.Exception.Message) }
    return $added
}

function Render-Status {
    $s = $script:uiStatus
    $script:lightsPanel.Children.Clear()
    $script:healthPanel.Children.Clear()
    if ($null -eq $s) {
        [void]$script:lightsPanel.Children.Add((New-Text 'The health check could not run - see wizard.log.' $ColDim 14))
        return
    }
    Render-PlaySummary $s

    foreach ($p in $s.checks.PSObject.Properties) {
        $c = $p.Value

        # Health tab: a card per check with detail and a fix button
        $card = New-Object System.Windows.Controls.Border
        $card.Background = (New-Brush $ColPanel); $card.CornerRadius = '6'
        $card.Padding = '14,10'; $card.Margin = '0,0,0,10'
        $inner = New-Object System.Windows.Controls.StackPanel
        $head = New-Object System.Windows.Controls.StackPanel
        $head.Orientation = 'Horizontal'
        [void]$head.Children.Add((New-StatusLight ([string]$c.status) '0,3,10,0'))
        [void]$head.Children.Add((New-Text ("{0}  -  {1}" -f $c.title, $c.summary) $ColText 14 $true))
        [void]$inner.Children.Add($head)
        foreach ($d in @($c.detail)) {
            $dt = New-Text ([string]$d) $ColDim 13
            $dt.Margin = '22,3,0,0'
            [void]$inner.Children.Add($dt)
        }
        if ($script:fixMap.ContainsKey($p.Name) -and ([string]$c.status) -in @('warn','bad')) {
            $fb = New-Object System.Windows.Controls.Button
            $fb.Content = $script:fixMap[$p.Name][1]; $fb.Padding = '12,5'; $fb.FontSize = 13
            $fb.Margin = '22,8,0,2'; $fb.HorizontalAlignment = 'Left'
            $fb.Tag = $p.Name
            $fb.Add_Click({
                param($s2, $e2)
                $key = [string]$s2.Tag
                if (($script:needsClosed -contains $key) -and (Test-RetroBatRunning)) {
                    [void](Show-Choice $WizardName 'RetroBat is open. Close it completely first - EmulationStation throws away settings changes when it exits.' @('OK'))
                    return
                }
                $script:refreshNote.Text = 'Working...'
                $script:win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)
                [void](Invoke-Step $script:fixMap[$key][0] $script:fixMap[$key][1])
                $script:uiStatus = Invoke-Health
                Render-Status
                $script:refreshNote.Text = 'Done. Details are in wizard.log.'
            })
            [void]$inner.Children.Add($fb)
        }
        $card.Child = $inner
        [void]$script:healthPanel.Children.Add($card)
    }
    Add-MissingGamesCard
    $foot = "$($s.machine)"
    if ($s.profile) { $foot += "  |  $($s.profile)" }
    if ($s.tier)    { $foot += "  |  $(([string]$s.tier).ToUpper()) tier" }
    $foot += "  |  overall: $(([string]$s.overall).ToUpper())  |  checked $($s.generated)"
    $script:footer.Text = $foot
    Update-FootChips $s
}


# ===========================================================================
#  The Machine tab  (Phase 4)
# ---------------------------------------------------------------------------
#  A window over the machine profile system, nothing more. It reads what
#  ProfileEngine.ps1 resolves and, on Apply, writes at most two things into
#  this machine's profile file (the tier line and the [console-tiers]
#  section) and then runs Apply-Settings, which is the same script the
#  Apply My Settings button runs. Every change is still one readable line in
#  a text file afterwards, which is the point.
#
#  NOTHING IS WRITTEN UNTIL "Apply changes" IS PRESSED.
# ===========================================================================

$script:TierNames   = @('low', 'medium', 'high')
$script:choiceCache = @{}
$script:choiceValues = @{}
$script:advancedOpen = $false

function New-SectionHeader([string]$t) {
    $tb = New-Text $t $ColText 15 $true
    $tb.Margin = '0,18,0,4'
    return $tb
}

function New-LabelledRow([string]$label, [string]$value) {
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,2'
    $l = New-Text $label $ColDim 13; $l.Width = 130
    [void]$row.Children.Add($l)
    [void]$row.Children.Add((New-Text $value $ColText 13))
    return $row
}

# Reads the profile system without writing anything, and takes a copy of the
# two things this tab can change so Undo and the dirty check have something
# to compare against.
function Initialize-Profiles {
    $script:mp = $null
    try { $script:mp = Resolve-MachineProfile -Root $Root -NoWrite }
    catch { Log "machine tab: could not resolve the machine profile: $_" }

    $script:consoles = @()
    try { $script:consoles = @(Get-ProfileConsoles -Root $Root) } catch { }

    $script:origTier         = ''
    $script:origConsoleTiers = @{}
    $script:pendingConsoleTiers = @{}
    $script:origOverrides    = @{}
    $script:pendingOverrides = @{}
    $script:origGameSettings    = @{}
    $script:pendingGameSettings = @{}
    # Controllers are a DRIVE fact, not a profile one: they live in
    # _Wizard\Settings\controllers.ini and every computer shares them.
    # Keyed "console|game key", value = kind name. Pending holds only the
    # games changed on this visit; each carries Console, Path, Name, Kind.
    $script:origControllers    = @{}
    $script:pendingControllers = @{}
    if ($script:gameInfoOk) {
        try {
            $asg = Get-ControllerAssignments $Root
            foreach ($c in $asg.Keys) { foreach ($k in $asg[$c].Keys) { $script:origControllers[$c + '|' + $k] = [string]$asg[$c][$k] } }
        }
        catch { Log "machine tab: could not read controllers.ini: $_" }
    }
    $script:advancedBuilt    = $false
    if ($script:mp -and $script:mp.Ok) {
        $script:origTier = [string]$script:mp.Tier
        foreach ($c in $script:consoles) {
            $v = ''
            if ($script:mp.ConsoleTiers -and $script:mp.ConsoleTiers.ContainsKey($c)) {
                $v = [string]$script:mp.ConsoleTiers[$c]
            }
            $script:origConsoleTiers[$c]    = $v
            $script:pendingConsoleTiers[$c] = $v
        }
    }
    $script:pendingTier = $script:origTier

    # The pinned settings are read from the FILE, not from the merged result:
    # a pin can legitimately hold the same value the tier already gives, and
    # the merged result cannot tell those two apart.
    if ($script:mp -and $script:mp.ProfileFile -and (Test-Path -LiteralPath $script:mp.ProfileFile)) {
        $ini = Read-ProfileIni $script:mp.ProfileFile
        if ($ini.Contains('overrides')) {
            foreach ($k in ($ini['overrides']).Keys) {
                $script:origOverrides[$k]    = [string](($ini['overrides'])[$k])
                $script:pendingOverrides[$k] = [string](($ini['overrides'])[$k])
            }
        }
        # Only the profile's OWN per-game lines. The shared ones in
        # machine\game-settings.ini are read by the engine and applied, but
        # they are not this profile's to edit, so the tab never shows them as
        # its own and can never accidentally copy them in here.
        if ($ini.Contains('game-settings')) {
            foreach ($k in ($ini['game-settings']).Keys) {
                $script:origGameSettings[$k]    = [string](($ini['game-settings'])[$k])
                $script:pendingGameSettings[$k] = [string](($ini['game-settings'])[$k])
            }
        }
    }
}

function Update-TierHighlight {
    foreach ($b in @($script:tierButtons)) {
        if ([string]$b.Tag -eq $script:pendingTier) {
            $b.Background = (New-Brush '#FF2FA84F'); $b.Foreground = (New-Brush '#FFFFFFFF')
        }
        else {
            $b.Background = (New-Brush '#FF33333E'); $b.Foreground = (New-Brush $ColText)
        }
    }
}

function Update-ProfileDirty {
    $changes = @()
    if ($script:pendingTier -ne $script:origTier) {
        $changes += "this computer to $($script:pendingTier.ToUpper())"
    }
    foreach ($c in @($script:pendingConsoleTiers.Keys)) {
        $now = [string]$script:pendingConsoleTiers[$c]
        $was = [string]$script:origConsoleTiers[$c]
        if ($now -ne $was) {
            if ($now -eq '') { $changes += "$c back to this computer's tier" }
            else             { $changes += "$c to $($now.ToUpper())" }
        }
    }
    $pinChanges = 0
    foreach ($k in @($script:pendingOverrides.Keys)) {
        if (-not $script:origOverrides.ContainsKey($k)) { $pinChanges++ }
        elseif ([string]$script:pendingOverrides[$k] -ne [string]$script:origOverrides[$k]) { $pinChanges++ }
    }
    foreach ($k in @($script:origOverrides.Keys)) {
        if (-not $script:pendingOverrides.ContainsKey($k)) { $pinChanges++ }
    }
    if ($pinChanges -eq 1) { $changes += '1 individual setting' }
    elseif ($pinChanges -gt 1) { $changes += "$pinChanges individual settings" }

    $gameChanges = 0
    foreach ($k in @($script:pendingGameSettings.Keys)) {
        if (-not $script:origGameSettings.ContainsKey($k)) { $gameChanges++ }
        elseif ([string]$script:pendingGameSettings[$k] -ne [string]$script:origGameSettings[$k]) { $gameChanges++ }
    }
    foreach ($k in @($script:origGameSettings.Keys)) {
        if (-not $script:pendingGameSettings.ContainsKey($k)) { $gameChanges++ }
    }
    if ($gameChanges -eq 1) { $changes += '1 setting for one game' }
    elseif ($gameChanges -gt 1) { $changes += "$gameChanges settings for single games" }

    $ctlChanges = 0
    foreach ($k in @($script:pendingControllers.Keys)) {
        if ([string]$script:pendingControllers[$k].Kind -ne [string]$script:origControllers[$k]) { $ctlChanges++ }
    }
    if ($ctlChanges -eq 1) { $changes += "1 game's controllers" }
    elseif ($ctlChanges -gt 1) { $changes += "$ctlChanges games' controllers" }

    if ($changes.Count -gt 0) {
        $script:profileBarText.Text = ("Not saved yet: " + ($changes -join ', '))
        $script:profileBar.Visibility = 'Visible'
    }
    else {
        $script:profileBar.Visibility = 'Collapsed'
    }
}

function Render-Profiles {
    $script:profileLoading = $true
    $panel = $script:profilePanel
    $panel.Children.Clear()
    $script:tierButtons = @()

    $mp = $script:mp
    if ($null -eq $mp -or -not $mp.Ok) {
        [void]$panel.Children.Add((New-Text 'The machine settings could not be read. Everything else still works - see wizard.log.' $ColDim 14))
        $script:profileBar.Visibility = 'Collapsed'
        $script:profileLoading = $false
        return
    }

    # --- this computer ------------------------------------------------------
    [void]$panel.Children.Add((New-SectionHeader 'This computer'))
    [void]$panel.Children.Add((New-LabelledRow 'Name'          ([string]$mp.Machine)))
    [void]$panel.Children.Add((New-LabelledRow 'Graphics card' ([string]$mp.Gpu)))
    [void]$panel.Children.Add((New-LabelledRow 'Brand rules'   ([string]$mp.Vendor)))
    if ($mp.Created) {
        [void]$panel.Children.Add((New-LabelledRow 'Machine' 'none yet, Apply changes will create one'))
    }
    else {
        [void]$panel.Children.Add((New-LabelledRow 'Machine' ([System.IO.Path]::GetFileNameWithoutExtension([string]$mp.ProfileFile))))
    }
    foreach ($m in @($mp.Messages)) {
        $t = New-Text ([string]$m) '#FFE5B83B' 13
        $t.Margin = '0,6,0,0'
        [void]$panel.Children.Add($t)
    }
    # Play and the wizard on this computer (moved here from Help, 3.3)
    Add-LocalSetupAction $panel

    # --- machine tier -------------------------------------------------------
    [void]$panel.Children.Add((New-SectionHeader 'How hard this computer is pushed'))
    [void]$panel.Children.Add((New-Text ('Low favours smoothness, High favours picture quality. This is the starting point for all {0} consoles below.' -f @($script:consoles).Count) $ColDim 13))
    $tierRow = New-Object System.Windows.Controls.StackPanel
    $tierRow.Orientation = 'Horizontal'; $tierRow.Margin = '0,10,0,0'
    foreach ($t in $script:TierNames) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $t.ToUpper(); $b.Width = 110; $b.Height = 34; $b.FontSize = 14
        $b.Margin = '0,0,8,0'; $b.BorderThickness = '0'; $b.Cursor = 'Hand'; $b.Tag = $t
        $b.Add_Click({
            param($s2, $e2)
            $script:pendingTier = [string]$s2.Tag
            Update-TierHighlight
            Update-ProfileDirty
        })
        $script:tierButtons += $b
        [void]$tierRow.Children.Add($b)
    }
    [void]$panel.Children.Add($tierRow)
    Update-TierHighlight

    # --- per-console tiers --------------------------------------------------
    [void]$panel.Children.Add((New-SectionHeader 'One console at a different tier'))
    [void]$panel.Children.Add((New-Text 'For when the computer is fine except for one emulator. Try this before pinning individual settings: it is one line, and that console keeps improving whenever its tier file improves.' $ColDim 13))
    foreach ($c in @($script:consoles)) {
        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'; $row.Margin = '0,7,0,0'
        $l = New-Text $c $ColText 13; $l.Width = 130; $l.Margin = '0,5,0,0'
        [void]$row.Children.Add($l)
        $cb = New-Object System.Windows.Controls.ComboBox
        $cb.Width = 210; $cb.FontSize = 13; $cb.Tag = $c
        [void]$cb.Items.Add('same as this computer')
        foreach ($t in $script:TierNames) { [void]$cb.Items.Add($t) }
        $cur = [string]$script:pendingConsoleTiers[$c]
        if ($cur -eq '') { $cb.SelectedIndex = 0 } else { $cb.SelectedItem = $cur }
        $cb.Add_SelectionChanged({
            param($s2, $e2)
            if ($script:profileLoading) { return }
            $v = [string]$s2.SelectedItem
            if ($v -eq 'same as this computer') { $v = '' }
            $script:pendingConsoleTiers[[string]$s2.Tag] = $v
            Update-ProfileDirty
        })
        [void]$row.Children.Add($cb)
        [void]$panel.Children.Add($row)
    }

    # --- advanced: individual settings --------------------------------------
    #  Breath of the Wild's button used to sit out here on the main page. It
    #  moved inside the Advanced section on 2026-09-18: it is one game on one
    #  emulator, and the front of this tab is for the things that affect
    #  everything.
    # Built only when the section is actually opened. Reading es_features.cfg
    # means parsing 1.4 MB of XML, and there is no reason to make the window
    # slow to open for something most visits never touch.
    $exp = New-Object System.Windows.Controls.Expander
    $exp.Margin = '0,22,0,0'; $exp.FontSize = 15
    $exp.Foreground = (New-Brush $ColText)
    $exp.Header = 'Advanced: individual settings, one game at a time, Breath of the Wild'
    $advPanel = New-Object System.Windows.Controls.StackPanel
    $advPanel.Margin = '0,8,0,0'
    $exp.Content = $advPanel
    $script:advancedPanel = $advPanel
    $script:advancedBuilt = $false
    $exp.Add_Expanded({ $script:advancedOpen = $true;  Build-AdvancedEditor })
    $exp.Add_Collapsed({ $script:advancedOpen = $false })
    [void]$panel.Children.Add($exp)
    if ($script:advancedOpen) { $exp.IsExpanded = $true }

    # --- every profile on the drive ------------------------------------------
    #  This used to be a list of "other computers this drive has been plugged
    #  into", with a Delete button and nothing else, which described what the
    #  files ARE rather than what they are FOR. A profile is a set of settings
    #  with a name on it, and the useful things to do with one are: use it,
    #  rename it, throw it away, or start a new one.
    # (2026-10-17) On a setup that lives on this computer, other computers
    # do not come into it, so the list folds away under Advanced.
    $isPortable = $true
    try { $isPortable = Get-SetupPortable } catch { }
    # The drive letter belongs with the other several-computers things (3.3).
    if ($isPortable) { Render-ProfileList $panel; Add-PortableSwitch $panel $true; Add-DriveLetterAction $panel }
    else {
        $ex2 = New-Object System.Windows.Controls.Expander
        $ex2.Margin = '0,22,0,0'; $ex2.FontSize = 15; $ex2.Foreground = (New-Brush $ColText)
        $ex2.Header = 'Advanced: using this setup on more than one computer'
        $in2 = New-Object System.Windows.Controls.StackPanel; $in2.Margin = '0,8,0,0'
        Add-PortableSwitch $in2 $false
        Add-DriveLetterAction $in2
        Render-ProfileList $in2
        $ex2.Content = $in2
        [void]$panel.Children.Add($ex2)
    }

    Update-ProfileDirty
    $script:profileLoading = $false
}

# ===========================================================================
#  THE PROFILE LIST                                   (rebuilt 2026-09-18)
# ===========================================================================
#  A profile is a named set of settings. Four things are worth doing with
#  one, and until now only the last was possible:
#
#      Use this one   run the drive as this profile on whatever computer it
#                     is plugged into. Written to machine\pinned.txt
#      Rename         the 'name =' line and the file, together
#      Delete         moved into Cache\Trash, never deleted
#      New            an empty profile tied to no computer at all
#
#  THE ICONS. Each profile wears a little pixel controller. Nobody chooses
#  it: Get-ProfileIcon picks the same one every time from the name, so a
#  list of profiles is telling apart at a glance without anybody doing any
#  work. An 'icon =' line in the profile overrules it, which is where a
#  future set of pixel characters would plug in.
#
#  AUTOMATIC IS STILL THE DEFAULT. With no pin, the drive picks the profile
#  matching the computer, exactly as it always has. The pin is a deliberate
#  override and says so, on screen and in machine\pinned.txt.
# ---------------------------------------------------------------------------
# The one switch for "is this a carry-about drive" after setup.
function Add-PortableSwitch($panel, [bool]$On) {
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Content = 'This setup lives on a drive I carry between computers'
    $cb.FontSize = 14; $cb.Foreground = (New-Brush $ColText); $cb.Margin = '0,14,0,0'; $cb.IsChecked = $On
    $cb.Add_Click({ param($s2, $e2) Set-SetupPortable ([bool]$s2.IsChecked); Log ('settings: portable ' + [bool]$s2.IsChecked); Render-Profiles })
    [void]$panel.Children.Add($cb)
    $t = New-Text 'On: the drive keeps a settings profile for each computer it meets, and offers the drive letter R:. Off: none of that is needed.' $ColDim 12
    $t.Margin = '22,0,0,0'
    [void]$panel.Children.Add($t)
}

function Render-ProfileList($panel) {
    [void]$panel.Children.Add((New-SectionHeader 'Machines this setup knows'))

    $pinned = ''
    try { $pinned = Get-PinnedProfile -Root $Root } catch { }

    if ($pinned -ne '') {
        $t = New-Text ("This drive is set to run as '$pinned' on every computer, not just the one it was made for.") '#FFE5B83B' 13
        $t.TextWrapping = 'Wrap'
        [void]$panel.Children.Add($t)
    }
    else {
        [void]$panel.Children.Add((New-Text 'The drive picks the machine that matches whichever computer it is plugged into. Press "Use this one" to make it always use a particular one instead.' $ColDim 13))
    }

    $list = @()
    try { $list = @(Get-ProfileList -Root $Root) } catch { Log "machine tab: could not list profiles - $_" }

    if ($list.Count -eq 0) {
        [void]$panel.Children.Add((New-Text 'No machines saved yet. One is made automatically the first time this setup is used on a computer.' $ColDim 13))
    }

    foreach ($p in $list) {
        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'; $row.Margin = '0,9,0,0'

        # The little controller. Optional like every picture here: no
        # wizard\profile-*.png and the row simply has no picture.
        $img = New-Object System.Windows.Controls.Image
        $bmp = Get-PixelBitmap (Join-Path $WizardDir ('profile-' + [string]$p.Icon + '.png'))
        $img.Width = 50; $img.Height = 42
        if ($null -ne $bmp) { Set-FitPicture $img $bmp 50 42; $img.Width = 50; $img.Height = 42 }
        $img.Margin = '0,0,12,0'; $img.VerticalAlignment = 'Center'
        [void]$row.Children.Add($img)

        $col = New-Object System.Windows.Controls.StackPanel
        $col.Width = 250; $col.VerticalAlignment = 'Center'
        $nm = New-Text ([string]$p.Name) $ColText 14 $true
        [void]$col.Children.Add($nm)

        $bits = @(("{0} tier" -f $p.Tier))
        if ($p.IsThisComputer) { $bits += 'this computer' }
        if ($p.IsInUse)        { $bits += 'IN USE' }
        if (-not $p.IsThisComputer -and [string]$p.Machine -ne '') { $bits += ("made for {0}" -f $p.Machine) }
        $sub = New-Text ($bits -join '  -  ') $ColDim 12
        [void]$col.Children.Add($sub)
        [void]$row.Children.Add($col)

        $useBtn = New-Object System.Windows.Controls.Button
        $useBtn.Content = 'Use this one'; $useBtn.Padding = '10,4'; $useBtn.FontSize = 13
        $useBtn.Margin = '0,0,6,0'; $useBtn.VerticalAlignment = 'Center'
        $useBtn.Tag = [string]$p.Name
        $useBtn.IsEnabled = (-not $p.IsInUse)
        $useBtn.Add_Click({ param($s2, $e2) Invoke-ProfileUse ([string]$s2.Tag) })
        [void]$row.Children.Add($useBtn)

        $renBtn = New-Object System.Windows.Controls.Button
        $renBtn.Content = 'Rename'; $renBtn.Padding = '10,4'; $renBtn.FontSize = 13
        $renBtn.ToolTip = 'Change its name, and pick its picture'
        $renBtn.Margin = '0,0,6,0'; $renBtn.VerticalAlignment = 'Center'
        $renBtn.Tag = [string]$p.File
        $renBtn.Add_Click({ param($s2, $e2) Invoke-ProfileRename ([string]$s2.Tag) })
        [void]$row.Children.Add($renBtn)

        $delBtn = New-Object System.Windows.Controls.Button
        $delBtn.Content = 'Delete'; $delBtn.Padding = '10,4'; $delBtn.FontSize = 13
        $delBtn.VerticalAlignment = 'Center'
        $delBtn.Tag = [string]$p.File
        $delBtn.Add_Click({ param($s2, $e2) Invoke-ProfileDelete ([string]$s2.Tag) })
        [void]$row.Children.Add($delBtn)

        [void]$panel.Children.Add($row)
    }

    $btnRow = New-Object System.Windows.Controls.StackPanel
    $btnRow.Orientation = 'Horizontal'; $btnRow.Margin = '0,16,0,0'

    $newBtn = New-Object System.Windows.Controls.Button
    $newBtn.Content = 'Make a new machine'; $newBtn.Padding = '14,6'; $newBtn.FontSize = 14
    $newBtn.Margin = '0,0,8,0'
    $newBtn.Add_Click({ Invoke-ProfileNew })
    [void]$btnRow.Children.Add($newBtn)

    if ($pinned -ne '') {
        $autoBtn = New-Object System.Windows.Controls.Button
        $autoBtn.Content = 'Go back to automatic'; $autoBtn.Padding = '14,6'; $autoBtn.FontSize = 14
        $autoBtn.Add_Click({ Invoke-ProfileUse '' })
        [void]$btnRow.Children.Add($autoBtn)
    }
    [void]$panel.Children.Add($btnRow)

    # Steam moved to the Games tab (3.3, Steven: "I want the connect to steam
    # option and setup stuff to be on that tab ... listed with a steam
    # logo"). It is still remembered per computer, as below.
}

# ===========================================================================
#  STEAM ON THIS COMPUTER   (Machine tab, added 2026-09-19)
# ===========================================================================
#  Why here and not on Features: features.ini is ONE file shared by every
#  computer the drive is ever plugged into, so a switch there would follow
#  the drive to a friend's PC and offer them games they cannot play. The
#  [steam] section lives in machine\machines\<name>.ini instead, which is
#  per computer, which is the whole point.
#
#  Both buttons open windows that live in scripts\SteamUI.ps1, so the wizard
#  holds no Steam logic of its own and both are still reachable from
#  Buttons\Connect Steam.bat if this window ever breaks.
# ---------------------------------------------------------------------------
function Add-SteamSection($panel) {
    if (-not $script:steamOk) { return }

    try {
        # (3.3) on the Games tab, with the Steam picture beside the heading
        $hr = New-Object System.Windows.Controls.StackPanel; $hr.Orientation = 'Horizontal'; $hr.Margin = '0,22,0,6'
        $pic = New-Object System.Windows.Controls.Image; $pic.Margin = '0,0,10,0'; $pic.VerticalAlignment = 'Center'
        $pb = $null; try { $pb = Get-PixelBitmap (Get-ConsolePicPath 'steam') } catch { }
        if ($null -ne $pb) { Set-FitPicture $pic $pb 40 32; [void]$hr.Children.Add($pic) }
        $h = New-Text 'Steam on this computer' $ColText 17 $true
        $h.VerticalAlignment = 'Center'
        [void]$hr.Children.Add($h)
        [void]$panel.Children.Add($hr)

        # read once (about half a second), again only after Set up / Turn off
        if ($null -eq $script:steamCache) {
            $gl = @(); try { $gl = @(Get-SteamWantedGames -Root $Root) } catch { }
            $script:steamCache = @{ State = (Get-SteamProfileState -Root $Root); Games = $gl }
        }
        $state = $script:steamCache.State
        $games = @($script:steamCache.Games)

        if ($state.Connected) {
            $who = ''
            if ([string]$state.Account -ne '') { $who = ' as ' + [string]$state.Account }
            $whose = ''
            if ($state.Mode -eq 'guest')     { $whose = ' Showing games downloaded on this computer.' }
            elseif ($state.Mode -eq 'owner') { $whose = ' Showing games from this setup and this computer.' }
            $line = ('Connected' + $who + '.' + $whose + ' ' + $games.Count + ' Steam game(s) in RetroBat here.')
            $s1 = New-Text $line $ColText 14
            $s1.MaxWidth = 560
        }
        else {
            $s1 = New-Text 'Not connected here, so no Steam games show in RetroBat on this computer.' $ColText 14
        }
        $s1.Margin = '0,0,0,4'
        [void]$panel.Children.Add($s1)

        $s2 = New-Text 'Shows the Steam games already on this computer inside RetroBat, under whoever is signed in to Steam. Nothing has to be in this setup. Remembered per computer: on a different computer Steam games stay hidden until Steam is set up there too.' $ColDim 13
        $s2.Margin = '0,0,0,12'
        $s2.MaxWidth = 560
        [void]$panel.Children.Add($s2)

        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'

        $cb = New-Object System.Windows.Controls.Button
        $cb.Padding = '14,6'; $cb.FontSize = 14; $cb.Margin = '0,0,8,0'
        if ($state.Connected) { $cb.Content = 'Change Steam games' } else { $cb.Content = 'Set up Steam' }
        $cb.Add_Click({ Invoke-ConnectSteamFromWizard })
        [void]$row.Children.Add($cb)

        if ($state.Connected) {
            $db = New-Object System.Windows.Controls.Button
            $db.Content = 'Turn off Steam here'
            $db.Padding = '14,6'; $db.FontSize = 14
            $db.Add_Click({ Invoke-DisconnectSteamFromWizard })
            [void]$row.Children.Add($db)

            # (2026-11-27) the trailer picker was only in Buttons; now it's here too
            $tb = New-Object System.Windows.Controls.Button
            $tb.Content = 'Pick trailers'
            $tb.Padding = '14,6'; $tb.FontSize = 14; $tb.Margin = '8,0,0,0'
            $tb.ToolTip = 'Watch a short preview of every video on a game''s Steam page and choose the one its tile plays.'
            $tb.Add_Click({
                param($sender, $e)
                try { Start-ScriptWindow (Join-Path $Root '_Wizard\Program\scripts\Show-TrailerPicker.ps1') 'Pick Steam Trailers' $sender }
                catch { Log ('steam: trailer picker failed - ' + $_.Exception.Message) }
            })
            [void]$row.Children.Add($tb)
        }

        [void]$panel.Children.Add($row)
    }
    catch { Log ('steam section: ' + $_.Exception.Message) }
}

# RetroBat has to be shut first: it only reads its game lists when it starts,
# so tiles added underneath a running RetroBat would not appear until it was
# closed and opened again, and that confusion costs more than the wait.
function Test-SteamCanRun {
    if (Test-RetroBatRunning) {
        [void](Show-Choice $WizardName "Close RetroBat first.`n`nRetroBat only reads its game list when it starts, so anything added now would not show up until it was closed and opened again." @('OK'))
        return $false
    }
    return $true
}

function Invoke-ConnectSteamFromWizard {
    if (-not $script:steamOk) { return }
    if (-not (Test-SteamCanRun)) { return }
    try {
        $r = Show-ConnectSteamWindow -Root $Root
        Log ('steam: connect window returned ' + $r)
    }
    catch { Log ('steam: connect window failed - ' + $_.Exception.Message) }
    $script:steamCache = $null
    Render-Games
}

function Invoke-ShortcutMakerFromWizard {
    if (-not $script:shortcutMakerOk) { return }
    try {
        $r = Show-ShortcutMakerWindow -Root $Root -StartMenuFolder ($WizardName + ' Games')
        Log ('shortcut maker returned ' + $r)
    }
    catch { Log ('shortcut maker failed - ' + $_.Exception.Message) }
}

# The same offer as the setup flow, for anyone who came looking.
function Invoke-DriveLetterFromWizard {
    if (-not $script:driveLetterOk) { return }
    try {
        $dls = Get-DriveLetterStatus -Root $Root
        if ($dls.State -ne 'canchange' -and $dls.State -ne 'needsadmin') {
            [void](Show-Choice $WizardName $dls.Line @('OK'))
            Render-Profiles
            return
        }

        $pick = Show-Choice $WizardName ($dls.Line + "`n`nNothing on this drive needs R: - everything works out where it is by itself. This is a safety net for the odd setting inside an emulator that insists on a letter.`n`nAnything you have open from the drive should be closed first. Windows will ask for permission - say Yes.") @('Yes, use R:', 'Cancel')
        if ($pick -ne 'Yes, use R:') { return }

        $r = Invoke-DriveLetterMove

        if ($r.Changed) {
            [void](Show-Choice $WizardName ($r.Message + $r.Extra + "`n`nThis window will now reopen itself from the new letter.") @('OK'))
            Restart-WizardFrom -NewRoot $r.NewRoot
            try { $script:win.Close() } catch { }
            return
        }
        [void](Show-Choice $WizardName $r.Message @('OK'))
        Render-Profiles
    }
    catch { Log ('drive letter button failed - ' + $_.Exception.Message) }
}

function Invoke-DisconnectSteamFromWizard {
    if (-not $script:steamOk) { return }
    if (-not (Test-SteamCanRun)) { return }
    try {
        $r = Show-DisconnectSteamWindow -Root $Root
        Log ('steam: disconnect window returned ' + $r)
    }
    catch { Log ('steam: disconnect window failed - ' + $_.Exception.Message) }
    $script:steamCache = $null
    Render-Games
}


# Choosing a profile only changes which settings the drive WANTS. Applying
# them is a separate, slower thing that needs RetroBat closed, so it is
# offered rather than assumed - and saying "later" still leaves the choice
# saved, which is why this never half-does anything.
function Invoke-ProfileUse([string]$Name) {
    if ($Name -eq '') {
        $pick = Show-Choice $WizardName "Go back to picking the machine that matches the computer?`n`nNothing is deleted. Every machine stays exactly where it is." @('Go automatic', 'Cancel')
        if ($pick -ne 'Go automatic') { return }
    }
    if (-not (Set-PinnedProfile -Root $Root -Name $Name)) {
        [void](Show-Choice $WizardName 'That could not be saved. The details are in wizard.log.' @('OK'))
        Log "machine tab: could not write the pin for '$Name'"
        return
    }
    Log ("machine tab: pinned profile set to '{0}'" -f $(if ($Name -eq '') { '(automatic)' } else { $Name }))

    $what = if ($Name -eq '') { 'this computer''s own settings' } else { "the '$Name' machine" }
    $pick = Show-Choice $WizardName ("Saved. This setup will use $what.`n`nApply it now? That rewrites the emulator settings and needs RetroBat closed. Choosing Later changes nothing today - it is applied the next time settings are applied.") @('Apply now', 'Later')

    if ($pick -eq 'Apply now') {
        if (Test-RetroBatRunning) {
            $c = Show-Choice $WizardName 'RetroBat is open. It rewrites its settings when it closes, so anything applied now would be thrown away.' @('Close RetroBat', 'Later')
            if ($c -ne 'Close RetroBat') { $pick = 'Later' } else { Close-RetroBat }
        }
    }
    if ($pick -eq 'Apply now') {
        $code = Invoke-Step 'Apply-Settings.ps1' 'applying the chosen machine'
        if ($code -ne 0) {
            [void](Show-Choice $WizardName 'That did not finish. Nothing was left half-done; the details are in wizard.log.' @('OK'))
        }
        $script:uiStatus = Invoke-Health
        Render-Status
    }

    Initialize-Profiles
    Render-Profiles
}


function Invoke-ProfileRename([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return }
    $old     = [System.IO.Path]::GetFileNameWithoutExtension($File)
    $oldIcon = ''
    try {
        $ini = Read-ProfileIni $File
        if ($ini.Contains('profile')) {
            if (($ini['profile']).Contains('name')) { $old     = [string](($ini['profile'])['name']) }
            if (($ini['profile']).Contains('icon')) { $oldIcon = [string](($ini['profile'])['icon']) }
        }
    } catch { }

    $ans = Show-ProfileEditor $WizardName $old $oldIcon
    if (-not $ans.Ok) { return }
    $new     = [string]$ans.Name
    $newIcon = [string]$ans.Icon

    if ($new -ne $old) {
        $res = Rename-ProfileFile -Root $Root -File $File -NewName $new
        if ($res -eq '') {
            [void](Show-Choice $WizardName ("That name could not be used.`n`nEither a machine is already called that, or the name has characters Windows will not put in a file name.") @('OK'))
            return
        }
        Log "machine tab: renamed '$old' to '$new'"
        $File = $res
    }

    if ($newIcon -ne $oldIcon) {
        if (Set-ProfileIcon -File $File -Icon $newIcon) {
            Log ("machine tab: '{0}' picture set to '{1}'" -f $new, $(if ($newIcon -eq '') { 'automatic' } else { $newIcon }))
        }
        else { Log "machine tab: could not write the picture into $File" }
    }

    Initialize-Profiles
    Render-Profiles
}


# ===========================================================================
#  NAMING A PROFILE, AND GIVING IT A FACE
# ===========================================================================
#  One box for the name and a row of pictures to pick from. It replaced a
#  plain text prompt because a list of profiles is read by its pictures long
#  before it is read by its words, and having no say in the picture made the
#  list feel like it belonged to the drive rather than to Steven.
#
#  "Let the name choose" is kept as a real option and is the default, so a
#  profile nobody has thought about still looks deliberate.
#
#  Same script-scope rule as every other dialog here: an event handler in
#  Windows PowerShell cannot be relied on to see a function's own variables.
# ---------------------------------------------------------------------------
$script:iconButtons = @()

function Show-ProfileEditor([string]$Title, [string]$Name, [string]$Icon) {
    Close-Splash

    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $Title; $w.Width = 560; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w

    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Margin = '22'

    [void]$sp.Children.Add((New-Text 'Name' $ColText 15 $true))
    $tb = New-Object System.Windows.Controls.TextBox
    $tb.Text = $Name; $tb.FontSize = 15; $tb.Margin = '0,6,0,0'; $tb.Padding = '4,3'
    [void]$sp.Children.Add($tb)

    $h = New-Text 'Picture' $ColText 15 $true
    $h.Margin = '0,18,0,0'
    [void]$sp.Children.Add($h)
    [void]$sp.Children.Add((New-Text 'Only how it looks in the list. It changes nothing about how it runs.' $ColDim 12))

    $wrap = New-Object System.Windows.Controls.WrapPanel
    $wrap.Margin = '0,10,0,0'
    $script:iconButtons = @()

    # "Let the name choose" first, as a word rather than a picture, because
    # that is what it is - the absence of a choice.
    $auto = New-Object System.Windows.Controls.Button
    $auto.Content = 'Let the name choose'
    $auto.Tag = ''; $auto.Padding = '10,6'; $auto.FontSize = 12
    $auto.Margin = '0,0,8,8'; $auto.Cursor = 'Hand'
    $auto.Add_Click({ param($s2, $e2) Select-ProfileIconButton ([string]$s2.Tag) })
    $script:iconButtons += $auto
    [void]$wrap.Children.Add($auto)

    foreach ($n in $script:ProfileIconChoices) {
        $b = New-Object System.Windows.Controls.Button
        $b.Tag = $n; $b.Margin = '0,0,8,8'; $b.Cursor = 'Hand'
        $b.Width = 68; $b.Height = 60; $b.ToolTip = $n
        $bmp = Get-PixelBitmap (Join-Path $WizardDir ('profile-' + $n + '.png'))
        if ($null -eq $bmp) { continue }
        $img = New-Object System.Windows.Controls.Image
        Set-FitPicture $img $bmp 58 50
        $b.Content = $img
        $b.Add_Click({ param($s2, $e2) Select-ProfileIconButton ([string]$s2.Tag) })
        $script:iconButtons += $b
        [void]$wrap.Children.Add($b)
    }
    [void]$sp.Children.Add($wrap)

    $script:profEditName = $tb
    $script:profEditIcon = ([string]$Icon).Trim().ToLower()
    $script:profEditOk   = $false
    $script:profEditWin  = $w
    Select-ProfileIconButton $script:profEditIcon

    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,10,0,0'
    $cancel = New-Object System.Windows.Controls.Button
    $cancel.Content = 'Cancel'; $cancel.Padding = '16,7'; $cancel.FontSize = 14
    $cancel.Add_Click({ $script:profEditOk = $false; $script:profEditWin.Close() })
    $save = New-Object System.Windows.Controls.Button
    $save.Content = 'Save'; $save.Padding = '16,7'; $save.FontSize = 14; $save.Margin = '8,0,0,0'
    $save.Add_Click({ $script:profEditOk = $true; $script:profEditWin.Close() })
    [void]$row.Children.Add($cancel)
    [void]$row.Children.Add($save)
    [void]$sp.Children.Add($row)

    $w.Content = $sp
    [void]$w.ShowDialog()

    $out = @{ Ok = $script:profEditOk; Name = ([string]$script:profEditName.Text).Trim(); Icon = $script:profEditIcon }
    if ($out.Name -eq '') { $out.Ok = $false }
    return $out
}

# Remembers the choice and shows which one it is. Top level, not a closure,
# because every one of those buttons has to be able to find it.
function Select-ProfileIconButton([string]$Icon) {
    $script:profEditIcon = ([string]$Icon).Trim().ToLower()
    foreach ($b in @($script:iconButtons)) {
        if ([string]$b.Tag -eq $script:profEditIcon) {
            $b.BorderBrush     = (New-Brush '#FF2FA84F')
            $b.BorderThickness = '3'
            $b.Background      = (New-Brush '#FF2A3A2E')
        }
        else {
            $b.BorderBrush     = (New-Brush '#FF3A3A48')
            $b.BorderThickness = '1'
            $b.Background      = (New-Brush '#FF33333E')
        }
    }
}


# NOTHING ON THIS DRIVE IS DELETED. The file is moved into Cache\Trash
# with the date on it, which is the same rule the shortcuts, the protected
# files and the old .bat files all follow.
function Invoke-ProfileDelete([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return }
    $name = [System.IO.Path]::GetFileNameWithoutExtension($File)

    $extra = ''
    try {
        if ((Get-PinnedProfile -Root $Root) -ieq $name) {
            $extra = "`n`nThis is the machine this setup is set to use, so it will go back to picking the one that matches the computer."
        }
    } catch { }

    $pick = Show-Choice $WizardName ("Throw away the '$name' machine?$extra`n`nNothing on this computer changes. The file is moved into _Wizard\Cache\Trash, not deleted, and a computer whose machine this was simply gets a fresh one next time.") @('Throw it away', 'Keep it')
    if ($pick -ne 'Throw it away') { return }

    try {
        $bin = Join-Path $Ws 'Cache\Trash'
        if (-not (Test-Path -LiteralPath $bin)) { New-Item -ItemType Directory -Path $bin -Force | Out-Null }
        $dest = Join-Path $bin ("{0}_{1}.ini" -f $name, (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
        Move-Item -LiteralPath $File -Destination $dest -Force
        Log "machine tab: moved profile '$name' into Cache\Trash"
        if ((Get-PinnedProfile -Root $Root) -ieq $name) { [void](Set-PinnedProfile -Root $Root -Name '') }
    }
    catch {
        Log "machine tab: could not move $File - $_"
        [void](Show-Choice $WizardName 'That could not be moved. The details are in wizard.log.' @('OK'))
    }
    Initialize-Profiles
    Render-Profiles
}


function Invoke-ProfileNew {
    $name = Show-TextInput $WizardName "A name for the new machine.`n`nIt starts empty, belongs to no particular computer, and is used when you press 'Use this one' next to it." 'My settings'
    if ($name -eq '') { return }

    $tier = Show-Choice $WizardName "What should '$name' start from?`n`nLow favours smoothness, High favours picture quality. It can be changed at the top of this tab afterwards." @('Low', 'Medium', 'High')
    if ($tier -eq '') { return }

    $file = New-BlankProfile -Root $Root -Name $name -Tier $tier.ToLower()
    if ($file -eq '') {
        [void](Show-Choice $WizardName ("That name could not be used.`n`nEither a machine is already called that, or the name has characters Windows will not put in a file name.") @('OK'))
        return
    }
    Log "machine tab: made a new profile '$name' ($tier)"
    [void](Show-Choice $WizardName ("'$name' is ready.`n`nIt is not in use yet - press 'Use this one' next to it when you want this setup to run as it.") @('OK'))
    Initialize-Profiles
    Render-Profiles
}


# --- writing the two things this tab can change ----------------------------

# Replaces the [console-tiers] section's settings while keeping its comments.
# Comments matter here: they are what makes the file readable to whoever ends
# up owning this drive.
function Set-ProfileConsoleTiers([string]$ProfileFile, [hashtable]$Tiers) {
    $lines = @([System.IO.File]::ReadAllLines($ProfileFile))
    $wanted = New-Object System.Collections.Generic.List[string]
    foreach ($c in ($Tiers.Keys | Sort-Object)) {
        $v = [string]$Tiers[$c]
        if ($v -ne '') { $wanted.Add(("{0,-9}= {1}" -f $c, $v)) }
    }

    $out = New-Object System.Collections.Generic.List[string]
    $inSection = $false
    $found     = $false
    foreach ($line in $lines) {
        $t = $line.Trim()
        if ($t.StartsWith('[') -and $t.EndsWith(']')) {
            if ($inSection) {
                # Trim any blank lines the section ended with BEFORE adding the
                # new ones, otherwise every save leaves one more blank line
                # behind than the last, and after a month of tinkering the file
                # is mostly empty space.
                while ($out.Count -gt 0 -and $out[$out.Count - 1].Trim() -eq '') { $out.RemoveAt($out.Count - 1) }
                foreach ($w in $wanted) { $out.Add($w) }
                $out.Add('')
            }
            $inSection = ($t -ieq '[console-tiers]')
            if ($inSection) { $found = $true }
            $out.Add($line)
            continue
        }
        if ($inSection) {
            # keep the comments and blank lines, drop the old settings
            if ($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')) { $out.Add($line) }
            continue
        }
        $out.Add($line)
    }
    if ($inSection) {
        while ($out.Count -gt 0 -and $out[$out.Count - 1].Trim() -eq '') { $out.RemoveAt($out.Count - 1) }
        foreach ($w in $wanted) { $out.Add($w) }
    }
    elseif (-not $found) {
        $out.Add('')
        $out.Add('[console-tiers]')
        $out.Add('; One console running at a different tier from the rest of this machine.')
        $out.Add(';   example:  wii = low')
        foreach ($w in $wanted) { $out.Add($w) }
    }
    [System.IO.File]::WriteAllLines($ProfileFile, $out, (New-Object System.Text.UTF8Encoding($false)))
}

# Asks RetroBat to close, politely first, and only forces it after ten
# seconds. Letting EmulationStation shut down normally is deliberate: it
# writes its settings file on the way out, and we want that write to happen
# BEFORE we apply, not after.
function Close-RetroBat {
    Log 'closing RetroBat at the user request'
    foreach ($p in @(Get-Process -Name 'emulationstation', 'RetroBat', 'BatGui' -ErrorAction SilentlyContinue)) {
        try { [void]$p.CloseMainWindow() } catch { }
    }
    for ($i = 0; $i -lt 20; $i++) {
        Start-Sleep -Milliseconds 500
        if (-not (Test-RetroBatRunning)) { Log 'RetroBat closed'; return }
    }
    foreach ($p in @(Get-Process -Name 'emulationstation', 'RetroBat', 'BatGui' -ErrorAction SilentlyContinue)) {
        try { $p.Kill(); Log ("had to force " + $p.ProcessName) } catch { }
    }
    Start-Sleep -Milliseconds 800
}

function Invoke-ProfileApply {
    if (Test-RetroBatRunning) {
        $pick = Show-Choice $WizardName "RetroBat is open.`n`nEmulationStation rewrites its settings file when it closes, so anything applied now would be thrown away a few minutes later." @('Close RetroBat for me', 'Cancel')
        if ($pick -ne 'Close RetroBat for me') { return }
        Close-RetroBat
        if (Test-RetroBatRunning) {
            [void](Show-Choice $WizardName 'RetroBat is still open. Close it yourself, then press Apply changes again.' @('OK'))
            return
        }
    }

    $script:profileBarText.Text = 'Working...'
    $script:win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)

    # A machine seen for the first time has no profile file yet, because the
    # tab resolves everything read-only. Apply-Settings is what creates it.
    $file = [string]$script:mp.ProfileFile
    if (-not (Test-Path -LiteralPath $file)) {
        Log 'machine tab: no profile file yet, creating it first'
        [void](Invoke-Step 'Apply-Settings.ps1' 'creating this machine')
        try { $script:mp = Resolve-MachineProfile -Root $Root -NoWrite } catch { }
        $file = [string]$script:mp.ProfileFile
    }

    if (Test-Path -LiteralPath $file) {
        try {
            Set-ProfileTier $file $script:pendingTier
            Set-ProfileConsoleTiers $file $script:pendingConsoleTiers
            Set-ProfileOverrides $file $script:pendingOverrides
            Set-ProfileOverrides -ProfileFile $file -Pins $script:pendingGameSettings `
                -Section 'game-settings' `
                -Header '; One setting for ONE game, on this machine only. See docs\PER-GAME-SETTINGS.md.'
            # Log the whole resulting state, not just what changed. Six months
            # from now the useful question is "what was this machine set to",
            # and a log that only records deltas cannot answer it.
            $ctText = (($script:pendingConsoleTiers.GetEnumerator() | Where-Object { $_.Value -ne '' } |
                        ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')
            if ($ctText -eq '') { $ctText = 'none' }
            $pinText = (($script:pendingOverrides.GetEnumerator() | Sort-Object Key |
                         ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')
            if ($pinText -eq '') { $pinText = 'none' }
            $gsText = (($script:pendingGameSettings.GetEnumerator() | Sort-Object Key |
                        ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' | ')
            if ($gsText -eq '') { $gsText = 'none' }
            Log ("profiles tab applied: tier = {0} | console tiers: {1} | pinned: {2}" -f $script:pendingTier, $ctText, $pinText)
            Log ("profiles tab applied: single games: {0}" -f $gsText)
        }
        catch {
            Log "machine tab: could not write $file : $_"
            [void](Show-Choice $WizardName "The machine file could not be written.`n`nDetails are in wizard.log." @('OK'))
            return
        }
    }
    else {
        Log 'machine tab: still no profile file after Apply-Settings, giving up'
        [void](Show-Choice $WizardName "This machine's file could not be created. See wizard.log." @('OK'))
        return
    }

    # Controllers: written to controllers.ini (the whole drive), then the same
    # sync PLAY runs, which updates the menu descriptions and the Wii U
    # block in machine\game-settings.ini. Apply-Settings below applies it.
    $ctl = @()
    foreach ($k in @($script:pendingControllers.Keys)) {
        $pc = $script:pendingControllers[$k]
        if ([string]$pc.Kind -ne [string]$script:origControllers[$k]) { $ctl += $pc }
    }
    if ($ctl.Count -gt 0 -and $script:gameInfoOk) {
        try {
            Set-ControllerKinds $Root $ctl
            Log ("profiles tab applied: controllers: " + (($ctl | ForEach-Object { "$($_.Console) $($_.Name) = $($_.Kind)" }) -join ' | '))
            $gi = Invoke-GameInfoSync -Root $Root
            foreach ($m in @($gi.Messages)) { Log ('game lists: ' + $m) }
        }
        catch {
            Log "machine tab: could not write controllers.ini : $_"
            [void](Show-Choice $WizardName "The controller choice could not be saved.`n`nDetails are in wizard.log." @('OK'))
        }
    }

    [void](Invoke-Step 'Apply-Settings.ps1' 'applying the new machine')
    Initialize-Profiles
    Render-Profiles
    $script:uiStatus = Invoke-Health
    Render-Status
    $script:profileBar.Visibility = 'Collapsed'
    $script:refreshNote.Text = 'Settings applied. Details are in wizard.log.'
}


# ===========================================================================
#  The Features tab  (Phase 6)
# ---------------------------------------------------------------------------
#  A window over _Wizard\Settings\features.ini, nothing more. Every switch it
#  shows can be set by editing that file by hand, and Buttons\Show
#  My Features.bat lists the same thing without a window, because the window
#  is a convenience layer and never a dependency.
#
#  NOTHING IS WRITTEN UNTIL "Apply changes" IS PRESSED.
#
#  Two kinds of switch, and the difference decides what Apply has to do:
#
#    reverts = $true   the change is already sitting in one of RetroBat's own
#                      files, so switching it off has to UNDO it. Apply runs
#                      the script that owns it, and that needs RetroBat closed
#    reverts = $false  the switch only decides whether a step does its work
#                      next time it runs. Apply writes the file and stops.
#                      Nothing to undo, nothing to close
# ===========================================================================

$script:featCat        = $null
$script:featOrig       = @{}
$script:featPending    = @{}
$script:featDescBlocks = @{}

function Initialize-FeatureTab {
    $script:featOrig       = @{}
    $script:featPending    = @{}
    $script:featDescBlocks = @{}
    if (-not $script:featuresOk) { return }

    $script:featCat = Get-FeatureCatalogue
    $vals = Get-Features $Root
    foreach ($k in $script:featCat.Keys) {
        $script:featOrig[$k]    = [bool]$vals[$k]
        $script:featPending[$k] = [bool]$vals[$k]
    }
}

function Update-FeatureDirty {
    $changes = @()
    foreach ($k in @($script:featPending.Keys)) {
        if ([bool]$script:featPending[$k] -ne [bool]$script:featOrig[$k]) {
            $word = if ([bool]$script:featPending[$k]) { 'on' } else { 'off' }
            $changes += ("{0} {1}" -f $script:featCat[$k].title, $word)
        }
    }

    if ($changes.Count -gt 0) {
        $script:featureBarText.Text = ("Not saved yet: " + ($changes -join ', '))
        $script:featureBar.Visibility = 'Visible'
    }
    else {
        $script:featureBar.Visibility = 'Collapsed'
    }
}

# The line under a switch says what it is doing FOR you when it is on, and
# what you are giving up when it is off. One line either way.
function Update-FeatureDesc([string]$Key) {
    if (-not $script:featDescBlocks.ContainsKey($Key)) { return }
    $on = [bool]$script:featPending[$Key]
    $tb = $script:featDescBlocks[$Key]
    if ($on) {
        $tb.Text = [string]$script:featCat[$Key].desc
        $tb.Foreground = (New-Brush $ColDim)
    }
    else {
        $tb.Text = [string]$script:featCat[$Key].off
        $tb.Foreground = (New-Brush '#FFE5B83B')
    }
}

function Update-PadDesc([bool]$on) {
    if ($null -eq $script:padDesc) { return }
    if ($on) {
        $script:padDesc.Text = 'On. SELECT + START on any controller opens this wizard full screen, whenever no game or RetroBat menu is open. Changes straight away - no Apply needed.'
        $script:padDesc.Foreground = (New-Brush $ColDim)
    }
    else {
        $script:padDesc.Text = 'Off on this computer. Tick it to turn it on - it changes straight away, no Apply needed.'
        $script:padDesc.Foreground = (New-Brush '#FFE5B83B')
    }
}

# ===========================================================================
#  CONTROLLER KEYS FOR KEYBOARD GAMES                            (2026-10-17)
# ===========================================================================
#  Steven: "a per game way to keybind keyboard controls to my controller.
#  Fancy Pants and others need the keyboard, but I want to play with a
#  controller." The couch mouse (scripts\CouchMouse.ps1) already reads
#  "keys = A:S, X:D" and "stick = arrows" from the game's section in
#  flash-games.ini (Flash) or browser-games.ini (PC games). This is the
#  window that writes them, so nobody has to edit a file.
# ---------------------------------------------------------------------------
$script:KeyButtons = @('A', 'B', 'X', 'Y', 'LB', 'RB', 'LT', 'RT', 'Up', 'Down', 'Left', 'Right')
$script:KeyNames = @('(nothing)', 'Space', 'Enter', 'Shift', 'Ctrl', 'Tab', 'Esc', 'Backspace', 'Up', 'Down', 'Left', 'Right') +
                   @([char[]](65..90) | ForEach-Object { [string]$_ }) + @(0..9 | ForEach-Object { [string]$_ }) + @(1..12 | ForEach-Object { 'F' + $_ })

# The keyboard games on this setup: @{ Label; Leaf; Ini; Name }.
function Get-KeyboardGames {
    $out = @()
    $fl = Join-Path $Root 'roms\flash'
    foreach ($f in @(Get-ChildItem -LiteralPath $fl -File -Filter '*.swf' -ErrorAction SilentlyContinue)) {
        $nm = Get-IniSectionValue (Join-Path $Ws 'Settings\flash-games.ini') $f.Name 'name'
        $out += [pscustomobject]@{ Label = $(if ($nm) { $nm } else { $f.BaseName }) + '   (Flash)'; Leaf = $f.Name; Ini = 'flash-games.ini'; Name = $(if ($nm) { $nm } else { $f.BaseName }) }
    }
    $wl = Join-Path $Root 'roms\windows'
    # (3.2) plus any other PC game that has been given keys ("Add a game")
    $wIni = Join-Path $Ws 'Settings\browser-games.ini'
    $wHas = @{}
    if (Test-Path -LiteralPath $wIni) { foreach ($ln in [System.IO.File]::ReadAllLines($wIni)) { if ($ln.Trim() -match '^\[(.+)\]$') { $wHas[$Matches[1].Trim().ToLower()] = $true } } }
    foreach ($f in @(Get-ChildItem -LiteralPath $wl -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(bat|url|lnk)$' -or $wHas.ContainsKey($_.Name.ToLower()) })) {
        $nm = Get-IniSectionValue (Join-Path $Ws 'Settings\browser-games.ini') $f.Name 'name'
        $out += [pscustomobject]@{ Label = $(if ($nm) { $nm } else { $f.BaseName }) + '   (PC)'; Leaf = $f.Name; Ini = 'browser-games.ini'; Name = $(if ($nm) { $nm } else { $f.BaseName }) }
    }
    return @($out | Sort-Object Label)
}

# One value from one [section] of an ini file ('' when absent).
function Get-IniSectionValue([string]$Path, [string]$Section, [string]$Key) {
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $in = $false
    foreach ($raw in [System.IO.File]::ReadAllLines($Path)) {
        $t = $raw.Trim()
        if ($t -match '^\[(.+)\]$') { if ($in) { break }; $in = ($Matches[1].Trim() -ieq $Section); continue }
        if ($in -and $t -match ('^' + [regex]::Escape($Key) + '\s*=\s*(.*)$')) { return $Matches[1].Trim() }
    }
    return ''
}

# (Set-GameKeyLayout moved to scripts\KeyLayouts.ps1 as Set-KlLayout, 2026-10-25.)

# Every keyboard game with what the controller does in it, and an Edit
# button for each (Steven, 2026-10-25: "a button somewhere where we can show
# every game, add keybindings to new games").
function Show-KeyLayoutPicker {
    if (-not (Get-Command Get-KlLayout -ErrorAction SilentlyContinue)) { . (Join-Path $ScriptsDir 'KeyLayouts.ps1') }
    $games = @(Get-KeyboardGames)
    if ($games.Count -eq 0) { [void](Show-Choice $WizardName 'No Flash or PC games on this setup yet.' @('OK')); return }
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $WizardName; $w.Width = 760; $w.Height = 640
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '22'
    $hd = New-Object System.Windows.Controls.StackPanel; [System.Windows.Controls.DockPanel]::SetDock($hd, 'Top')
    [void]$hd.Children.Add((New-Text 'Controller keys for keyboard games' $ColText 18 $true))
    $me = ''; try { $pr = Read-SocialProfile $Ws; if ($null -ne $pr -and -not $pr.Guest) { $me = [string]$pr.Id } } catch { }
    $sub = New-Text 'What each controller button presses in each game. "Yours" is your own layout; "default" is what everybody else gets. Edit sets either.' $ColDim 13
    $sub.TextWrapping = 'Wrap'; $sub.Margin = '0,4,0,12'
    [void]$hd.Children.Add($sub)
    [void]$dp.Children.Add($hd)
    $close = New-Object System.Windows.Controls.Button; $close.Content = 'Done'; $close.Padding = '16,7'; $close.FontSize = 14; $close.HorizontalAlignment = 'Right'; $close.Margin = '0,12,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($close, 'Bottom'); $script:klWin = $w
    $close.Add_Click({ $script:klWin.Close() })
    # (3.2, Steven) a game that is not listed yet
    $addRow = New-Object System.Windows.Controls.DockPanel; $addRow.Margin = '0,12,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($addRow, 'Bottom')
    $add = New-Object System.Windows.Controls.Button; $add.Content = 'Add a game...'; $add.Padding = '16,7'; $add.FontSize = 14; $add.HorizontalAlignment = 'Left'
    $add.Add_Click({ Add-KeyLayoutGame })
    $close.Margin = '0'
    [System.Windows.Controls.DockPanel]::SetDock($close, 'Right')
    [void]$addRow.Children.Add($close); [void]$addRow.Children.Add($add)
    [void]$dp.Children.Add($addRow)
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'
    $script:klList = New-Object System.Windows.Controls.StackPanel
    $sv.Content = $script:klList
    [void]$dp.Children.Add($sv)
    $script:klGames = $games; $script:klMe = $me
    Update-KeyLayoutList
    $w.Content = $dp
    [void]$w.ShowDialog()
}

# Pick a Flash or PC game that is not on the list and set its keys.
function Add-KeyLayoutGame {
    try {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Pick a Flash or PC game'
        $dlg.InitialDirectory = (Join-Path $Root 'roms\windows')
        if (-not $dlg.ShowDialog()) { return }
        $f = $dlg.FileName
    } catch { return }
    $dir = (Split-Path $f -Parent).TrimEnd('\')
    $isFlash = ($dir -ieq (Join-Path $Root 'roms\flash').TrimEnd('\'))
    $isPc = ($dir -ieq (Join-Path $Root 'roms\windows').TrimEnd('\'))
    if (-not $isFlash -and -not $isPc) { [void](Show-Choice $WizardName 'Controller keys work for Flash games (roms\flash) and PC games (roms\windows). Pick a game from one of those folders.' @('OK')); return }
    $leaf = [System.IO.Path]::GetFileName($f)
    $have = @($script:klGames | Where-Object { $_.Leaf -ieq $leaf })
    $g = $(if ($have.Count -gt 0) { $have[0] } else { [pscustomobject]@{ Label = [System.IO.Path]::GetFileNameWithoutExtension($leaf) + $(if ($isFlash) { '   (Flash)' } else { '   (PC)' }); Leaf = $leaf; Ini = $(if ($isFlash) { 'flash-games.ini' } else { 'browser-games.ini' }); Name = [System.IO.Path]::GetFileNameWithoutExtension($leaf) } })
    Log ("keys: add a game - {0}" -f $leaf)
    Show-KeyLayoutEditor $g
    $script:klGames = @(Get-KeyboardGames)
    if (@($script:klGames | Where-Object { $_.Leaf -ieq $leaf }).Count -eq 0) { $script:klGames = @($script:klGames) + @($g) }
    Update-KeyLayoutList
}

function Update-KeyLayoutList {
    $script:klList.Children.Clear()
    foreach ($g in $script:klGames) {
        $lay = Get-KlLayout $Ws $g.Leaf $script:klMe
        $bd = New-Object System.Windows.Controls.Border; $bd.Background = (New-Brush $ColPanel); $bd.CornerRadius = '6'; $bd.Padding = '12,8'; $bd.Margin = '0,0,0,6'
        $row = New-Object System.Windows.Controls.DockPanel
        $eb = New-Object System.Windows.Controls.Button; $eb.Content = 'Edit'; $eb.Padding = '14,4'; $eb.FontSize = 13; $eb.VerticalAlignment = 'Center'; $eb.Tag = $g
        $eb.Add_Click({ param($s2, $e2) Show-KeyLayoutEditor $s2.Tag; Update-KeyLayoutList })
        [System.Windows.Controls.DockPanel]::SetDock($eb, 'Right'); [void]$row.Children.Add($eb)
        $info = New-Object System.Windows.Controls.StackPanel
        [void]$info.Children.Add((New-Text $g.Label $ColText 14 $true))
        $txt = Format-KlLayout $lay
        $line = $(switch ($lay.From) { 'mine' { 'Yours: ' + $txt } 'default' { 'Default: ' + $txt } default { 'No keys: the controller works as the mouse' } })
        $lt = New-Text $line $(if ($lay.From -eq '') { $ColDim } else { $ColAway }) 12; $lt.TextWrapping = 'Wrap'
        [void]$info.Children.Add($lt)
        [void]$row.Children.Add($info)
        $bd.Child = $row
        [void]$script:klList.Children.Add($bd)
    }
}

# -EditKeys: just the editor for one game, then the wizard closes.
function Invoke-FamilyAdd([bool]$Allow) {
    $q = $(if ($Allow) { 'Search for the game to let through (it shows even with family-friendly on). Pick it from the list, or type any name and add it anyway:' } else { 'Search for the game to hide. Pick it from the list, or type any name and add it anyway (a game not on this setup yet counts too). End it with * to hide a whole series:' })
    $n = ([string](Show-FamilyPick $q $Allow)).Trim()
    if ($n -eq '') { return }
    try {
        Add-FfName $Ws $n $Allow
        Log ("family filter: {0} '{1}'" -f $(if ($Allow) { 'let through' } else { 'hide' }), $n)
        [void](Show-Choice $WizardName ("Added. {0}" -f $(if (Test-FamilyOn) { 'RetroBat follows it from the next PLAY.' } else { 'It counts once family-friendly is switched on (Features page).' })) @('OK'))
    } catch { [void](Show-Choice $WizardName ('That could not be saved: ' + $_.Exception.Message) @('OK')) }
}

# The family list's search box (3.2): type, the games on this setup that
# match show underneath, click one to use its exact name, or add what was
# typed anyway. Returns the name, or '' for Cancel.
function Show-FamilyPick([string]$Message, [bool]$Allow) {
    Close-Splash
    $script:fpAll = @()
    try { $script:fpAll = @(Get-FfDriveGameNames $Root) } catch { Log ('family search: ' + $_.Exception.Message) }
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $WizardName; $w.Width = 520; $w.Height = 520
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'
    $msg = New-Text $Message $ColText 14; $msg.Margin = '0,0,0,10'
    [System.Windows.Controls.DockPanel]::SetDock($msg, 'Top'); [void]$dp.Children.Add($msg)
    $script:fpBox = New-Object System.Windows.Controls.TextBox; $script:fpBox.FontSize = 15; $script:fpBox.Padding = '6,4'
    [System.Windows.Controls.DockPanel]::SetDock($script:fpBox, 'Top'); [void]$dp.Children.Add($script:fpBox)
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,12,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom')
    $script:fpResult = ''; $script:fpWin = $w
    $cn = New-Object System.Windows.Controls.Button; $cn.Content = 'Cancel'; $cn.Padding = '16,7'; $cn.FontSize = 14
    $cn.Add_Click({ $script:fpWin.Close() })
    $script:fpGo = New-Object System.Windows.Controls.Button; $script:fpGo.Content = $(if ($Allow) { 'Let it through' } else { 'Hide it' }); $script:fpGo.Padding = '16,7'; $script:fpGo.FontSize = 14; $script:fpGo.Margin = '8,0,0,0'
    $script:fpGo.IsEnabled = $false
    $script:fpGo.Add_Click({ $script:fpResult = [string]$script:fpBox.Text; $script:fpWin.Close() })
    [void]$row.Children.Add($cn); [void]$row.Children.Add($script:fpGo)
    [void]$dp.Children.Add($row)
    $script:fpHint = New-Text '' $ColDim 12; $script:fpHint.Margin = '0,8,0,4'
    [System.Windows.Controls.DockPanel]::SetDock($script:fpHint, 'Top'); [void]$dp.Children.Add($script:fpHint)
    $script:fpList = New-Object System.Windows.Controls.ListBox; $script:fpList.FontSize = 14
    $script:fpList.Background = (New-Brush $ColPanel); $script:fpList.Foreground = (New-Brush $ColText); $script:fpList.BorderThickness = '0'
    $script:fpList.Add_SelectionChanged({ $it = $script:fpList.SelectedItem; if ($null -ne $it) { $script:fpBox.Text = [string]$it.Tag; $script:fpBox.CaretIndex = $script:fpBox.Text.Length } })
    $script:fpList.Add_MouseDoubleClick({ if ($null -ne $script:fpList.SelectedItem) { $script:fpResult = [string]$script:fpBox.Text; $script:fpWin.Close() } })
    [void]$dp.Children.Add($script:fpList)
    $script:fpBox.Add_TextChanged({
        $t = ([string]$script:fpBox.Text).Trim()
        $script:fpGo.IsEnabled = ($t -ne '')
        $sel = $script:fpList.SelectedItem
        if ($null -ne $sel -and [string]$sel.Tag -eq $t) { return }   # just picked from the list
        $script:fpList.Items.Clear()
        if ($t.Length -lt 2) { $script:fpHint.Text = $(if ($script:fpAll.Count -gt 0) { ('Type at least 2 letters to search {0} games.' -f $script:fpAll.Count) } else { 'No game lists found on this setup: type the name.' }); return }
        $q = $t.TrimEnd('*').ToLower()
        $hits = @($script:fpAll | Where-Object { $_.Name.ToLower().Contains($q) } | Select-Object -First 60)
        foreach ($h in $hits) {
            $li = New-Object System.Windows.Controls.ListBoxItem
            $li.Content = ('{0}   ({1})' -f $h.Name, $h.Console); $li.Tag = $h.Name; $li.Padding = '6,3'
            [void]$script:fpList.Items.Add($li)
        }
        $script:fpHint.Text = $(if ($hits.Count -eq 0) { 'No game on this setup matches. You can still add the name as typed.' } elseif ($hits.Count -ge 60) { 'Showing the first 60. Type more to narrow it down.' } else { 'Click one to use its exact name, or add what you typed.' })
    })
    $script:fpBox.Text = ''
    $script:fpHint.Text = $(if ($script:fpAll.Count -gt 0) { ('Type at least 2 letters to search {0} games.' -f $script:fpAll.Count) } else { 'No game lists found on this setup: type the name.' })
    $w.Content = $dp
    $w.Add_ContentRendered({ $script:fpBox.Focus() })
    [void]$w.ShowDialog()
    return $script:fpResult
}

# (3.2, Steven: "Open my list only shows the ones I've added") Everything
# family-friendly hides right now, by console, and below it the person's own
# additions with a button to edit them.
function Show-FamilyList {
    Close-Splash
    $hidden = @()
    $recF = Join-Path $Ws 'Settings\family-hidden.txt'
    if (Test-Path -LiteralPath $recF) {
        foreach ($l in [System.IO.File]::ReadAllLines($recF)) {
            if ($l -eq '' -or $l.StartsWith(';')) { continue }
            $pp = $l.Split('|', 2)
            if ($pp.Count -lt 2) { continue }
            $hidden += ('{0}   ({1})' -f [System.IO.Path]::GetFileNameWithoutExtension($pp[1].Replace('/', '\')), $pp[0])
        }
    }
    $mine = @()
    $own = Join-Path $Ws 'Settings\family-hide.txt'
    if (Test-Path -LiteralPath $own) { $mine = @([System.IO.File]::ReadAllLines($own) | Where-Object { $_.Trim() -ne '' -and -not $_.StartsWith(';') } | ForEach-Object { $(if ($_.StartsWith('!')) { $_.Substring(1) + '   (let through)' } else { $_ }) }) }
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $WizardName; $w.Width = 620; $w.Height = 640
    $w.WindowStartupLocation = 'CenterScreen'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $dp = New-Object System.Windows.Controls.DockPanel; $dp.Margin = '20'
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,12,0,0'
    [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom')
    $script:flWin = $w
    $eb = New-Object System.Windows.Controls.Button; $eb.Content = 'Edit my own list'; $eb.Padding = '16,7'; $eb.FontSize = 14; $eb.Margin = '0,0,8,0'
    $eb.Add_Click({ Open-FamilyList })
    $cb = New-Object System.Windows.Controls.Button; $cb.Content = 'Close'; $cb.Padding = '16,7'; $cb.FontSize = 14
    $cb.Add_Click({ $script:flWin.Close() })
    [void]$row.Children.Add($eb); [void]$row.Children.Add($cb)
    [void]$dp.Children.Add($row)
    $sp = New-Object System.Windows.Controls.StackPanel
    $on = Test-FamilyOn
    [void]$sp.Children.Add((New-Text $(if ($on) { ('Hidden right now: {0} game(s)' -f $hidden.Count) } else { 'Family-friendly is off, so nothing is hidden right now.' }) $ColText 16 $true))
    $n1 = New-Text 'M-rated games on this setup, and any game on your own list. It follows the list from the next PLAY.' $ColDim 12; $n1.Margin = '0,2,0,8'; $n1.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($n1)
    foreach ($h in ($hidden | Sort-Object)) { $t = New-Text $h $ColText 13; $t.Margin = '8,1,0,1'; [void]$sp.Children.Add($t) }
    $h2 = New-Text ('Your own list: {0}' -f $mine.Count) $ColText 16 $true; $h2.Margin = '0,16,0,6'
    [void]$sp.Children.Add($h2)
    if ($mine.Count -eq 0) { [void]$sp.Children.Add((New-Text 'Nothing added yet.' $ColDim 13)) }
    foreach ($m in $mine) { $t = New-Text $m $ColText 13; $t.Margin = '8,1,0,1'; [void]$sp.Children.Add($t) }
    $sv = New-Object System.Windows.Controls.ScrollViewer; $sv.VerticalScrollBarVisibility = 'Auto'; $sv.Content = $sp
    [void]$dp.Children.Add($sv)
    $w.Content = $dp
    [void]$w.ShowDialog()
}

function Open-FamilyList {
    $f = Join-Path $Ws 'Settings\family-hide.txt'
    if (-not (Test-Path -LiteralPath $f)) { try { Add-FfName $Ws '' $false; [System.IO.File]::WriteAllLines($f, [string[]]@([System.IO.File]::ReadAllLines($f) | Where-Object { $_.Trim() -ne '' })) } catch { } }
    try { Start-Process -FilePath (Join-Path $env:SystemRoot 'notepad.exe') -ArgumentList ('"' + $f + '"') } catch { Log ('family list: ' + $_.Exception.Message) }
}

function Show-KeyLayoutFor([string]$Leaf) {
    $g = @(Get-KeyboardGames | Where-Object { $_.Leaf -ieq $Leaf }) | Select-Object -First 1
    if ($null -eq $g) {
        $ini = $(if ($Leaf -match '\.swf$') { 'flash-games.ini' } else { 'browser-games.ini' })
        $g = [pscustomobject]@{ Label = $Leaf; Leaf = $Leaf; Ini = $ini; Name = [System.IO.Path]::GetFileNameWithoutExtension($Leaf) }
    }
    Log ("keys: editor opened for {0} from the how-to-play screen" -f $Leaf)
    Close-Splash
    Show-KeyLayoutEditor $g
}

function Show-KeyLayoutEditor($Game) {
    # (2026-10-25) a default for everybody, and each person's own on top.
    if (-not (Get-Command Get-KlLayout -ErrorAction SilentlyContinue)) { . (Join-Path $ScriptsDir 'KeyLayouts.ps1') }
    $me = ''; $meName = ''
    try { $pr = Read-SocialProfile $Ws; if ($null -ne $pr -and -not $pr.Guest) { $me = [string]$pr.Id; $meName = [string]$pr.Username } } catch { }
    $canDefault = ($me -eq '')
    try { if (-not $canDefault) { $canDefault = (Test-SocialIsAdmin $pr (Get-SocialCachedExtras $Ws)) } } catch { }
    $lay = Get-KlLayout $Ws $Game.Leaf $me
    $cur = @{}
    foreach ($pr2 in ([string]$lay.Keys).Split(',')) {
        $kv = $pr2.Split(':'); if ($kv.Count -eq 2) { $cur[$kv[0].Trim().ToLower()] = $kv[1].Trim() }
    }
    $stickNow = ([string]$lay.Stick -ieq 'arrows')
    $w = New-Object System.Windows.Window
    Start-PadForDialogs
    $w.Title = $WizardName; $w.Width = 560; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'; $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    [void]$sp.Children.Add((New-Text ($Game.Name) $ColText 18 $true))
    $h = New-Text 'Which key each controller button presses in this game. Leave a button on (nothing) to keep it free.' $ColDim 13; $h.Margin = '0,4,0,12'
    [void]$sp.Children.Add($h)
    $src = $(switch ($lay.From) { 'mine' { "Showing your own layout, $meName." } 'default' { "Showing the game's default layout." } default { 'No layout yet: the controller works as the mouse.' } })
    $hs = New-Text $src $ColAway 12; $hs.Margin = '0,0,0,10'
    [void]$sp.Children.Add($hs)
    $grid = New-Object System.Windows.Controls.Grid
    foreach ($cw in @('Auto', '*', 'Auto', '*')) { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $cw; [void]$grid.ColumnDefinitions.Add($cd) }
    $script:keyBoxes = @{}
    $n = 0
    foreach ($b in $script:KeyButtons) {
        $r = [math]::Floor($n / 2); $c = ($n % 2) * 2
        if ($n % 2 -eq 0) { $rd = New-Object System.Windows.Controls.RowDefinition; $rd.Height = 'Auto'; [void]$grid.RowDefinitions.Add($rd) }
        $lab = New-Text $(if (@('Up', 'Down', 'Left', 'Right') -contains $b) { 'D-pad ' + $b } else { $b }) $ColText 14 $true
        $lab.VerticalAlignment = 'Center'; $lab.Margin = $(if ($c -eq 0) { '0,4,10,4' } else { '22,4,10,4' })
        [System.Windows.Controls.Grid]::SetRow($lab, $r); [System.Windows.Controls.Grid]::SetColumn($lab, $c); [void]$grid.Children.Add($lab)
        $cb = New-Object System.Windows.Controls.ComboBox; $cb.FontSize = 13; $cb.Margin = '0,4,0,4'
        foreach ($k in $script:KeyNames) { [void]$cb.Items.Add($k) }
        $want = [string]$cur[$b.ToLower()]
        $ix = 0
        if ($want -ne '') { for ($q = 0; $q -lt $script:KeyNames.Count; $q++) { if ($script:KeyNames[$q] -ieq $want) { $ix = $q } } }
        elseif (@('Up', 'Down', 'Left', 'Right') -contains $b) { $ix = [array]::IndexOf($script:KeyNames, $b) }   # the d-pad presses the arrows unless told otherwise
        $cb.SelectedIndex = $ix
        [System.Windows.Controls.Grid]::SetRow($cb, $r); [System.Windows.Controls.Grid]::SetColumn($cb, $c + 1); [void]$grid.Children.Add($cb)
        $script:keyBoxes[$b] = $cb
        $n++
    }
    [void]$sp.Children.Add($grid)
    $script:keyStick = New-Object System.Windows.Controls.CheckBox
    $script:keyStick.Content = 'The left stick presses the arrow keys too'; $script:keyStick.FontSize = 14; $script:keyStick.Foreground = (New-Brush $ColText)
    $script:keyStick.Margin = '0,12,0,0'; $script:keyStick.IsChecked = $stickNow
    [void]$sp.Children.Add($script:keyStick)
    # who it is for
    $script:keyForMe = $null; $script:keyForAll = $null
    $fr = New-Object System.Windows.Controls.StackPanel; $fr.Margin = '0,14,0,0'
    [void]$fr.Children.Add((New-Text 'Save it for:' $ColText 14 $true))
    if ($me -ne '') {
        $script:keyForMe = New-Object System.Windows.Controls.RadioButton; $script:keyForMe.GroupName = 'keyfor'; $script:keyForMe.FontSize = 14; $script:keyForMe.Foreground = (New-Brush $ColText); $script:keyForMe.Margin = '0,4,0,0'
        $script:keyForMe.Content = "Just me ($meName): everybody else keeps the default"
        [void]$fr.Children.Add($script:keyForMe)
    }
    if ($canDefault) {
        $script:keyForAll = New-Object System.Windows.Controls.RadioButton; $script:keyForAll.GroupName = 'keyfor'; $script:keyForAll.FontSize = 14; $script:keyForAll.Foreground = (New-Brush $ColText); $script:keyForAll.Margin = '0,4,0,0'
        $script:keyForAll.Content = "Everybody: the game's default" + $(if ($me -ne '') { ' (anyone with their own keeps theirs)' } else { '' })
        [void]$fr.Children.Add($script:keyForAll)
    }
    if ($null -ne $script:keyForMe -and ($lay.From -eq 'mine' -or -not $canDefault)) { $script:keyForMe.IsChecked = $true }
    elseif ($null -ne $script:keyForAll) { $script:keyForAll.IsChecked = $true }
    [void]$sp.Children.Add($fr)
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,18,0,0'
    $script:keyWin = $w; $script:keyResult = ''
    $btns = @(@('Clear all', 'clear'), @('Cancel', ''), @('Save', 'save'))
    if ($lay.From -eq 'mine') { $btns = @(,@('Use the default', 'mine-off')) + $btns }
    foreach ($pair in $btns) {
        $bt = New-Object System.Windows.Controls.Button; $bt.Content = $pair[0]; $bt.Tag = $pair[1]; $bt.Padding = '16,7'; $bt.FontSize = 14; $bt.Margin = '8,0,0,0'
        $bt.Add_Click({ param($s2, $e2) $script:keyResult = [string]$s2.Tag; $script:keyWin.Close() })
        [void]$row.Children.Add($bt)
    }
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    [void]$w.ShowDialog()
    if ($script:keyResult -eq '') { return }
    $for = $(if ($null -ne $script:keyForMe -and $script:keyForMe.IsChecked) { $me } elseif ($null -ne $script:keyForAll -and $script:keyForAll.IsChecked) { 'default' } elseif ($me -ne '') { $me } else { 'default' })
    try {
        if ($script:keyResult -eq 'mine-off') { Set-KlLayout $Ws $Game.Leaf $Game.Name '' '' $me; $msg = 'Your own layout is gone; you get the game''s default again.' }
        elseif ($script:keyResult -eq 'clear') { Set-KlLayout $Ws $Game.Leaf $Game.Name '' '' $for; $msg = $(if ($for -eq 'default') { 'Cleared. The game goes back to the mouse only (anyone with their own layout keeps it).' } else { 'Your own layout is cleared; you get the game''s default.' }) }
        else {
            $parts = @()
            foreach ($b in $script:KeyButtons) {
                $k = [string]$script:keyBoxes[$b].SelectedItem
                if ($k -eq '(nothing)') { continue }
                if (@('Up', 'Down', 'Left', 'Right') -contains $b -and $k -eq $b) { continue }   # the arrows on the d-pad are the default anyway
                $parts += ($b + ':' + $k)
            }
            $stick = $(if ($script:keyStick.IsChecked) { 'arrows' } else { '' })
            Set-KlLayout $Ws $Game.Leaf $Game.Name ($parts -join ', ') $stick $for
            $msg = $(if ($parts.Count -eq 0 -and $stick -eq '') { 'Saved with no keys, so the game uses the mouse only.' } elseif ($for -eq 'default') { 'Saved as the game''s default. The next time it starts, the controller presses these keys.' } else { "Saved for you, $meName. The next time you play it, the controller presses these keys." })
        }
        Log ("keys: {0} -> {1} for {2}" -f $Game.Leaf, $script:keyResult, $for)
        [void](Show-Choice $WizardName $msg @('OK'))
    }
    catch { Log ('keys: could not save - ' + $_.Exception.Message); [void](Show-Choice $WizardName ('That could not be saved: ' + $_.Exception.Message) @('OK')) }
}

# ---------------------------------------------------------------------------
#  THE WII MENU                                                  (2026-10-17)
# ---------------------------------------------------------------------------
#  The Wii Menu is Nintendo's own software, so it cannot come with the
#  wizard. Steven: "an easy spot where someone can click and it will ask them
#  for a NAND file". The engine is scripts\WiiMenu.ps1.
function Add-WiiMenuCard($panel) {
    $lib = Join-Path $ScriptsDir 'WiiMenu.ps1'
    if (-not (Test-Path -LiteralPath $lib)) { return }
    try { . $lib } catch { return }
    [void]$panel.Children.Add((New-SectionHeader 'Wii Menu'))
    $have = $false; try { $have = Test-WiiMenuInstalled $Root } catch { }
    if ($have) {
        $t = New-Text 'The Wii Menu is on this setup: Wii games start at it, like a real Wii. (The switch for it is in the list above.)' $ColOnline 13
        [void]$panel.Children.Add($t); return
    }
    $t = New-Text 'Optional. Wii games can start at the real Wii Menu, like a real Wii. It is Nintendo''s own software, so it cannot come with the wizard, but you can bring the copy from your own Wii or your own Dolphin. Without it, Wii games simply start straight away.' $ColDim 13
    [void]$panel.Children.Add($t)
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = '0,8,0,0'
    $b1 = New-Object System.Windows.Controls.Button; $b1.Content = 'Add my Wii files (a folder)...'; $b1.Padding = '12,4'; $b1.FontSize = 13
    $b1.ToolTip = 'The Wii folder from your own Dolphin, or a folder with it inside'
    $b1.Add_Click({ Invoke-WiiMenuImport })
    [void]$row.Children.Add($b1)
    $b2 = New-Object System.Windows.Controls.Button; $b2.Content = 'I have a nand.bin...'; $b2.Padding = '12,4'; $b2.FontSize = 13; $b2.Margin = '8,0,0,0'
    $b2.ToolTip = 'A backup made on a real Wii with BootMii'
    $b2.Add_Click({ Invoke-WiiMenuNandBin })
    [void]$row.Children.Add($b2)
    $b3 = New-Object System.Windows.Controls.Button; $b3.Content = 'What is a NAND?'; $b3.Padding = '12,4'; $b3.FontSize = 13; $b3.Margin = '8,0,0,0'
    $b3.Add_Click({ Show-NandWindow })
    [void]$row.Children.Add($b3)
    [void]$panel.Children.Add($row)
}

function Invoke-WiiMenuImport([string]$Folder = '') {
    if (Test-ProgramRunning @('Dolphin')) { [void](Show-Choice $WizardName 'Dolphin is open. Close the GameCube or Wii game first, then try again.' @('OK')); return }
    if ($Folder -eq '') {
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
            $dlg.Description = 'Pick the Wii folder from your own Dolphin (Dolphin: File > Open User Folder), or a folder with it inside'
            if ($dlg.ShowDialog() -ne 'OK') { return }
            $Folder = $dlg.SelectedPath
        } catch { return }
    }
    $r = Invoke-EngineWork 'copying your Wii files' @('WiiMenu.ps1') 'Import-WiiNand $args[0] $args[1]' @($Root, $Folder)
    if ($null -eq $r) { $r = @{ Ok = $false; Message = 'That did not finish. Details are in wizard.log.' } }
    Log ('wii menu: ' + $r.Message)
    if ($r.Ok -and $script:featuresOk) {
        # make sure the Wii Menu switch is on, so the files are used
        try { if (-not (Test-Feature $Root 'wiisystemmenu')) { [void](Set-Features -Root $Root -Values @{ wiisystemmenu = $true }); $fp = Join-Path $ScriptsDir 'Fix-Portability.ps1'; if (Test-Path -LiteralPath $fp) { $null = & $fp -Quiet *>&1 } } } catch { }
    }
    [void](Show-Choice $WizardName $r.Message @('OK'))
    Render-Features
}

# A BootMii nand.bin is read by Dolphin itself (it needs the keys.bin that
# BootMii saved beside it). This opens RetroBat's Dolphin and says where to
# click; afterwards the wizard picks the files up from Dolphin's own folder.
function Invoke-WiiMenuNandBin {
    if (Test-ProgramRunning @('Dolphin')) { [void](Show-Choice $WizardName 'Dolphin is open. Close the GameCube or Wii game first, then try again.' @('OK')); return }
    $exe = Join-Path $Root 'emulators\dolphin-emu\Dolphin.exe'
    if (-not (Test-Path -LiteralPath $exe)) { [void](Show-Choice $WizardName 'RetroBat''s Dolphin is not on this setup yet. Open a Wii or GameCube game once in RetroBat, then try again.' @('OK')); return }
    $pick = Show-Choice $WizardName "Dolphin reads nand.bin itself.`n`n1. Dolphin opens now.`n2. In Dolphin: Tools > Manage NAND > Import BootMii NAND Backup.`n3. Pick your nand.bin (keys.bin must be in the same folder).`n4. When it says it is done, close Dolphin and press Check here." @('Open Dolphin', 'Cancel')
    if ($pick -ne 'Open Dolphin') { return }
    try { $p = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) -PassThru } catch { [void](Show-Choice $WizardName ('Dolphin would not open: ' + $_.Exception.Message) @('OK')); return }
    $pick = Show-Choice $WizardName 'When Dolphin has finished importing and is closed, press Check.' @('Check', 'Cancel')
    if ($pick -ne 'Check') { return }
    try { . (Join-Path $ScriptsDir 'WiiMenu.ps1') } catch { }
    if (Test-WiiMenuInstalled $Root) { [void](Show-Choice $WizardName 'Found it: the Wii Menu is on this setup now.' @('OK')); Render-Features; return }
    # Dolphin may have put it in its own folder instead of RetroBat's.
    $own = Join-Path $Root 'emulators\dolphin-emu\User'
    if ((Find-WiiNandRoot $own) -ne '') { Invoke-WiiMenuImport $own; return }
    [void](Show-Choice $WizardName "The Wii Menu is not there yet. Make sure Dolphin said the import finished, then try again." @('OK'))
}

function Render-Features {
    $panel = $script:featurePanel
    $panel.Children.Clear()
    $script:featDescBlocks = @{}

    if (-not $script:featuresOk) {
        $t = New-Text 'Features.ps1 is missing, so nothing can be switched here.' $ColDim 14
        $t.Margin = '0,20,0,0'
        [void]$panel.Children.Add($t)
        [void]$panel.Children.Add((New-Text 'Everything stays on, which is the safe answer.' $ColDim 13))
        return
    }

    [void]$panel.Children.Add((New-SectionHeader 'What this setup does for you'))
    $intro = New-Text 'Untick one to switch it off. Nothing changes until Apply.' $ColDim 13
    $intro.Margin = '0,0,0,6'
    [void]$panel.Children.Add($intro)

    foreach ($k in $script:featCat.Keys) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content    = [string]$script:featCat[$k].title
        $cb.Foreground = (New-Brush $ColText)
        $cb.FontSize   = 14
        $cb.Margin     = '0,14,0,0'
        $cb.Cursor     = 'Hand'
        $cb.IsChecked  = [bool]$script:featPending[$k]

        # The KEY goes in the Tag, and the handler reads it back from $this.
        # A scriptblock built in a loop does not capture $k, it looks $k up
        # when it runs - by which time $k is the last one in the list and
        # every box would edit the same switch.
        $cb.Tag = $k
        $cb.Add_Click({
            $key = [string]$this.Tag
            $want = [bool]$this.IsChecked

            # A switch that can cost somebody something says so BEFORE the
            # box changes, not in a summary afterwards. Only 'savebackup'
            # carries one today. Warn on the way OFF only - turning a
            # protection back on never needs a confirmation.
            if (-not $want -and $script:featCat[$key].ContainsKey('warn')) {
                $pick = Show-Choice $WizardName ([string]$script:featCat[$key].warn) @('Keep it on', 'Turn it off')
                if ($pick -ne 'Turn it off') {
                    # Putting the tick back does NOT fire this handler again:
                    # Click is raised by the user, not by setting IsChecked.
                    $this.IsChecked = $true
                    return
                }
            }

            $script:featPending[$key] = $want
            Update-FeatureDesc $key
            Update-FeatureDirty
        })
        [void]$panel.Children.Add($cb)

        $t = New-Text '' $ColDim 13
        $t.Margin = '25,2,0,0'
        $t.TextWrapping = 'Wrap'
        [void]$panel.Children.Add($t)
        $script:featDescBlocks[$k] = $t
        Update-FeatureDesc $k
    }

    # The controller shortcut is not in features.ini because it is not a
    # setting of the DRIVE - it is something on this one computer. So it
    # works straight away, with no Apply, and every computer has its own.
    if ($script:padShortcutOk) {
        [void]$panel.Children.Add((New-SectionHeader 'On this computer only'))
        $pcb = New-Object System.Windows.Controls.CheckBox
        $pcb.Content    = 'Open the wizard with a controller (SELECT + START)'
        $pcb.Foreground = (New-Brush $ColText)
        $pcb.FontSize   = 14
        $pcb.Margin     = '0,8,0,0'
        $pcb.Cursor     = 'Hand'
        $padOnNow = $false
        try { $padOnNow = [bool](Test-PadShortcutOn) } catch { }
        $pcb.IsChecked  = $padOnNow
        [void]$panel.Children.Add($pcb)
        $script:padDesc = New-Text '' $ColDim 13
        $script:padDesc.Margin = '25,2,0,0'
        $script:padDesc.TextWrapping = 'Wrap'
        [void]$panel.Children.Add($script:padDesc)
        Update-PadDesc $padOnNow
        $pcb.Add_Click({
            $want = [bool]$this.IsChecked
            if ($want) { [void](Install-PadShortcut -Root $Root -Logger { param($m) Log $m }) }
            else       { [void](Remove-PadShortcut -Logger { param($m) Log $m }) }
            $on = $false
            try { $on = [bool](Test-PadShortcutOn) } catch { }
            $this.IsChecked = $on
            Update-PadDesc $on
        })
    }

    # --- the Wii Menu, from the person's own Wii (2026-10-17) ---------------
    Add-WiiMenuCard $panel

    # --- family-friendly (2026-10-25) -------------------------------------------
    if ($script:familyOk) {
        [void]$panel.Children.Add((New-SectionHeader 'Family-friendly'))
        $fon = Test-FamilyOn
        $ft = New-Text $(if ($fon) { 'On: M-rated games are hidden from RetroBat (from the next PLAY), the online library and Jump in. Untick Family-friendly above to switch it off.' } else { 'Off. Tick Family-friendly above to hide M-rated games from RetroBat, the online library and Jump in.' }) $ColDim 13
        $ft.TextWrapping = 'Wrap'
        [void]$panel.Children.Add($ft)
        $ft2 = New-Text 'A list of M-rated games comes with the wizard. Add your own games (custom games, ROM hacks) or let one through:' $ColDim 13
        $ft2.TextWrapping = 'Wrap'; $ft2.Margin = '0,4,0,0'
        [void]$panel.Children.Add($ft2)
        $frow = New-Object System.Windows.Controls.WrapPanel; $frow.Margin = '0,8,0,0'
        $fb1 = New-Object System.Windows.Controls.Button; $fb1.Content = 'Hide a game...'; $fb1.Padding = '12,4'; $fb1.FontSize = 13; $fb1.Margin = '0,0,8,0'
        $fb1.Add_Click({ Invoke-FamilyAdd $false })
        $fb2 = New-Object System.Windows.Controls.Button; $fb2.Content = 'Let a game through...'; $fb2.Padding = '12,4'; $fb2.FontSize = 13; $fb2.Margin = '0,0,8,0'
        $fb2.Add_Click({ Invoke-FamilyAdd $true })
        $fb3 = New-Object System.Windows.Controls.Button; $fb3.Content = 'See and choose games...'; $fb3.Padding = '12,4'; $fb3.FontSize = 13; $fb3.FontWeight = 'Bold'
        $fb3.ToolTip = 'Every game with its picture: what is hidden and why, suggestions, and hide or let through several at once.'
        $fb3.Add_Click({
            param($sender, $e)
            try { Start-ScriptWindow (Join-Path $ScriptsDir 'Show-FamilyManager.ps1') 'Family filter' $sender }
            catch { Log ('family filter window: ' + $_.Exception.Message); Show-FamilyList }
        })
        foreach ($x in @($fb1, $fb2, $fb3)) { [void]$frow.Children.Add($x) }
        [void]$panel.Children.Add($frow)
    }

    # --- logo outlines (2026-11-28) ------------------------------------------
    [void]$panel.Children.Add((New-SectionHeader 'Logo outlines'))
    $lgt = New-Text 'A thin white outline on dark words in game logos that vanish on the black background (like "Touched!" or "for Nintendo 3DS"). Only clear cases get it by themselves. Choose the rest, the style, and which words, in the picker.' $ColDim 13
    $lgt.TextWrapping = 'Wrap'
    [void]$panel.Children.Add($lgt)
    $lgb = New-Object System.Windows.Controls.Button
    $lgb.Content = 'Choose logos...'; $lgb.Padding = '12,4'; $lgb.FontSize = 13; $lgb.FontWeight = 'Bold'; $lgb.Margin = '0,8,0,0'; $lgb.HorizontalAlignment = 'Left'
    $lgb.ToolTip = 'Every logo on black: switch the outline on or off, outline or glow, thickness, brightness, and click words to add or take away.'
    $lgb.Add_Click({
        param($sender, $e)
        try { Wait-GamePrepIdle; Start-ScriptWindow (Join-Path $ScriptsDir 'Show-LogoGlow.ps1') 'Logo outlines' $sender }
        catch { Log ('logo outlines window: ' + $_.Exception.Message) }
    })
    [void]$panel.Children.Add($lgb)
    # (2026-12-05) its twin: logo backgrounds
    $lbb = New-Object System.Windows.Controls.Button
    $lbb.Content = 'Remove logo backgrounds...'; $lbb.Padding = '12,4'; $lbb.FontSize = 13; $lbb.FontWeight = 'Bold'; $lbb.Margin = '0,8,0,0'; $lbb.HorizontalAlignment = 'Left'
    $lbb.ToolTip = 'Takes the plain block of colour off logos (the Flashpoint ones come on one), so they sit on black like real logos. Starts on the Flash logos; search finds any game.'
    $lbb.Add_Click({
        param($sender, $e)
        try { Wait-GamePrepIdle; Start-ScriptWindow (Join-Path $ScriptsDir 'Show-LogoBackground.ps1') 'Logo backgrounds' $sender }
        catch { Log ('logo backgrounds window: ' + $_.Exception.Message) }
    })
    [void]$panel.Children.Add($lbb)

    # --- controller keys for keyboard games (2026-10-17) --------------------
    [void]$panel.Children.Add((New-SectionHeader 'Controller keys for keyboard games'))
    $kt = New-Text 'Some Flash and browser games only use the keyboard. Pick one and choose which key each controller button presses; the game then starts with those keys, and pushing in both sticks together swaps to the mouse and back.' $ColDim 13
    [void]$panel.Children.Add($kt)
    $kb2 = New-Object System.Windows.Controls.Button
    $kb2.Content = 'Set up a game''s keys...'; $kb2.Padding = '12,4'; $kb2.FontSize = 13; $kb2.Margin = '0,8,0,0'; $kb2.HorizontalAlignment = 'Left'
    $kb2.Add_Click({ Show-KeyLayoutPicker })
    [void]$panel.Children.Add($kb2)

    # --- a shortcut to one game (moved here from Help, 3.3) -----------------
    if ($script:shortcutMakerOk) {
        [void]$panel.Children.Add((New-SectionHeader 'A game on the desktop'))
        Add-ShortcutAction $panel
    }

    $foot = New-Text 'The same switches live in _Wizard\Settings\features.ini, and Show My Features.bat lists them without this window.' $ColDim 12
    $foot.Margin = '0,22,0,0'
    $foot.TextWrapping = 'Wrap'
    [void]$panel.Children.Add($foot)
}

function Invoke-FeatureApply {
    $changed = @()
    foreach ($k in @($script:featPending.Keys)) {
        if ([bool]$script:featPending[$k] -ne [bool]$script:featOrig[$k]) { $changed += $k }
    }
    if ($changed.Count -eq 0) { return }

    # Only the switches that undo something need a script run, and only those
    # need RetroBat closed. The rest are a line in a file the next run reads.
    $needsRun = @($changed | Where-Object { [bool]$script:featCat[$_].reverts })

    if ($needsRun.Count -gt 0 -and (Test-RetroBatRunning)) {
        $pick = Show-Choice $WizardName "RetroBat is open.`n`nThis change rewrites files EmulationStation reloads when it closes, so it would be thrown away." @('Close RetroBat for me', 'Cancel')
        if ($pick -ne 'Close RetroBat for me') { return }
        Close-RetroBat
        if (Test-RetroBatRunning) {
            [void](Show-Choice $WizardName 'RetroBat is still open. Close it yourself, then press Apply changes again.' @('OK'))
            return
        }
    }

    $script:featureBarText.Text = 'Working...'
    $script:win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)

    $vals = @{}
    foreach ($k in @($script:featPending.Keys)) { $vals[$k] = [bool]$script:featPending[$k] }

    try { [void](Set-Features -Root $Root -Values $vals) }
    catch {
        Log "features tab: could not write features.ini : $_"
        [void](Show-Choice $WizardName "features.ini could not be written.`n`nDetails are in wizard.log." @('OK'))
        Update-FeatureDirty
        return
    }

    # Log the whole resulting state, not just what changed. Six months from
    # now the useful question is "what was this drive set to".
    $stateText = ((@($script:featCat.Keys) | ForEach-Object {
        "$_=" + $(if ([bool]$vals[$_]) { 'on' } else { 'off' })
    }) -join ' ')
    Log ("features tab applied: " + $stateText)

    # In the update button's own order, and the order is not arbitrary:
    # step 1 puts protected files back, step 2 repairs the Wii launch
    # command and refuses to touch it if the wrapper script step 1 restores
    # is not there yet, step 3 applies settings.
    $ran = 0
    foreach ($sc in @('Restore-ProtectedFiles.ps1', 'Fix-Portability.ps1', 'Apply-Settings.ps1')) {
        $wanted = $false
        foreach ($k in $needsRun) {
            if (@($script:featCat[$k].scripts) -contains $sc) { $wanted = $true }
        }
        if ($wanted) {
            [void](Invoke-Step $sc 'applying the feature change')
            $ran++
        }
    }

    Initialize-FeatureTab
    Render-Features
    $script:uiStatus = Invoke-Health
    Render-Status
    $script:featureBar.Visibility = 'Collapsed'

    if ($ran -gt 0) {
        $script:refreshNote.Text = 'Features applied. Details are in wizard.log.'
    }
    else {
        $script:refreshNote.Text = 'Saved. It takes effect the next time that step runs.'
    }
}


# ===========================================================================
#  The Advanced per-setting editor  (Phase 4 pass 2)
# ---------------------------------------------------------------------------
#  The choices offered here come from RetroBat's OWN es_features.cfg, so they
#  are always the real accepted values for the emulator that will actually
#  run, rather than a list typed out here that would go stale on an update.
#
#  SCOPING IS NOT OPTIONAL. "internal_resolution" is defined EIGHT separate
#  times in that file for different emulators, and they do not agree: under
#  flycast it means "640x480", under dolphin it means "2". Taking the first
#  match would happily write "640x480" into a Dolphin setting and quietly
#  break GameCube and Wii. Every lookup is therefore scoped to the emulator
#  (and where it matters the core) that this console really uses.
# ===========================================================================

# Both the emulator and core name attributes can be comma separated lists,
# e.g. name="libretro, angle" and name="mupen64plus_next, ..._gles3".
function Test-NameInList([string]$Wanted, [string]$List) {
    foreach ($n in ([string]$List -split ',')) { if ($n.Trim() -ieq $Wanted) { return $true } }
    return $false
}

function Get-FeaturesXml {
    if ($script:featuresTried) { return $script:featuresXml }
    $script:featuresTried = $true
    $script:featuresXml   = $null
    $fp = Join-Path $Root 'emulationstation\.emulationstation\es_features.cfg'
    if (Test-Path -LiteralPath $fp) {
        try {
            $doc = New-Object System.Xml.XmlDocument
            $doc.Load($fp)
            $script:featuresXml = $doc
            Log 'read es_features.cfg for the advanced editor'
        }
        catch { Log "could not read es_features.cfg: $_" }
    }
    else { Log 'es_features.cfg not found - the advanced editor falls back to text boxes' }
    return $script:featuresXml
}

# Which emulator (and core) a console actually runs on. es_settings.cfg wins
# when it names one, because that is what RetroBat will really launch.
function Get-ConsoleEmulator([string]$Console) {
    $defaults = @{
        'gamecube' = @('dolphin',  '')
        'wii'      = @('dolphin',  '')
        'wiiu'     = @('cemu',     '')
        '3ds'      = @('azahar',   '')
        'nds'      = @('melonds',  '')
        'n64'      = @('libretro', 'mupen64plus_next')
        # (2026-11-30) the rest of the drive's heavy consoles
        'ps2'       = @('pcsx2',        '')
        'psx'       = @('libretro',     'mednafen_psx_hw')
        'ps3'       = @('rpcs3',        '')
        'xbox'      = @('xemu',         '')
        'xbox360'   = @('xenia-canary', '')
        'dreamcast' = @('libretro',     'flycast')
    }
    $emu = ''; $core = ''
    if ($defaults.ContainsKey($Console)) { $emu = $defaults[$Console][0]; $core = $defaults[$Console][1] }
    if ($null -eq $script:esSettingsText) {
        $script:esSettingsText = ''
        $sp = Join-Path $Root 'emulationstation\.emulationstation\es_settings.cfg'
        if (Test-Path -LiteralPath $sp) {
            try { $script:esSettingsText = [System.IO.File]::ReadAllText($sp) } catch { }
        }
    }
    $m1 = [regex]::Match($script:esSettingsText, ('name="' + [regex]::Escape($Console) + '\.emulator"\s+value="([^"]*)"'))
    if ($m1.Success -and $m1.Groups[1].Value -ne '') { $emu = $m1.Groups[1].Value }
    $m2 = [regex]::Match($script:esSettingsText, ('name="' + [regex]::Escape($Console) + '\.core"\s+value="([^"]*)"'))
    if ($m2.Success -and $m2.Groups[1].Value -ne '') { $core = $m2.Groups[1].Value }
    return @($emu, $core)
}

# Returns a list of @(label, value) pairs, or $null if RetroBat does not
# describe this setting at all (the caller then offers a plain text box).
function Get-FeatureChoices([string]$Console, [string]$Key) {
    $cacheKey = "$Console|$Key"
    if ($script:choiceCache.ContainsKey($cacheKey)) { return $script:choiceCache[$cacheKey] }

    $result     = $null
    $switchLike = $false
    $doc = Get-FeaturesXml
    if ($null -ne $doc) {
        $pair = Get-ConsoleEmulator $Console
        $emu  = [string]$pair[0]
        $core = [string]$pair[1]
        foreach ($f in @($doc.SelectNodes("//feature[@value='$Key']"))) {
            $scopeEmu = ''; $scopeCore = ''
            $n = $f.ParentNode
            while ($null -ne $n) {
                # Two traps in these three lines, both silent, both cost time:
                #
                # 1. $n.Name does NOT give the tag name here. PowerShell's XML
                #    adapter shadows a node's real properties with its
                #    attributes, and these elements have a "name" attribute, so
                #    $n.Name on <emulator name="dolphin"> returns "dolphin".
                #    It looks like it worked and every comparison quietly
                #    fails. $n.get_Name() calls the real property.
                # 2. $n.name for the attribute has the same problem in reverse,
                #    so the attribute is read with GetAttribute.
                if ($n.NodeType -eq 'Element') {
                    $tag = $n.get_Name()
                    if ($tag -eq 'emulator' -and $scopeEmu  -eq '') { $scopeEmu  = $n.GetAttribute('name') }
                    if ($tag -eq 'core'     -and $scopeCore -eq '') { $scopeCore = $n.GetAttribute('name') }
                }
                $n = $n.ParentNode
            }
            if ($emu  -ne '' -and -not (Test-NameInList $emu  $scopeEmu))  { continue }
            if ($core -ne '' -and -not (Test-NameInList $core $scopeCore)) { continue }

            $ch = New-Object System.Collections.ArrayList
            foreach ($c in @($f.SelectNodes('choice'))) {
                [void]$ch.Add(@($c.GetAttribute('name'), $c.GetAttribute('value')))
            }
            if ($ch.Count -gt 0) { $result = $ch; break }
            if ($f.GetAttribute('preset') -like 'switch*') { $switchLike = $true }
        }
    }
    # A "switch" feature has no choice list because it is simply on or off.
    if ($null -eq $result -and $switchLike) {
        $result = New-Object System.Collections.ArrayList
        [void]$result.Add(@('off', '0'))
        [void]$result.Add(@('on',  '1'))
    }
    $script:choiceCache[$cacheKey] = $result
    return $result
}

function Build-AdvancedEditor {
    if ($script:advancedBuilt) { return }
    $script:advancedBuilt = $true
    $wasLoading = $script:profileLoading
    $script:profileLoading = $true

    $panel = $script:advancedPanel
    $panel.Children.Clear()
    $script:choiceValues = @{}
    $mp = $script:mp
    if ($null -eq $mp -or -not $mp.Ok) {
        [void]$panel.Children.Add((New-Text 'No machine to edit.' $ColDim 13))
        $script:profileLoading = $wasLoading
        return
    }

    # --- Breath of the Wild --------------------------------------------------
    #  This one cannot be a tier, a pin or a per-game setting, because the
    #  settings are not RetroBat's at all: they live inside Cemu's own
    #  settings.xml under the game's graphic packs. So it stays a button,
    #  running the same script as Buttons\Apply Cemu Graphic Packs.bat.
    #
    #  It sat on the front of this tab until 2026-09-18. It is one game on one
    #  emulator, so it belongs in here with the other one-game things.
    #  The section only appears when this drive actually has Cemu on it.
    if (Test-Path -LiteralPath (Join-Path $Root 'emulators\cemu\portable')) {
        $bh = New-Text 'Breath of the Wild, on a slower computer' $ColText 15 $true
        $bh.Margin = '0,0,0,4'
        [void]$panel.Children.Add($bh)
        [void]$panel.Children.Add((New-Text 'Switches on the graphic packs that are already in this setup for it (720p, lighter shadows, and the two Nvidia smoke and cloud fixes), and sets the game itself to Vulkan with background shader building, the two settings that help it most. It only ever adds packs, it backs up Cemu''s settings first, and it is safe to press twice. Works with RetroBat open, as long as no Wii U game is running.' $ColDim 13))
        $bwhy = New-Text 'This is NOT the same thing as "One game at a time" further down, and it cannot be folded into it. Everything down there is a RetroBat setting. These are Cemu''s own graphic packs, which RetroBat has no setting for at all - including the resolution, which is the one that actually matters on a Wii U game. So this button has to stay.' $ColDim 12
        $bwhy.Margin = '0,6,0,0'; $bwhy.TextWrapping = 'Wrap'; $bwhy.MaxWidth = 560
        [void]$panel.Children.Add($bwhy)
        $gpBtn = New-Object System.Windows.Controls.Button
        $gpBtn.Content = 'Set up Breath of the Wild'
        $gpBtn.Padding = '14,6'; $gpBtn.FontSize = 14
        $gpBtn.Margin = '0,9,0,18'; $gpBtn.HorizontalAlignment = 'Left'
        $gpBtn.Add_Click({
            # (2026-11-30) The graphic packs are Cemu's own file: only Cemu has to be closed.
            # The Vulkan part is a RetroBat setting, so it waits while RetroBat is open.
            if (Test-ProgramRunning @('Cemu')) {
                [void](Show-Choice $WizardName 'Cemu is open. Close the Wii U game first - Cemu rewrites this file when it closes, so anything changed now would be thrown away.' @('OK'))
                return
            }
            $rbOpen = Test-RetroBatRunning
            $code = Invoke-Step 'Apply-GraphicPacks.ps1' 'Cemu graphic packs' @{ Quiet = $true }
            # (3.2) Vulkan and async shaders for the game itself, whatever
            # the console is set to (Steven's flag), then applied.
            if ($rbOpen) {
                if ($code -eq 0) { [void](Show-Choice $WizardName "Graphic packs done.`n`nThe Vulkan and shader part is a RetroBat setting, so press this once more after RetroBat is closed." @('OK')) }
                else { [void](Show-Choice $WizardName "That did not finish, and nothing was left half-done. Details are in wizard.log." @('OK')) }
                return
            }
            $bw = Set-BotwGameSettings
            if ($bw -gt 0) { [void](Invoke-Step 'Apply-Settings.ps1' 'applying the Breath of the Wild settings') }
            if ($code -eq 0) {
                [void](Show-Choice $WizardName ("Done: graphic packs, plus Vulkan and background shader building for the game.`n`nIf the game still struggles, drop this computer to LOW at the top of this tab. Exactly what changed is in wizard.log, and Cemu's old settings file is in _Wizard\Backups\Archive.") @('OK'))
            }
            else {
                [void](Show-Choice $WizardName ("That did not finish, and nothing was left half-done.`n`nThe usual reason is that Cemu or RetroBat is still open. The details are in wizard.log.") @('OK'))
            }
        })
        [void]$panel.Children.Add($gpBtn)
    }

    $ph = New-Text 'Pin an individual setting' $ColText 15 $true
    $ph.Margin = '0,0,0,4'
    [void]$panel.Children.Add($ph)
    [void]$panel.Children.Add((New-Text 'Every setting this page manages, with the choices RetroBat itself offers. Leave a row on "leave it to the tier" unless you have a reason: a pinned setting stops improving when the tiers improve, forever, on this computer only.' $ColDim 13))

    $labels = @{ 'tier' = 'tier'; 'console-tier' = 'console'; 'vendor' = 'brand'; 'override' = 'PINNED' }

    foreach ($console in @($script:consoles)) {
        $keys = @()
        foreach ($full in @($mp.Settings.Keys)) {
            if ($full -like "$console.*") { $keys += [string]$full }
        }
        if ($keys.Count -eq 0) { continue }

        $h = New-Text $console $ColText 14 $true
        $h.Margin = '0,16,0,4'
        [void]$panel.Children.Add($h)

        foreach ($full in $keys) {
            $short = $full.Substring($console.Length + 1)
            $row = New-Object System.Windows.Controls.StackPanel
            $row.Orientation = 'Horizontal'; $row.Margin = '0,3,0,0'

            $l = New-Text $short $ColText 12
            $l.Width = 250; $l.Margin = '0,6,0,0'
            [void]$row.Children.Add($l)

            $choices = Get-FeatureChoices $console $short
            $pinned  = $script:pendingOverrides.ContainsKey($full)

            if ($null -eq $choices) {
                # RetroBat does not describe this one. Rather than guess at
                # valid values, hand over a plain box: empty means no pin.
                $tb = New-Object System.Windows.Controls.TextBox
                $tb.Width = 230; $tb.FontSize = 12; $tb.Tag = $full
                if ($pinned) { $tb.Text = [string]$script:pendingOverrides[$full] }
                $tb.Add_TextChanged({
                    param($s2, $e2)
                    if ($script:profileLoading) { return }
                    $k = [string]$s2.Tag
                    $v = ([string]$s2.Text).Trim()
                    if ($v -eq '') { if ($script:pendingOverrides.ContainsKey($k)) { $script:pendingOverrides.Remove($k) } }
                    else { $script:pendingOverrides[$k] = $v }
                    Update-ProfileDirty
                })
                [void]$row.Children.Add($tb)
            }
            else {
                $cb = New-Object System.Windows.Controls.ComboBox
                $cb.Width = 230; $cb.FontSize = 12; $cb.Tag = $full
                [void]$cb.Items.Add('leave it to the tier')
                $vals = New-Object System.Collections.ArrayList
                $sel = 0
                $i = 1
                foreach ($pairC in $choices) {
                    [void]$cb.Items.Add(("{0}  [{1}]" -f $pairC[0], $pairC[1]))
                    [void]$vals.Add([string]$pairC[1])
                    if ($pinned -and ([string]$script:pendingOverrides[$full] -eq [string]$pairC[1])) { $sel = $i }
                    $i++
                }
                # a pin RetroBat does not list (hand edited, or a value from an
                # older version) must still be visible rather than silently lost
                if ($pinned -and $sel -eq 0) {
                    [void]$cb.Items.Add(("{0}  [{1}]  (not one of RetroBat's listed choices)" -f 'kept as it is', $script:pendingOverrides[$full]))
                    [void]$vals.Add([string]$script:pendingOverrides[$full])
                    $sel = $vals.Count
                }
                $script:choiceValues[$full] = $vals
                $cb.SelectedIndex = $sel
                $cb.Add_SelectionChanged({
                    param($s2, $e2)
                    if ($script:profileLoading) { return }
                    $k = [string]$s2.Tag
                    if ($s2.SelectedIndex -le 0) {
                        if ($script:pendingOverrides.ContainsKey($k)) { $script:pendingOverrides.Remove($k) }
                    }
                    else {
                        $script:pendingOverrides[$k] = [string]($script:choiceValues[$k])[$s2.SelectedIndex - 1]
                    }
                    Update-ProfileDirty
                })
                [void]$row.Children.Add($cb)
            }

            $src = $labels[[string]$mp.Origin[$full]]
            if (-not $src) { $src = '?' }
            $note = New-Text ("now {0}  ({1})" -f $mp.Settings[$full], $src) $ColDim 12
            $note.Margin = '12,6,0,0'
            [void]$row.Children.Add($note)

            [void]$panel.Children.Add($row)
        }
    }

    # The per-game editor lives at the bottom of the same Advanced section,
    # for the same reason the pins do: it is powerful, it is rarely wanted,
    # and somebody who has not opened Advanced should not have to read past
    # it. It is built at the same time as the pins, which is only when the
    # section is actually opened - both read the 1.4 MB es_features.cfg.
    Build-GameSettingsSection $panel

    $script:profileLoading = $wasLoading
}

# ===========================================================================
#  SETTINGS FOR ONE GAME                              (added 2026-09-18)
# ===========================================================================
#  The tiers, the per-console tiers and the pins all answer "how hard should
#  this computer work at <console>". Sometimes the honest answer is "fine
#  everywhere except this one game", and Breath of the Wild is not the only
#  one - it was just the first to be noticed.
#
#  So: pick a console, pick a game out of the list RetroBat already has, and
#  set anything RetroBat can set for that console for that one game. It is
#  stored in the PROFILE, so the tower and the laptop can disagree about the
#  same game, and it stops applying when another profile is chosen.
#
#  ONLY FOUR CONSOLES ARE OFFERED: Wii, Wii U, DS and 3DS. Those are the
#  heavy ones where a single game can be the problem. Adding another is one
#  entry in $script:GameSettingConsoles, and nothing else.
#
#  THE GAME LIST IS RETROBAT'S OWN, read out of roms\<console>\gamelist.xml.
#  What is stored is the FILE name, not the pretty name, because that is what
#  EmulationStation matches on - the same thing that made Twilight Princess
#  HD scrape as Wind Waker when both were called Zelda.rpx.
# ---------------------------------------------------------------------------
$script:GameSettingConsoles = @('wii', 'wiiu', 'nds', '3ds')   # no longer used: the list comes from the tier files (2026-11-30)
$script:gameListCache = @{}
$script:gsConsole = ''
$script:gsGame    = ''
$script:gsGamePath = ''
$script:gsGameName = ''
$script:gsCtlKinds = @()
$script:gsCtlPreview = $null
$script:gsRowPanel = $null

# The games on one console, newest gamelist.xml wins. Returns an array of
# psobjects with Name and File. Read once per console per window.
function Get-ConsoleGames([string]$Console) {
    if ($script:gameListCache.ContainsKey($Console)) { return $script:gameListCache[$Console] }

    $games = @()
    try {
        $gl = Join-Path $Root ("roms\" + $Console + "\gamelist.xml")
        if (Test-Path -LiteralPath $gl) {
            [xml]$doc = Get-Content -LiteralPath $gl -Raw
            foreach ($g in @($doc.SelectNodes('/gameList/game'))) {
                $path = [string]$g.path
                if ($path -eq '') { continue }
                $file = Split-Path $path -Leaf
                $name = [string]$g.name
                if ($name -eq '') { $name = $file }
                $rel = $path.Trim()
                if ($rel.StartsWith('./')) { $rel = $rel.Substring(2) }
                $games += (New-Object psobject -Property @{ Name = $name; File = $file; Path = $rel })
            }
        }
    }
    catch { Log ("per-game: could not read the {0} game list - {1}" -f $Console, $_.Exception.Message) }

    $games = @($games | Sort-Object Name)
    $script:gameListCache[$Console] = $games
    return $games
}

# console + file name + setting -> the key a profile stores.
function Get-GameSettingKey([string]$Console, [string]$File, [string]$Setting) {
    return ("{0}[{1}].{2}" -f $Console, $File, $Setting)
}

# Everything one tier says about one console, straight out of its own file.
# Read fresh rather than remembered, so improving a tier later improves what
# this offers - the same promise the tiers make everywhere else.
function Get-TierConsoleSettings([string]$Tier, [string]$Console) {
    $out = [ordered]@{}
    try {
        $ini = Read-ProfileIni (Join-Path $Ws ('Program\machine\tiers\' + $Tier + '.ini'))
        if ($ini.Contains($Console)) {
            foreach ($k in ($ini[$Console]).Keys) { $out[$k] = [string](($ini[$Console])[$k]) }
        }
    }
    catch { Log ("per-game: could not read the {0} tier - {1}" -f $Tier, $_.Exception.Message) }
    return $out
}

# Which tier this game is currently set to, or '' for "not set to one".
# A game whose settings match a tier exactly IS that tier; anything else is
# a hand-made mixture and says so rather than pretending to be a tier.
function Get-GameTier([string]$Console, [string]$File) {
    $mine = @{}
    $prefix = ("{0}[{1}]." -f $Console, $File)
    foreach ($k in @($script:pendingGameSettings.Keys)) {
        if ($k.StartsWith($prefix)) { $mine[$k.Substring($prefix.Length)] = [string]$script:pendingGameSettings[$k] }
    }
    if ($mine.Count -eq 0) { return '' }
    foreach ($t in $script:TierNames) {
        $tier = Get-TierConsoleSettings $t $Console
        if ($tier.Count -ne $mine.Count) { continue }
        $same = $true
        foreach ($k in $tier.Keys) {
            if (-not $mine.ContainsKey($k) -or [string]$mine[$k] -ne [string]$tier[$k]) { $same = $false; break }
        }
        if ($same) { return $t }
    }
    return 'custom'
}

# Put one game on a whole tier, or take it off one. Everything this game had
# is cleared first, so switching tiers cannot leave a stray setting from the
# last one behind.
function Set-GameTier([string]$Console, [string]$File, [string]$Tier) {
    $prefix = ("{0}[{1}]." -f $Console, $File)
    foreach ($k in @($script:pendingGameSettings.Keys)) {
        if ($k.StartsWith($prefix)) { $script:pendingGameSettings.Remove($k) }
    }
    if ($Tier -ne '') {
        foreach ($kv in (Get-TierConsoleSettings $Tier $Console).GetEnumerator()) {
            $script:pendingGameSettings[($prefix + $kv.Key)] = [string]$kv.Value
        }
    }
    Update-ProfileDirty
    Build-GameSettingRows
}

function Build-GameSettingsSection($panel) {
    # The two dropdowns start empty every time this is built, so the boxes on
    # screen and these two variables cannot disagree.
    $script:gsConsole = ''
    $script:gsGame    = ''
    $script:gsGamePath = ''
    $script:gsGameName = ''

    $h = New-Text 'One game at a time' $ColText 15 $true
    $h.Margin = '0,26,0,4'
    [void]$panel.Children.Add($h)
    [void]$panel.Children.Add((New-Text 'For when a console is fine except for one game. Pick it here and set whatever RetroBat can set, for that game only. Saved in this machine, so another computer can make its own choice - and Apply changes is what makes it real.' $ColDim 13))

    $pick = New-Object System.Windows.Controls.StackPanel
    $pick.Orientation = 'Horizontal'; $pick.Margin = '0,10,0,0'

    [void]$pick.Children.Add((New-Text 'Console' $ColDim 13))
    $cc = New-Object System.Windows.Controls.ComboBox
    $cc.Width = 110; $cc.FontSize = 13; $cc.Margin = '8,0,0,0'
    [void]$cc.Items.Add('pick one')
    # (2026-11-30) every console the tier files know, not only the Nintendo four
    foreach ($c in @($script:consoles)) {
        if (Test-Path -LiteralPath (Join-Path $Root ("roms\" + $c))) { [void]$cc.Items.Add($c) }
    }
    $cc.SelectedIndex = 0
    $cc.Add_SelectionChanged({
        param($s2, $e2)
        if ($script:profileLoading) { return }
        $v = [string]$s2.SelectedItem
        if ($v -eq 'pick one') { $v = '' }
        $script:gsConsole = $v
        $script:gsGame    = ''
        $script:gsGamePath = ''
        $script:gsGameName = ''
        Update-GameList
        Build-GameSettingRows
    })
    [void]$pick.Children.Add($cc)
    $script:gsConsoleBox = $cc

    [void]$pick.Children.Add((New-Text 'Game' $ColDim 13))
    $gc = New-Object System.Windows.Controls.ComboBox
    $gc.Width = 330; $gc.FontSize = 13; $gc.Margin = '8,0,0,0'
    $gc.Add_SelectionChanged({
        param($s2, $e2)
        if ($script:profileLoading) { return }
        $i = $s2.SelectedIndex
        $games = @(Get-ConsoleGames $script:gsConsole)
        if ($i -ge 1 -and $i -le $games.Count) {
            $script:gsGame     = [string]$games[$i - 1].File
            $script:gsGamePath = [string]$games[$i - 1].Path
            $script:gsGameName = [string]$games[$i - 1].Name
        }
        else { $script:gsGame = ''; $script:gsGamePath = ''; $script:gsGameName = '' }
        Build-GameSettingRows
    })
    [void]$pick.Children.Add($gc)
    $script:gsGameBox = $gc
    [void]$panel.Children.Add($pick)

    $rows = New-Object System.Windows.Controls.StackPanel
    $rows.Margin = '0,10,0,0'
    $script:gsRowPanel = $rows
    [void]$panel.Children.Add($rows)

    # Anything already set on this profile, so a page that has never been
    # touched still SHOWS what is in force. Without this the only way to find
    # out would be to open the .ini.
    $already = @($script:pendingGameSettings.Keys)
    if ($already.Count -gt 0) {
        $t = New-Text 'Already set on this machine:' $ColText 13 $true
        $t.Margin = '0,16,0,4'
        [void]$panel.Children.Add($t)
        foreach ($k in ($already | Sort-Object)) {
            $line = New-Text ("{0}  =  {1}" -f $k, $script:pendingGameSettings[$k]) $ColDim 12
            $line.TextWrapping = 'Wrap'; $line.Margin = '0,2,0,0'
            [void]$panel.Children.Add($line)
        }
    }

    Update-GameList
    Build-GameSettingRows
}

function Update-GameList {
    if ($null -eq $script:gsGameBox) { return }
    $wasLoading = $script:profileLoading
    $script:profileLoading = $true
    $script:gsGameBox.Items.Clear()
    [void]$script:gsGameBox.Items.Add('pick a game')
    if ($script:gsConsole -ne '') {
        foreach ($g in @(Get-ConsoleGames $script:gsConsole)) { [void]$script:gsGameBox.Items.Add([string]$g.Name) }
    }
    $script:gsGameBox.SelectedIndex = 0
    $script:profileLoading = $wasLoading
}

# --- which controllers this game says, and is set to --------------------
#  Wii and Wii U only. Unlike everything else on this tab, the answer lives
#  in _Wizard\Settings\controllers.ini and is shared by EVERY computer -
#  which controller a game wants is about the room, not the machine. Only
#  written when Apply changes is pressed, like the rest of the tab.
function Add-ControllerRow {
    if (-not $script:gameInfoOk) { return }
    if (@('wii', 'wiiu') -notcontains $script:gsConsole) { return }
    $kinds = @()
    try { $kinds = @(Get-ControllerKinds $Root $script:gsConsole) } catch { Log "per-game: controller kinds - $_" }
    if ($kinds.Count -eq 0) { return }

    $gKey = ConvertTo-GiKey $script:gsGamePath
    $slot = $script:gsConsole + '|' + $gKey
    $cur = ''
    if ($script:pendingControllers.ContainsKey($slot)) { $cur = [string]$script:pendingControllers[$slot].Kind }
    elseif ($script:origControllers.ContainsKey($slot)) { $cur = [string]$script:origControllers[$slot] }

    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.Margin = '0,0,0,4'
    $l = New-Text 'Controllers (every computer)' $ColText 13 $true
    $l.Width = 250; $l.Margin = '0,6,0,0'
    [void]$row.Children.Add($l)

    $cb = New-Object System.Windows.Controls.ComboBox
    $cb.Width = 430; $cb.FontSize = 13
    $script:gsCtlKinds = $kinds
    $sel = -1; $i = 0
    foreach ($k in $kinds) {
        $m = [string]$k.Menu
        if ($m -eq '') { $m = [string]$k.Name }
        [void]$cb.Items.Add($m)
        if ($k.Name -eq $cur) { $sel = $i }
        $i++
    }
    if ($sel -lt 0) {
        $txt = 'not set yet - the menu shows nothing'
        if ($cur -ne '') { $txt = ("'{0}' - not one of controllers.ini's kinds" -f $cur) }
        [void]$cb.Items.Add($txt)
        $sel = $kinds.Count
    }
    $cb.SelectedIndex = $sel
    $cb.Add_SelectionChanged({
        param($s2, $e2)
        if ($script:profileLoading) { return }
        $i2 = $s2.SelectedIndex
        if ($i2 -lt 0 -or $i2 -ge @($script:gsCtlKinds).Count) { return }
        $k2 = $script:gsCtlKinds[$i2]
        $slot2 = $script:gsConsole + '|' + (ConvertTo-GiKey $script:gsGamePath)
        $script:pendingControllers[$slot2] = New-Object psobject -Property @{
            Console = $script:gsConsole; Path = $script:gsGamePath; Name = $script:gsGameName; Kind = [string]$k2.Name
        }
        if ($null -ne $script:gsCtlPreview) { $script:gsCtlPreview.Text = ('The menu will say:  Controllers: ' + [string]$k2.Label) }
        Update-ProfileDirty
    })
    [void]$row.Children.Add($cb)
    [void]$script:gsRowPanel.Children.Add($row)

    $pv = ''
    if ($sel -lt $kinds.Count) { $pv = 'The menu says:  Controllers: ' + [string]$kinds[$sel].Label }
    $prev = New-Text $pv $ColDim 12
    $prev.TextWrapping = 'Wrap'; $prev.MaxWidth = 680; $prev.Margin = '0,0,0,4'
    $script:gsCtlPreview = $prev
    [void]$script:gsRowPanel.Children.Add($prev)

    if ($script:gsConsole -eq 'wiiu') {
        $n = New-Text 'Real Wii Remotes are all or nothing on Wii U: with them, controllers AND the Wii U GamePad stop working in that game. A game that needs the GamePad cannot go on real Wii Remotes.' $ColDim 12
        $n.TextWrapping = 'Wrap'; $n.MaxWidth = 680; $n.Margin = '0,0,0,12'
        [void]$script:gsRowPanel.Children.Add($n)
    }
    else {
        $n = New-Text 'On Wii this only changes the words in the menu. How the game runs is not affected.' $ColDim 12
        $n.Margin = '0,0,0,12'
        [void]$script:gsRowPanel.Children.Add($n)
    }
}

# One row per setting the chosen console offers, showing what this game is
# currently set to. Rebuilt whenever the console or the game changes.
function Build-GameSettingRows {
    if ($null -eq $script:gsRowPanel) { return }
    $wasLoading = $script:profileLoading
    $script:profileLoading = $true
    $script:gsRowPanel.Children.Clear()

    if ($script:gsConsole -eq '' -or $script:gsGame -eq '') {
        [void]$script:gsRowPanel.Children.Add((New-Text 'Pick a console and a game to see what can be set for it.' $ColDim 12))
        $script:profileLoading = $wasLoading
        return
    }

    Add-ControllerRow

    $mp = $script:mp
    $keys = @()
    if ($null -ne $mp -and $mp.Ok) {
        foreach ($full in @($mp.Settings.Keys)) {
            if ($full -like ($script:gsConsole + '.*')) { $keys += [string]$full }
        }
    }
    if ($keys.Count -eq 0) {
        [void]$script:gsRowPanel.Children.Add((New-Text 'The machine settings have nothing listed for this console.' $ColDim 12))
        $script:profileLoading = $wasLoading
        return
    }

    $f = New-Text ("File name: " + $script:gsGame) $ColDim 12
    $f.Margin = '0,0,0,10'; $f.TextWrapping = 'Wrap'
    [void]$script:gsRowPanel.Children.Add($f)

    # --- the easy answer, first --------------------------------------------
    #  Almost nobody wants to know what melonds_polygon does. What they want
    #  is "this one game stutters and the rest of the console is fine", and
    #  the honest answer to that is "run this game at the Low tier" - which is
    #  the same sentence the per-console tiers already say, one level further
    #  in. It reads the tier's file at the moment you pick it, so a game set
    #  to Low keeps improving whenever the Low tier improves.
    $tierRow = New-Object System.Windows.Controls.StackPanel
    $tierRow.Orientation = 'Horizontal'; $tierRow.Margin = '0,0,0,6'
    $tl = New-Text 'Run this game at' $ColText 13 $true
    $tl.Width = 250; $tl.Margin = '0,6,0,0'
    [void]$tierRow.Children.Add($tl)

    $tcb = New-Object System.Windows.Controls.ComboBox
    $tcb.Width = 230; $tcb.FontSize = 13
    [void]$tcb.Items.Add('same as the rest of the console')
    [void]$tcb.Items.Add('low  -  smoothest')
    [void]$tcb.Items.Add('medium')
    [void]$tcb.Items.Add('high  -  best picture')
    $cur = Get-GameTier $script:gsConsole $script:gsGame
    switch ($cur) {
        'low'    { $tcb.SelectedIndex = 1 }
        'medium' { $tcb.SelectedIndex = 2 }
        'high'   { $tcb.SelectedIndex = 3 }
        'custom' { [void]$tcb.Items.Add('settings of your own, below'); $tcb.SelectedIndex = 4 }
        default  { $tcb.SelectedIndex = 0 }
    }
    $tcb.Add_SelectionChanged({
        param($s2, $e2)
        if ($script:profileLoading) { return }
        $i = $s2.SelectedIndex
        $t = ''
        if ($i -eq 1) { $t = 'low' } elseif ($i -eq 2) { $t = 'medium' } elseif ($i -eq 3) { $t = 'high' }
        elseif ($i -ge 4) { return }   # "settings of your own" is a description, not a choice
        Set-GameTier $script:gsConsole $script:gsGame $t
    })
    [void]$tierRow.Children.Add($tcb)
    [void]$script:gsRowPanel.Children.Add($tierRow)

    [void]$script:gsRowPanel.Children.Add((New-Text 'That is the whole answer for "this one game stutters". It fills in every setting below from that tier, for this game only. Press Apply changes to make it real.' $ColDim 12))

    # Wii U is the honest exception and it is worth saying so here rather
    # than letting somebody set Mario Kart to Low and wonder why nothing
    # happened. Cemu's resolution lives in its graphic packs, which RetroBat
    # has no setting for at all - hence the separate button further up.
    if ($script:gsConsole -eq 'wiiu') {
        $warn = New-Text 'Wii U is the exception: the setting that actually matters for a Wii U game is Cemu''s resolution, and RetroBat has no control over it - it lives in Cemu''s graphic packs. For a heavy Wii U game use the "Set up Breath of the Wild" button above instead. This tier still changes the few things RetroBat can reach.' '#FFE5B83B' 12
        $warn.Margin = '0,6,0,0'; $warn.TextWrapping = 'Wrap'; $warn.MaxWidth = 560
        [void]$script:gsRowPanel.Children.Add($warn)
    }

    $sep = New-Text 'Or set them one at a time:' $ColText 13 $true
    $sep.Margin = '0,14,0,4'
    [void]$script:gsRowPanel.Children.Add($sep)

    foreach ($full in $keys) {
        $short  = $full.Substring($script:gsConsole.Length + 1)
        $gsKey  = Get-GameSettingKey $script:gsConsole $script:gsGame $short
        $isSet  = $script:pendingGameSettings.ContainsKey($gsKey)

        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'; $row.Margin = '0,3,0,0'
        $l = New-Text $short $ColText 12
        $l.Width = 250; $l.Margin = '0,6,0,0'
        [void]$row.Children.Add($l)

        $choices = Get-FeatureChoices $script:gsConsole $short

        if ($null -eq $choices) {
            $tb = New-Object System.Windows.Controls.TextBox
            $tb.Width = 230; $tb.FontSize = 12; $tb.Tag = $gsKey
            if ($isSet) { $tb.Text = [string]$script:pendingGameSettings[$gsKey] }
            $tb.Add_TextChanged({
                param($s2, $e2)
                if ($script:profileLoading) { return }
                $k = [string]$s2.Tag
                $v = ([string]$s2.Text).Trim()
                if ($v -eq '') { if ($script:pendingGameSettings.ContainsKey($k)) { $script:pendingGameSettings.Remove($k) } }
                else { $script:pendingGameSettings[$k] = $v }
                Update-ProfileDirty
            })
            [void]$row.Children.Add($tb)
        }
        else {
            $cb = New-Object System.Windows.Controls.ComboBox
            $cb.Width = 230; $cb.FontSize = 12; $cb.Tag = $gsKey
            [void]$cb.Items.Add('same as the rest of the console')
            $vals = New-Object System.Collections.ArrayList
            $sel = 0; $i = 1
            foreach ($pairC in $choices) {
                [void]$cb.Items.Add(("{0}  [{1}]" -f $pairC[0], $pairC[1]))
                [void]$vals.Add([string]$pairC[1])
                if ($isSet -and ([string]$script:pendingGameSettings[$gsKey] -eq [string]$pairC[1])) { $sel = $i }
                $i++
            }
            # A value RetroBat does not list - hand edited, or from an older
            # version - must stay visible rather than be silently dropped.
            if ($isSet -and $sel -eq 0) {
                [void]$cb.Items.Add(("kept as it is  [{0}]  (not one of RetroBat's listed choices)" -f $script:pendingGameSettings[$gsKey]))
                [void]$vals.Add([string]$script:pendingGameSettings[$gsKey])
                $sel = $vals.Count
            }
            $script:choiceValues[$gsKey] = $vals
            $cb.SelectedIndex = $sel
            $cb.Add_SelectionChanged({
                param($s2, $e2)
                if ($script:profileLoading) { return }
                $k = [string]$s2.Tag
                if ($s2.SelectedIndex -le 0) {
                    if ($script:pendingGameSettings.ContainsKey($k)) { $script:pendingGameSettings.Remove($k) }
                }
                else {
                    $script:pendingGameSettings[$k] = [string]($script:choiceValues[$k])[$s2.SelectedIndex - 1]
                }
                Update-ProfileDirty
            })
            [void]$row.Children.Add($cb)
        }

        $note = New-Text ("console is on {0}" -f $mp.Settings[$full]) $ColDim 12
        $note.Margin = '12,6,0,0'
        [void]$row.Children.Add($note)
        [void]$script:gsRowPanel.Children.Add($row)
    }

    $script:profileLoading = $wasLoading
}


# --- writing the [overrides] section ---------------------------------------

function Remove-TrailingBlanks($out) {
    while ($out.Count -gt 0 -and [string]$out[$out.Count - 1] -eq '') { $out.RemoveAt($out.Count - 1) }
}

function Format-PinLine([string]$Key, [string]$Value, [string]$Comment = '') {
    $pad = 31
    if ($Key.Length -ge $pad) { $pad = $Key.Length + 1 }
    $line = $Key.PadRight($pad) + '= ' + $Value
    if ($Comment -ne '') { $line = $line.PadRight(44) + '  ' + $Comment }
    return $line
}

function Add-NewPins($out, $remaining) {
    Remove-TrailingBlanks $out
    if ($remaining.Count -eq 0) { return }
    $stamp = Get-Date -Format 'yyyy-MM-dd'
    foreach ($k in ($remaining.Keys | Sort-Object)) {
        $out.Add((Format-PinLine $k ([string]$remaining[$k]) "; pinned from the Setup Wizard, $stamp"))
    }
}

# Rewrites [overrides] while keeping the comments, including the trailing
# "why" comment on any line whose value has not changed. Those annotations are
# most of what makes this file worth reading.
# Rewrites ONE section of a profile file, keeping every other line and every
# comment exactly as it was. Used for [overrides] and, since 2026-09-18, for
# [game-settings] as well - the job is identical and two copies of this would
# be two copies to keep in step.
function Set-ProfileOverrides {
    [CmdletBinding()]
    param(
        [string]    $ProfileFile,
        [hashtable] $Pins,
        [string]    $Section = 'overrides',
        [string]    $Header  = '; Individual settings pinned for this machine only.'
    )
    $lines = @([System.IO.File]::ReadAllLines($ProfileFile))
    $remaining = @{}
    foreach ($k in $Pins.Keys) { $remaining[$k] = [string]$Pins[$k] }

    $out = New-Object System.Collections.Generic.List[string]
    $inSection = $false
    $found     = $false
    $dropCont  = $false

    foreach ($line in $lines) {
        $t = ([string]$line).Trim()

        if ($t.StartsWith('[') -and $t.EndsWith(']')) {
            if ($inSection) { Add-NewPins $out $remaining; $out.Add('') }
            $inSection = ($t -ieq ('[' + $Section + ']'))
            if ($inSection) { $found = $true }
            $dropCont = $false
            $out.Add($line)
            continue
        }
        if (-not $inSection) { $out.Add($line); continue }

        if ($t -eq '') { $dropCont = $false; $out.Add($line); continue }

        if ($t.StartsWith(';') -or $t.StartsWith('#')) {
            # A deeply indented comment straight after a line we just removed or
            # rewrote is that line's own trailing comment, wrapped onto a second
            # line. It has to go with it, or it dangles under something else.
            if ($dropCont -and ([string]$line -match '^\s{20,}[;#]')) { continue }
            $dropCont = $false
            $out.Add($line); continue
        }

        $eq = $t.IndexOf('=')
        if ($eq -lt 1) { $dropCont = $false; $out.Add($line); continue }
        $key = $t.Substring(0, $eq).Trim()
        $oldVal = $t.Substring($eq + 1)
        $semi = $oldVal.IndexOf(';')
        if ($semi -ge 0) { $oldVal = $oldVal.Substring(0, $semi) }
        $oldVal = $oldVal.Trim()

        if ($remaining.ContainsKey($key)) {
            $newVal = [string]$remaining[$key]
            $remaining.Remove($key)
            if ($newVal -eq $oldVal) {
                $out.Add($line)          # unchanged: keep the line and its reason
                $dropCont = $false
            }
            else {
                $out.Add((Format-PinLine $key $newVal))   # changed: the old reason may no longer be true
                $dropCont = $true
            }
        }
        else {
            $dropCont = $true            # un-pinned: drop it and its wrapped comment
        }
    }

    if ($inSection) { Add-NewPins $out $remaining }
    elseif (-not $found) {
        $out.Add('')
        $out.Add('[' + $Section + ']')
        $out.Add($Header)
        Add-NewPins $out $remaining
    }

    [System.IO.File]::WriteAllLines($ProfileFile, $out, (New-Object System.Text.UTF8Encoding($false)))
}

# ===========================================================================
#  THE SAVES TAB   (Phase 5, added 2026-08-29)
# ===========================================================================
#  A window over what Backups\Saves\ already does, and nothing more. Every rule
#  about what counts as a game lives in scripts\SaveIndex.ps1, which is shared
#  with Buttons\Browse My Saves.bat, so the button and the window can
#  never disagree with each other.
#
#  WHY IT DOES NOT WALK THE VERSIONS FOLDER
#    Backups\Saves\Versions\ holds thousands of entries, most of them Wii and
#    3DS internal memory. Listing it takes tens of seconds on a USB drive,
#    which is exactly why the old Restore A Save button feels slow. This tab
#    reads index.json instead, which is one file, and only opens a game's own
#    history folders when that game is clicked.
#
#  THE ONE REAL IMPROVEMENT OVER THE OLD BUTTON
#    Wii and 3DS keep a single game's save in SEVERAL files. The old tool
#    listed them separately and printed a warning telling you to restore each
#    one and match the dates by hand. This groups them and puts the whole set
#    back from one moment in time, choosing for each file the newest version
#    that existed at or before that moment. A file with no version that old
#    did not exist yet and is left alone, and it says so.
# ===========================================================================

$script:saveGames    = @()
$script:saveList     = @()
$script:saveShowAll  = $false
$script:saveSelected = $null
$script:saveConsole  = 'All consoles'
$script:saveConsoleLoading = $false
$script:saveFound    = @{}

# A small dark dialog that asks for one line of text. Show-Choice only offers
# buttons, and naming a game needs typing. Same script-scope rule as
# Show-Choice: event handlers cannot see a function's local variables.
function Show-TextInput([string]$Title, [string]$Message, [string]$Default = '') {
    Close-Splash
    $w = New-Object System.Windows.Window
    Start-PadForDialogs   # a controller works in this box even with no main window open
    $w.Title = $Title; $w.Width = 460; $w.SizeToContent = 'Height'
    $w.WindowStartupLocation = 'CenterScreen'; $w.ResizeMode = 'NoResize'
    $w.Background = (New-Brush $ColBg); $w.Topmost = $true; Set-DialogOwner $w
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'
    $msg = New-Text $Message $ColText 14; $msg.Margin = '0,0,0,12'
    [void]$sp.Children.Add($msg)
    $box = New-Object System.Windows.Controls.TextBox
    $box.Text = $Default; $box.FontSize = 15; $box.Padding = '6,4'
    [void]$sp.Children.Add($box)
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Right'; $row.Margin = '0,16,0,0'
    $script:textResult = ''
    $script:textWin    = $w
    $script:textBox    = $box
    foreach ($label in @('Cancel', 'Save')) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $label; $b.Margin = '8,0,0,0'; $b.Padding = '16,7'; $b.FontSize = 14; $b.Tag = $label
        $b.Add_Click({
            param($s, $e)
            if ([string]$s.Tag -eq 'Save') { $script:textResult = [string]$script:textBox.Text }
            $script:textWin.Close()
        })
        [void]$row.Children.Add($b)
    }
    [void]$sp.Children.Add($row)
    $w.Content = $sp
    [void]$w.ShowDialog()
    return $script:textResult
}

# Reads the backup index. No disk walking, so this is cheap enough to re-run
# after every backup and every restore.
# ---------------------------------------------------------------------------
#  EVERY SAVE IN ONE FILE                                       (2026-10-17)
# ---------------------------------------------------------------------------
#  The engine is scripts\SaveTransfer.ps1. Export packs <RetroBat>\saves into
#  one .zip wherever the person chooses; Import puts one back after packing
#  the saves here into _Wizard\Backups\Archive\ first.
function Initialize-SaveTransfer {
    $ex = $script:win.FindName('SaveExportBtn'); $im = $script:win.FindName('SaveImportBtn')
    $lib = Join-Path $ScriptsDir 'SaveTransfer.ps1'
    if (-not (Test-Path -LiteralPath $lib)) { $bar = $script:win.FindName('SaveTransferBar'); if ($null -ne $bar) { $bar.Visibility = 'Collapsed' }; return }
    if ($null -ne $ex) { $ex.Add_Click({ Invoke-SaveExport }) }
    if ($null -ne $im) { $im.Add_Click({ Invoke-SaveImport }) }
}
function Invoke-SaveExport {
    if (Test-GameRunning) { [void](Show-Choice $WizardName 'A game is running. Close it first, so it has finished saving.' @('OK')); return }
    try {
        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        $dlg.Title = 'Where should the saves file go?'
        $dlg.FileName = ('RetroBat saves {0}.zip' -f (Get-Date -Format 'yyyy-MM-dd'))
        $dlg.Filter = 'Saves file (*.zip)|*.zip'
        $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
        if (-not $dlg.ShowDialog()) { return }
        $out = $dlg.FileName
    } catch { return }
    $r = Invoke-EngineWork 'packing your saves' @('SaveTransfer.ps1') 'Export-RetroBatSaves $args[0] $args[1] '''' { param($n, $of) $global:WorkSync.Detail = (''{0:N0} of {1:N0} files'' -f $n, $of) }' @($Root, $out)
    if ($null -eq $r) { $r = @{ Ok = $false; Message = 'That did not finish. Details are in wizard.log.' } }
    Log ('saves: export - ' + $r.Message)
    $msg = [string]$r.Message
    if ($r.Ok) { $msg += "`n`nTo bring them back, here or on another setup: Saves, Import saves, and pick this file." }
    [void](Show-Choice $WizardName $msg @('OK'))
}
function Invoke-SaveImport {
    if (Test-GameRunning) { [void](Show-Choice $WizardName 'A game is running. Close it first, then try again.' @('OK')); return }
    try {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Pick a saves file made with Export saves'
        $dlg.Filter = 'Saves file (*.zip)|*.zip'
        $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
        if (-not $dlg.ShowDialog()) { return }
        $zf = $dlg.FileName
    } catch { return }
    $pick = Show-Choice $WizardName ("Put the saves from {0} in place?`n`nA save in the file replaces the same save here. Saves that are only here stay. The saves here now are packed into a safety copy first, so this can be undone." -f [System.IO.Path]::GetFileName($zf)) @('Import', 'Cancel')
    if ($pick -ne 'Import') { return }
    $r = Invoke-EngineWork 'bringing your saves in' @('SaveTransfer.ps1') 'Import-RetroBatSaves $args[0] $args[1] $args[2]' @($Root, $Ws, $zf)
    if ($null -eq $r) { $r = @{ Ok = $false; Message = 'That did not finish. Details are in wizard.log.' } }
    Log ('saves: import - ' + $r.Message)
    [void](Show-Choice $WizardName ([string]$r.Message) @('OK'))
}

# (2026-12-14, night shift) Rebuilds game-names-found.txt in a hidden
# PowerShell of its own (GameNames.ps1 is functions only, so it can be
# dot-sourced there). At most once every 5 minutes, however often the Saves
# tab is refreshed. The next time the Saves tab is built, it reads the new list.
$script:namesRefreshAt = [DateTime]::MinValue
function Start-GameNameRefresh {
    if (([DateTime]::UtcNow - $script:namesRefreshAt).TotalMinutes -lt 5) { return }
    $script:namesRefreshAt = [DateTime]::UtcNow
    try {
        $gn = (Join-Path $ScriptsDir 'GameNames.ps1') -replace "'", "''"
        $r  = ([string]$Root) -replace "'", "''"
        $b  = ([string]$script:saveBackupRoot) -replace "'", "''"
        $cmd = "& { . '$gn'; [void](Update-GameNameCache -Root '$r' -BackupRoot '$b') }"
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', ('"' + $cmd + '"')) -WindowStyle Hidden
        Log 'saves tab: the game names list is out of date; using it as it is and updating it in the background'
    } catch { Log ('saves tab: background names update - ' + $_.Exception.Message) }
}

function Initialize-Saves {
    $script:saveBackupRoot  = Join-Path $Ws 'Backups\Saves'
    $script:saveVersionRoot = Join-Path $script:saveBackupRoot 'Versions'
    $script:saveIndexPath   = Join-Path $script:saveBackupRoot 'index.json'
    $script:saveNamesPath   = Join-Path $script:saveBackupRoot 'game-name-shortcuts.txt'
    $script:saveGames       = @()
    $script:saveSelected    = $null
    try {
        # Work out what the game codes mean, if that has not been done lately.
        # It is cached in game-names-found.txt and only rebuilt when it is
        # missing, a month old, or a gamelist.xml has changed (which happens
        # when games are added or re-scraped). Well under a second either way.
        # (2026-12-14, night shift) If a names list is already here but out of
        # date, it is used as it is and brought up to date in the background, so
        # the window no longer waits for it. The rebuild took 3-35 s, and it was
        # needed on most opens after a play session, because PLAY's game prep
        # touches the gamelists. Only a drive with no list at all builds it here.
        try {
            if ((Test-Path -LiteralPath (Get-GameNameCachePath $script:saveBackupRoot)) -and
                (Test-GameNameCacheStale -Root $Root -BackupRoot $script:saveBackupRoot)) {
                Start-GameNameRefresh
            }
            elseif (Update-GameNameCache -Root $Root -BackupRoot $script:saveBackupRoot) {
                Log 'saves tab: rebuilt the found-names list'
            }
        }
        catch { Log ("saves tab: could not work out game names - {0}" -f $_.Exception.Message) }

        $script:saveFound = Read-GameNameCache (Get-GameNameCachePath $script:saveBackupRoot) $Root

        $idx = Read-SaveIndex $script:saveIndexPath
        $nms = Read-GameNames $script:saveNamesPath
        $script:saveGames = @(Get-SaveGames -Index $idx -Names $nms -Found $script:saveFound)

        # The save states Quarantine-Savestates.ps1 has put aside (every
        # emulator since 2026-10-11, Dolphin before that). They
        # are attached to the games they belong to rather than being given a
        # section of their own, because a section at the bottom is a section
        # nobody opens.
        $qRoot  = Join-Path $Ws 'Backups\Archive\quarantined-savestates'
        $states = @(Get-QuarantinedSavestates $qRoot)
        $script:saveGames = @(Add-SavestatesToGames -Games $script:saveGames -Savestates $states -Found $script:saveFound)

        Log ("saves tab: {0} groups from {1} tracked files, {2} names known, {3} mid-game autosaves" -f `
             $script:saveGames.Count, $idx.Count, $script:saveFound.Count, $states.Count)
    }
    catch { Log ("saves tab: could not read the backup index - {0}" -f $_.Exception.Message) }
}

# Fills the console dropdown from the systems actually present, so it never
# offers a console this drive does not have.
function Render-SaveConsoleList {
    $cb = $script:saveConsoleBx
    $script:saveConsoleLoading = $true      # stop SelectionChanged firing while filling
    $cb.Items.Clear()
    [void]$cb.Items.Add('All consoles')
    $pool = @($script:saveGames | Where-Object { $script:saveShowAll -or $_.Category -eq 'game' })
    foreach ($sys in @($pool | ForEach-Object { $_.System } | Sort-Object -Unique)) {
        [void]$cb.Items.Add($sys)
    }
    if ($cb.Items.Contains($script:saveConsole)) { $cb.SelectedItem = $script:saveConsole }
    else { $cb.SelectedIndex = 0; $script:saveConsole = 'All consoles' }
    $script:saveConsoleLoading = $false
}

function Render-SaveGames {
    $lb = $script:saveListBox
    $lb.Items.Clear()
    $script:saveList = @($script:saveGames | Where-Object {
        ($script:saveShowAll -or $_.Category -eq 'game') -and
        ($script:saveConsole -eq 'All consoles' -or $_.System -eq $script:saveConsole)
    })

    foreach ($g in $script:saveList) {
        $when = ''
        if ($g.Changed -gt [datetime]::MinValue) { $when = $g.Changed.ToString('ddd  yyyy-MM-dd  HH:mm') }
        $tag = ''
        if ($g.Category -eq 'arcade') { $tag = '   (arcade memory)' }
        if ($g.Category -eq 'system') { $tag = '   (system files)' }
        # Marked right here in the main list, on purpose.
        if ($g.Savestates -and $g.Savestates.Count -gt 0) {
            $tag += ('   * {0} SAVE STATE{1}' -f $g.Savestates.Count,
                     $(if ($g.Savestates.Count -eq 1) { '' } else { 'S' }))
        }
        [void]$lb.Items.Add(('{0}   [{1}]   {2}{3}' -f $g.DisplayName, $g.System, $when, $tag))
    }

    if ($script:saveList.Count -eq 0) {
        $script:saveNote.Text = 'Nothing has been backed up yet. Press "Back up saves now".'
    }
    elseif ($script:saveShowAll) {
        $script:saveNote.Text = ('{0} shown, everything' -f $script:saveList.Count)
    }
    else {
        $hidden = $script:saveGames.Count - $script:saveList.Count
        $script:saveNote.Text = ('{0} game saves, {1} arcade and system entries hidden' -f $script:saveList.Count, $hidden)
    }
    Render-SaveDetail
}

function Render-SaveDetail {
    $p = $script:saveDetail
    $p.Children.Clear()
    $g = $script:saveSelected

    if ($null -eq $g) {
        $t = New-Text 'Pick something on the left to see the versions you can go back to.' $ColDim 14
        $t.Margin = '0,10,0,0'
        [void]$p.Children.Add($t)
        return
    }

    [void]$p.Children.Add((New-SectionHeader $g.DisplayName))

    # The box art, if this game has any. Wrapped in its own try/catch: a
    # missing or damaged picture must never take the whole tab down with it,
    # and BitmapImage throws rather than returning nothing.
    if ($g.Image) {
        try {
            $imgPath = Join-Path $Root $g.Image
            if (Test-Path -LiteralPath $imgPath) {
                $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
                $bmp.BeginInit()
                $bmp.UriSource = New-Object System.Uri($imgPath)
                # OnLoad reads the picture now and lets the file go again.
                # Without it WPF holds the file open, and a drive with an open
                # file on it will not eject.
                $bmp.CacheOption = 'OnLoad'
                $bmp.EndInit()
                $im = New-Object System.Windows.Controls.Image
                $im.Source = $bmp
                $im.MaxHeight = 150
                $im.HorizontalAlignment = 'Left'
                $im.Margin = '0,4,0,10'
                [void]$p.Children.Add($im)
            }
        }
        catch { Log ("saves tab: could not show artwork for {0} - {1}" -f $g.DisplayName, $_.Exception.Message) }
    }

    [void]$p.Children.Add((New-LabelledRow 'System' ([string]$g.System)))
    if ($g.Name -and $g.Name -ne $g.GameId) {
        # "a name you typed" was wrong and confusing: eleven of these lines
        # were written into game-name-shortcuts.txt during the build, not by
        # Steven, so saves he had never touched claimed he had named them.
        # What is actually true is which FILE the name came from.
        $src = if ($g.NameSource -eq 'yours') { 'set by hand, in game-name-shortcuts.txt' } else { 'found in this setup' }
        [void]$p.Children.Add((New-LabelledRow 'Code' ('{0}   ({1})' -f $g.GameId, $src)))
    }
    if ($g.Files.Count -gt 0) {
        [void]$p.Children.Add((New-LabelledRow 'Made of' ('{0} file(s), {1}' -f $g.Files.Count, (Format-SaveSize $g.Bytes))))
    }
    if ($g.Changed -gt [datetime]::MinValue) {
        [void]$p.Children.Add((New-LabelledRow 'Last changed' $g.Changed.ToString('ddd  yyyy-MM-dd  HH:mm')))
    }

    foreach ($f in @($g.Files | Select-Object -First 12)) {
        $t = New-Text ('    ' + (Split-Path $f -Leaf)) $ColDim 12
        [void]$p.Children.Add($t)
    }
    if ($g.Files.Count -gt 12) {
        [void]$p.Children.Add((New-Text ('    ... and {0} more' -f ($g.Files.Count - 12)) $ColDim 12))
    }

    # An id with no friendly name yet. Naming it writes one line into
    # game-name-shortcuts.txt, which is where those names have always lived.
    if ($g.Category -ne 'system' -and -not $g.Name) {
        $nb = New-Object System.Windows.Controls.Button
        $nb.Content = 'Give this a name'; $nb.Padding = '12,5'; $nb.FontSize = 13
        $nb.Margin = '0,10,0,0'; $nb.HorizontalAlignment = 'Left'; $nb.Tag = $g.GameId
        $nb.Add_Click({ param($s, $e) Invoke-SaveNameGame ([string]$s.Tag) })
        [void]$p.Children.Add($nb)
        $hint = New-Text 'Nintendo names saves by code. A name here is kept for good.' $ColDim 12
        $hint.Margin = '0,4,0,0'
        [void]$p.Children.Add($hint)
    }

    if ($g.Category -eq 'arcade') {
        $w = New-Text 'Arcade board memory. Usually just high scores and machine settings.' $ColDim 13
        $w.Margin = '0,12,0,0'
        [void]$p.Children.Add($w)
    }
    if ($g.Category -eq 'system') {
        $w = New-Text 'Files the console keeps for itself, not one game. You almost never want these.' '#FFE5B83B' 13
        $w.Margin = '0,12,0,0'
        [void]$p.Children.Add($w)
    }

    # --- the restore points -------------------------------------------------
    #  The ORDINARY saves come first and the mid-game autosaves go underneath
    #  them, because the ordinary ones are what somebody is nearly always here
    #  for. Do not put the autosaves back on top.
    if ($g.Files.Count -eq 0) {
        $t = New-Text 'No ordinary save data for this game, only the autosaves below.' $ColDim 13
        $t.Margin = '0,14,0,0'
        [void]$p.Children.Add($t)
        Add-SavestateSection $p $g
        return
    }

    [void]$p.Children.Add((New-SectionHeader 'Go back to'))

    $points = @()
    try { $points = @(Get-SaveRestorePoints $script:saveVersionRoot $g.Files) }
    catch { Log ("saves tab: could not read history - {0}" -f $_.Exception.Message) }

    if ($points.Count -eq 0) {
        [void]$p.Children.Add((New-Text 'No backed up versions of this one yet.' $ColDim 13))
        Add-SavestateSection $p $g
        return
    }

    $shown = 0
    foreach ($pt in $points) {
        $shown++
        if ($shown -gt 40) {
            [void]$p.Children.Add((New-Text ('... and {0} older ones. Use Buttons\Browse My Saves.bat to see them all.' -f ($points.Count - 40)) $ColDim 12))
            break
        }
        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'; $row.Margin = '0,3'

        $b = New-Object System.Windows.Controls.Button
        $b.Content = 'Put back'; $b.Padding = '10,3'; $b.FontSize = 12; $b.Width = 80
        $b.Tag = [string]$pt.Stamp
        $b.Add_Click({ param($s, $e) Invoke-SaveRestore ([string]$s.Tag) })
        [void]$row.Children.Add($b)

        $label = '  {0}     {1} of the files changed here' -f $pt.When, $pt.Changed
        if ($shown -eq 1) { $label += '   (this is what you have now)' }
        $t = New-Text $label $ColText 13
        $t.Margin = '8,4,0,0'
        [void]$row.Children.Add($t)

        [void]$p.Children.Add($row)
    }

    Add-SavestateSection $p $g
}

# ---------------------------------------------------------------------------
#  The mid-game autosaves, drawn UNDERNEATH the ordinary saves
# ---------------------------------------------------------------------------
function Add-SavestateSection($p, $g) {
    if (-not $g.Savestates -or $g.Savestates.Count -eq 0) { return }

    [void]$p.Children.Add((New-SectionHeader 'Save states'))
    $w = New-Text 'Snapshots from the middle of a game. They wait here so none can load by accident. "Jump in here" starts the game right at that moment, one time.' $ColDim 12
    $w.TextWrapping = 'Wrap'; $w.Margin = '0,0,0,8'
    [void]$p.Children.Add($w)

    # One jump in waiting, for whichever game (2026-10-12): say so, with a way out.
    $js = $null
    if ($script:saveStatesOk) { try { $js = Get-SavestateJumpInState $Root } catch { $js = $null } }
    if ($null -ne $js -and $js.Ready) {
        $jr = New-Object System.Windows.Controls.StackPanel
        $jr.Orientation = 'Horizontal'; $jr.Margin = '0,0,0,8'
        $jt = New-Text $(if ($js.Name) { "Ready to jump in: $($js.Name). It waits until you play that game." } else { 'A jump in is ready. It waits until you play that game.' }) $ColAway 12
        $jt.VerticalAlignment = 'Center'; $jt.Margin = '0,0,10,0'
        [void]$jr.Children.Add($jt)
        $jb = New-Object System.Windows.Controls.Button
        $jb.Content = 'Cancel it'; $jb.Padding = '10,2'; $jb.FontSize = 12
        $jb.Add_Click({ Invoke-SavestateJumpInCancel })
        [void]$jr.Children.Add($jb)
        [void]$p.Children.Add($jr)
    }

    $shownS = 0
    foreach ($st in @($g.Savestates)) {
        $shownS++
        if ($shownS -gt 12) {
            [void]$p.Children.Add((New-Text ('... and {0} older ones.' -f ($g.Savestates.Count - 12)) $ColDim 12))
            break
        }
        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'; $row.Margin = '0,4'

        $can = $false
        if ($script:saveStatesOk) { try { $can = Test-SavestateJumpIn $st ([string]$g.System) } catch { $can = $false } }
        # Family-friendly on: no jumping into an M-rated game (2026-10-25).
        if ($can -and (Test-FamilyOn)) { try { if (Test-FfMature (Get-FfList $Ws) ([string]$g.DisplayName)) { $can = $false } } catch { } }
        if ($can) {
            $b = New-Object System.Windows.Controls.Button
            $b.Content = 'Jump in here'; $b.Padding = '10,3'; $b.FontSize = 12; $b.Width = 100
            $b.Margin = '0,10,10,0'
            # The identity, not an index: the list is rebuilt after every action.
            $b.Tag = '{0}|{1}|{2}' -f $st.When.ToString('yyyy-MM-dd_HHmmss'), $st.Slot, $st.Key
            $b.Add_Click({ param($s2, $e2) Invoke-SavestateJumpIn ([string]$s2.Tag) })
            [void]$row.Children.Add($b)
        }
        else {
            $sp = New-Object System.Windows.Controls.Border; $sp.Width = 110
            [void]$row.Children.Add($sp)
        }

        # The .png beside a savestate is a screenshot of that exact moment.
        if ($st.Thumb) {
            try {
                $bmp2 = New-Object System.Windows.Media.Imaging.BitmapImage
                $bmp2.BeginInit()
                $bmp2.UriSource = New-Object System.Uri($st.Thumb)
                $bmp2.CacheOption = 'OnLoad'      # do not hold the file open
                $bmp2.EndInit()
                $im2 = New-Object System.Windows.Controls.Image
                $im2.Source = $bmp2; $im2.MaxHeight = 46; $im2.Margin = '0,0,10,0'
                [void]$row.Children.Add($im2)
            }
            catch { Log ("saves tab: could not show a save state screenshot - {0}" -f $_.Exception.Message) }
        }

        $label = '{0}   ({1})' -f $st.When.ToString('ddd  yyyy-MM-dd  HH:mm'), (Format-SaveSize $st.Size)
        if (-not $can) { $label += '   - this console cannot start at a save state' }
        $t = New-Text $label $ColText 13
        $t.Margin = '0,12,0,0'
        [void]$row.Children.Add($t)
        [void]$p.Children.Add($row)
    }
}

# ---------------------------------------------------------------------------
#  Actions
# ---------------------------------------------------------------------------

function Invoke-SaveNameGame([string]$Code) {
    if (-not $Code) { return }

    # An empty text box is a cruel thing to show somebody who has no idea what
    # HAGE is. What IS known is the console, so the games on that console that
    # no save has been matched to yet are offered as a list first. Typing it
    # yourself is always still there, and the list is skipped entirely if it
    # comes back empty.
    $name   = ''
    $system = ''
    $g = $script:saveSelected
    if ($null -ne $g) { $system = [string]$g.System }

    $choices = @()
    if ($system -and (Get-Command Get-UnmatchedGameNames -ErrorAction SilentlyContinue)) {
        $used = @()
        foreach ($x in @($script:saveGames)) {
            if ([string]$x.System -eq $system -and $x.Name) { $used += [string]$x.Name }
        }
        try { $choices = @(Get-UnmatchedGameNames -Root $Root -System $system -UsedNames $used) }
        catch { Log ("saves tab: could not list unmatched games - {0}" -f $_.Exception.Message) }
    }

    if ($choices.Count -gt 0) {
        $pick = Show-ListPick 'Name this save' ("What game is {0}?`n`nThese are the {1} games in this setup that no save has been matched to yet." -f $Code, $system) $choices
        if ($pick -eq '')  { return }
        if ($pick -ne '?') { $name = $pick }
    }

    if ($name -eq '') {
        $name = Show-TextInput 'Name this save' ("What game is {0}?`n`nThis writes one line into game-name-shortcuts.txt and is used everywhere from now on." -f $Code) ''
    }
    if (-not $name) { return }
    if (Add-GameName $script:saveNamesPath $name $Code) {
        Log ("saves tab: named {0} as '{1}'" -f $Code, $name)
        $keepSystem = $script:saveSelected.System
        Initialize-Saves
        $script:saveSelected = @($script:saveGames | Where-Object { $_.GameId -eq $Code -and $_.System -eq $keepSystem })[0]
        Render-SaveConsoleList
        Render-SaveGames
    }
    else {
        [void](Show-Choice 'Setup Wizard' 'That name could not be saved. See wizard.log.' @('OK'))
    }
}

# "Jump in here" (2026-10-11). Puts the save state back exactly where
# RetroBat's own launch menu looks and holds it for one game; the menu then
# lists it next to "Launch game?". Picking it is what loads it, so nothing
# ever loads by itself. When that game closes, the copy goes away again.
function Invoke-SavestateJumpIn([string]$Ident) {
    $g = $script:saveSelected
    if ($null -eq $g -or -not $Ident -or -not $script:saveStatesOk) { return }
    if (Test-FamilyOn) {
        try { if (Test-FfMature (Get-FfList $Ws) ([string]$g.DisplayName)) { [void](Show-Choice $WizardName 'Family-friendly is on, and this game is rated M, so it cannot be started from here.' @('OK')); return } } catch { }
    }

    $st = $null
    foreach ($x in @($g.Savestates)) {
        if (('{0}|{1}|{2}' -f $x.When.ToString('yyyy-MM-dd_HHmmss'), $x.Slot, $x.Key) -eq $Ident) { $st = $x; break }
    }
    if ($null -eq $st) { return }

    $rg = $null
    try { $rg = Get-SsRunningGame } catch { $rg = $null }
    if ($null -ne $rg -and $rg.Running) {
        [void](Show-Choice 'Setup Wizard' "A game is running. Close it first, then try again." @('OK'))
        return
    }

    $msg = "JUMP IN HERE?`n`n{0}, {1}.`n`n" +
           "1. Start {0} in RetroBat.`n" +
           "2. In the menu that opens, pick this save (it is under ""Launch game?"").`n`n" +
           "It waits until you play {0}, even if you play other games first. " +
           "One time only: when you quit {0}, it leaves that menu by itself. " +
           "This copy stays here, so you can jump in again later."
    $msg = $msg -f $g.DisplayName, $st.When.ToString('ddd d MMM yyyy, h:mm tt')
    $answer = Show-Choice 'Jump in here' $msg @('Cancel', 'Get it ready')
    if ($answer -ne 'Get it ready') { Log 'saves tab: jump in cancelled'; return }

    $res = $null
    try { $res = Set-SavestateJumpIn -Root $Root -Savestate $st -System ([string]$g.System) -Display ([string]$g.DisplayName) }
    catch {
        Log ("saves tab: jump in threw - {0}" -f $_.Exception.Message)
        [void](Show-Choice 'Setup Wizard' ("That did not work:`n`n{0}" -f $_.Exception.Message) @('OK'))
        return
    }
    Log ("saves tab: jump in {0} {1} - ok={2} placed={3} {4}" -f $g.DisplayName, $st.When.ToString('yyyy-MM-dd HH:mm:ss'), $res.Ok, $res.Placed, $res.Message)
    if (-not $res.Ok) {
        [void](Show-Choice 'Setup Wizard' $res.Message @('OK'))
    }
    else {
        [void](Show-Choice 'Setup Wizard' ("Ready. Start {0} in RetroBat and pick the save in the menu." -f $g.DisplayName) @('OK'))
    }
    Render-SaveGames
}

# Takes back a "Jump in here" that has not been used (2026-10-12).
function Invoke-SavestateJumpInCancel {
    if (-not $script:saveStatesOk) { return }
    $rg = $null
    try { $rg = Get-SsRunningGame } catch { $rg = $null }
    if ($null -ne $rg -and $rg.Running) { [void](Show-Choice 'Setup Wizard' 'A game is running. Close it first, then try again.' @('OK')); return }
    try { [void](Clear-SavestateJumpIn $Root); Log 'saves tab: jump in cancelled' }
    catch { Log ("saves tab: jump in cancel threw - {0}" -f $_.Exception.Message) }
    Render-SaveGames
}

# How much the backups keep (2026-10-11, Steven: friends with smaller drives).
# Writes Backups\Saves\storage.ini through SaveStates.ps1. Default: everything.
function Invoke-SaveStorage {
    if (-not $script:saveStatesOk) { return }
    $cur = Get-SsStorage $Root
    $vNow = $(if ($cur.Versions -gt 0) { "the newest $($cur.Versions)" } else { 'all of them' })
    $sNow = $(if ($cur.States -gt 0) { "the newest $($cur.States) per game" } else { 'all of them' })
    $v = Show-Choice 'Storage' ("BACKED-UP VERSIONS OF EACH SAVE`n`nEvery time a save changes, the old one is kept. Keeping: {0}.`n`nKeeping fewer saves space. The older ones are deleted for good." -f $vNow) @('Keep all', 'Newest 50', 'Newest 10', 'Cancel')
    if ($v -eq 'Cancel' -or -not $v) { return }
    $s2 = Show-Choice 'Storage' ("SAVE STATES`n`nThe snapshots on this tab (auto-save timer and in-game). Keeping: {0}.`n`nKeeping fewer saves space. The older ones are deleted for good." -f $sNow) @('Keep all', 'Newest 20 per game', 'Newest 5 per game', 'Cancel')
    if ($s2 -eq 'Cancel' -or -not $s2) { return }
    $vn = @{ 'Keep all' = 0; 'Newest 50' = 50; 'Newest 10' = 10 }[$v]
    $sn = @{ 'Keep all' = 0; 'Newest 20 per game' = 20; 'Newest 5 per game' = 5 }[$s2]
    try {
        Set-SsStorage $Root $vn $sn
        Log ("saves tab: storage set, versions={0} states={1}" -f $vn, $sn)
        $script:saveNote.Text = 'Storage setting saved. It applies after the next game.'
    }
    catch { [void](Show-Choice 'Setup Wizard' ("Could not save that:`n`n{0}" -f $_.Exception.Message) @('OK')) }
}

function Invoke-SaveBackupNow {
    $script:saveNote.Text = 'Backing up...'
    $script:win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Render)
    $code = Invoke-Step 'Backup-RetroBatSaves.ps1' 'back up saves' @{ Quiet = $true }
    Initialize-Saves
    Render-SaveConsoleList
    Render-SaveGames
    if ($code -ne 0) { $script:saveNote.Text = 'The backup reported a problem - see wizard.log.' }
    else             { $script:saveNote.Text = 'Backed up.' }
}

function Invoke-SaveRestore([string]$Stamp) {
    $g = $script:saveSelected
    if ($null -eq $g -or -not $Stamp) { return }

    # A running game writes its own save on exit, straight over anything put
    # back now. Same reason settings changes refuse while RetroBat is open.
    if (Test-GameRunning) {
        [void](Show-Choice 'Setup Wizard' `
            "A game is running.`n`nClose it first: it will write its own save over anything put back now." `
            @('OK'))
        return
    }

    $snap = @()
    try { $snap = @(Resolve-SaveSnapshot $script:saveVersionRoot $g.Files $Stamp) }
    catch { Log ("saves tab: could not work out the snapshot - {0}" -f $_.Exception.Message); return }
    if ($snap.Count -eq 0) { return }

    $when = Format-SaveStamp $Stamp

    $lines = @()
    foreach ($s in @($snap | Select-Object -First 10)) {
        if ($s.Missing) { $lines += ('   leave alone   {0}   (did not exist yet)' -f (Split-Path $s.Rel -Leaf)) }
        else            { $lines += ('   put back      {0}   from {1}' -f (Split-Path $s.Rel -Leaf), $s.When) }
    }
    if ($snap.Count -gt 10) { $lines += ('   ... and {0} more' -f ($snap.Count - 10)) }

    $msg = "Put {0} back to how it was on {1}?`n`n{2}`n`nWhat is there now is kept first, so this can be undone by putting the newest version back again." -f `
           $g.DisplayName, $when, ($lines -join "`n")

    $answer = Show-Choice 'Put a save back' $msg @('Cancel', 'Put it back')
    if ($answer -ne 'Put it back') { Log 'saves tab: restore cancelled'; return }

    $res = $null
    try { $res = Restore-SaveSnapshot -SavesRoot (Join-Path $Root 'saves') -VersionRoot $script:saveVersionRoot -Snapshot $snap }
    catch {
        Log ("saves tab: restore threw - {0}" -f $_.Exception.Message)
        [void](Show-Choice 'Setup Wizard' ("The restore hit an error:`n`n{0}`n`nSee wizard.log." -f $_.Exception.Message) @('OK'))
        return
    }

    Log ("saves tab: restored {0}, skipped {1}, failed {2}" -f $res.Restored, $res.Skipped, $res.Failed)
    foreach ($m in @($res.Messages)) { Log ('   ' + $m) }

    if ($res.Failed -gt 0) {
        [void](Show-Choice 'Setup Wizard' ("{0} put back, {1} left alone, {2} FAILED.`n`nSee wizard.log for which ones." -f $res.Restored, $res.Skipped, $res.Failed) @('OK'))
    }
    else {
        [void](Show-Choice 'Setup Wizard' ("Done. {0} put back, {1} left alone." -f $res.Restored, $res.Skipped) @('OK'))
    }

    # The restored files now look changed to the backup, which is correct: the
    # next run records them. Re-read so the dates on screen are honest.
    $keepId = $g.GameId; $keepSys = $g.System
    Initialize-Saves
    $script:saveSelected = @($script:saveGames | Where-Object { $_.GameId -eq $keepId -and $_.System -eq $keepSys })[0]
    Render-SaveConsoleList
    Render-SaveGames
}

# --- go ---------------------------------------------------------------------
Log ("started ({0} mode)" -f $(if ($Setup) { 'Setup' } elseif ($Play) { 'Play' } else { 'window' }))

# ===========================================================================
#  WHAT EACH WAY IN IS ALLOWED TO WRITE  (changed 2026-09-18)
# ===========================================================================
#  This used to rebuild the drive's two icon shortcuts AND this computer's
#  Start Menu buttons on every single launch, including every press of PLAY.
#  It was well meant - a .lnk stores an absolute path, so the one written last
#  week points at the wrong place once the drive comes back as a different
#  letter, and rewriting it is the whole repair.
#
#  It was still wrong. PLAY is the everyday button, pressed by anybody, and
#  the everyday button should look at the drive and nothing else. Nobody wants
#  icons appearing on a computer because they pressed Play.
#
#  So now:
#      PLAY.bat              writes NOTHING. Checks, and launches.
#      the wizard window     puts the SETUP button back if it has gone
#                            missing, and nothing else
#      SETUP RETROBAT.bat    rebuilds all of it, because that is what it is
#      Help tab              the same, on purpose, one button
#
#  The repair did not disappear, it moved to the button whose job it is. A
#  broken icon is one press of SETUP RETROBAT away from working, and that
#  button is a real file sitting at the top of the drive where it can always
#  be found.
# ---------------------------------------------------------------------------
if ($script:shortcutsOk -and -not $Play) {
    # Only ever ADDS a missing file. Never overwrites, never deletes. See
    # Update-RootFiles in scripts\Shortcuts.ps1.
    [void](Update-RootFiles -Root $Root -Logger { param($m) Log $m })
}

if     ($EditKeys -ne '') { Show-KeyLayoutFor $EditKeys }
elseif ($Setup) { Start-SetupFlow }
elseif ($Play)  { Start-PlayFlow }
else            { Show-MainWindow $null $(if ($Tab -match '^[a-z]{2,12}$') { $Tab } else { 'play' }) }
# Belt and braces: whatever path was taken, the splash is gone by now.
Close-Splash
Log 'done'

}
catch {
    try { Close-Splash } catch { }
    Log ("FATAL: {0}" -f $_.Exception.Message)
    Log ($_.ScriptStackTrace)
    $crashMsg = $_.Exception.Message
    $crashStack = [string]$_.ScriptStackTrace
    # The wizard's own box (a controller can answer it), and Windows' plain
    # message box only if even that fails - this is the crash path, after all.
    function Ask-Crash([string]$Text, [string[]]$Buttons, [string]$Icon) {
        try { $a = Show-Choice 'Setup Wizard' $Text $Buttons; if ($a -ne '') { return $a } } catch { }
        $kind = $(if ($Buttons.Count -gt 1) { 'YesNo' } else { 'OK' })
        $r = [string][System.Windows.MessageBox]::Show($Text, 'Setup Wizard', $kind, $Icon)
        if ($Buttons.Count -gt 1) { if ($r -eq 'Yes') { return $Buttons[0] } else { return $Buttons[1] } }
        return $Buttons[0]
    }
    try {
        if ($script:bugOk) {
            # The one place a report is offered without being asked for: the
            # wizard itself just fell over. Still a question, never automatic.
            $ans = Ask-Crash "The Setup Wizard hit an error:`n`n$crashMsg`n`nSend a bug report so it can be fixed? It holds the error and the wizard's recent logs, with your Windows name taken out." @('Send a report', 'No thanks') 'Error'
            if ($ans -eq 'Send a report') {
                $body = New-BugReport $Ws 'The wizard crashed (sent from the crash message).' $true ($crashMsg + "`n" + $crashStack)
                $r = Send-BugReport $Ws (Get-BugTitle '' $crashMsg) $body
                Log ("crash report: {0}" -f $r.Message)
                [void](Ask-Crash $r.Message @('OK') 'Information')
            }
            $again = Ask-Crash 'Open the wizard again?' @('Open it again', 'Close') 'Question'
            if ($again -eq 'Open it again') {
                Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\wscript.exe') -ArgumentList @('//nologo', ('"' + (Join-Path $WizardDir 'Launch-Wizard.vbs') + '"'))
            }
        }
        else {
            [void](Ask-Crash "The Setup Wizard hit an error:`n`n$crashMsg`n`nDetails: _Wizard\Cache\logs\wizard.log" @('OK') 'Error')
        }
    } catch { }
    exit 1
}
