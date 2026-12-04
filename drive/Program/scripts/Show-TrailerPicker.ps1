<#
    Show-TrailerPicker.ps1 - pick which Steam trailer each game shows.
    ---------------------------------------------------------------------------
    Steven, 2026-11-25: "the steam scraper keeps giving me the first video of
    the steam store page, not the official trailer ... I'm happy to choose
    between them if it will show me snippets of each, or let me say this one
    needs to be rescraped."

    Run it from:  Buttons\Pick Steam Trailers.bat

    WHAT YOU SEE. Every Steam game that has a tile (the Steam shelf, the
    Jackbox shelf, the Steam games on the Windows shelf) down the left. Pick
    one and its trailer on the shelf now starts playing. Underneath are all of
    the videos on its Steam store page, in the page's own order. Click one and
    a short preview of it plays (made on the spot, about ten seconds).
    "Use this trailer" downloads it in full and puts it on the shelf.
    "Fetch pictures again" redoes that one game's pictures and trailer.

    A trailer picked here is remembered (_Wizard\Settings\steam\
    steam-trailers.txt), so Get Steam Artwork keeps it from then on. Games
    nobody picked for get the LAST video on the store page, which is usually
    the real trailer.

    Nothing is deleted. The trailer that gets replaced is moved to
    _Wizard\Backups\Archive\steam-trailers\. RetroBat must be closed to save
    (it rewrites its game lists when it closes); previews work either way.

    Mouse only, on purpose: it is a once-in-a-while setup window.
    The -Worker modes are this same script run hidden for the slow parts,
    so the window never freezes. Log: _Wizard\Cache\logs\steam-trailers.log
    ASCII ONLY, Windows PowerShell 5.1.
#>
[CmdletBinding()]
param(
    [string]$Worker = '',
    [string]$AppId = '',
    [string]$Movie = '',
    [string]$Tile = '',
    [string]$System = 'steam',
    [string]$Result = ''
)
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'

$Ws   = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent      # _Wizard
$Root = Split-Path $Ws -Parent                                       # RetroBat
$LogFile = Join-Path $Ws 'Cache\logs\steam-trailers.log'
$Ffmpeg  = Join-Path $Ws 'Apps\tools\ffmpeg.exe'
$PrevDir = Join-Path $Ws 'Cache\trailers'
function Write-TpLog([string]$m) {
    try { [System.IO.File]::AppendAllText($LogFile, ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m + "`r`n")) } catch { }
}
foreach ($lib in @('SteamEngine.ps1', 'SteamArtwork.ps1')) { . (Join-Path $PSScriptRoot $lib) }

function Test-RetroBatOpen { return ($null -ne (Get-Process -Name 'emulationstation', 'RetroBat', 'BatGui' -ErrorAction SilentlyContinue)) }

# ===========================================================================
#  THE HIDDEN WORKERS (run by the window as separate hidden processes)
# ===========================================================================
if ($Worker -ne '') {
    $msg = ''
    try {
        $romsDir = Join-Path $Root ('roms\' + $System)
        if ($Worker -eq 'trailer') {
            $info = Get-SaStoreInfo -AppId $AppId -PreferMovie $Movie
            $m = @($info.Movies | Where-Object { $_.Id -eq $Movie }) | Select-Object -First 1
            if ($null -eq $m) { throw 'Steam did not list that video any more.' }
            $tmp = Join-Path $PrevDir ($AppId + '-' + $Movie + '-full.mp4')
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
            $ok = $false
            if ($m.Mp4 -ne '') {
                foreach ($u in @($m.Mp4, ($m.Mp4 -replace '^http://', 'https://')) | Select-Object -Unique) {
                    if (Get-SaDownload -Url $u -DestPath $tmp) { $ok = $true; break }
                }
            }
            if (-not $ok -and $m.Stream -ne '') { $ok = Get-SaStreamVideo -Ffmpeg $Ffmpeg -Url $m.Stream -DestPath $tmp }
            if (-not $ok) { throw 'The video would not download. Try again in a minute, or pick another one.' }
            $dest = Join-Path $romsDir ('videos\' + $Tile + '-video.mp4')
            $vdir = Split-Path $dest -Parent
            if (-not (Test-Path -LiteralPath $vdir)) { New-Item -ItemType Directory -Path $vdir -Force | Out-Null }
            if (Test-Path -LiteralPath $dest) {
                $arch = Join-Path $Ws 'Backups\Archive\steam-trailers'
                if (-not (Test-Path -LiteralPath $arch)) { New-Item -ItemType Directory -Path $arch -Force | Out-Null }
                Move-Item -LiteralPath $dest -Destination (Join-Path $arch ($Tile + '-video_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '.mp4')) -Force
            }
            Move-Item -LiteralPath $tmp -Destination $dest -Force
            [void](Set-SaTrailerPick -Root $Root -AppId $AppId -MovieId $Movie -Note ($Tile + ' - ' + $m.Name))
            if (-not (Test-RetroBatOpen)) {
                $r = [pscustomobject]@{ Name = $Tile; Got = @('video'); Skipped = @(); Failed = @(); Notes = @(); Info = $null; System = $System }
                [void](Update-SaGameList -Root $Root -Results @($r) -System $System)
            }
            $msg = 'OK|Saved "' + $m.Name + '" as the trailer for ' + $Tile + '.'
        }
        elseif ($Worker -eq 'refetch') {
            if (Test-RetroBatOpen) { throw 'Close RetroBat first.' }
            $r = Get-SaGameArtwork -Root $Root -SteamRoot (Get-SteamRootOnComputer -Root $Root) -AppId $AppId -TileName $Tile -Force -System $System
            [void](Update-SaGameList -Root $Root -Results @($r) -System $System)
            $msg = 'OK|Fetched again: ' + ((@($r.Got) + @()) -join ', ')
            if (@($r.Failed).Count -gt 0) { $msg += ' (missed: ' + (@($r.Failed) -join ', ') + ')' }
        }
    }
    catch { $msg = 'FAIL|' + $_.Exception.Message }
    Write-TpLog ($Worker + ' ' + $AppId + ' ' + $Movie + ': ' + $msg)
    if ($Result -ne '') { try { [System.IO.File]::WriteAllText($Result, $msg) } catch { } }
    exit 0
}

# ===========================================================================
#  THE WINDOW
# ===========================================================================
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
if (-not (Test-Path -LiteralPath $PrevDir)) { New-Item -ItemType Directory -Path $PrevDir -Force | Out-Null }

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Pick Steam Trailers" Width="1180" Height="760" WindowStartupLocation="CenterScreen"
        Background="#15171E" Foreground="#E8E9EE" FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#2A2E3D"/>
      <Setter Property="Foreground" Value="#F2F2F5"/>
      <Setter Property="BorderBrush" Value="#3A3F52"/>
      <Setter Property="Padding" Value="16,8"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#E5B83B"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="18">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="300"/>
      <ColumnDefinition Width="18"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>
    <DockPanel Grid.Column="0">
      <TextBlock DockPanel.Dock="Top" Text="Games" FontSize="20" FontWeight="SemiBold" Margin="2,0,0,10"/>
      <ListBox x:Name="Games" Background="#1C1F29" BorderBrush="#2C3040" Foreground="#E8E9EE" FontSize="14" Padding="4"/>
    </DockPanel>
    <Grid Grid.Column="2">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="190"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <TextBlock x:Name="Title" Grid.Row="0" Text="Pick a game on the left" FontSize="20" FontWeight="SemiBold" Margin="0,0,0,10"/>
      <Border Grid.Row="1" Background="Black" CornerRadius="12" ClipToBounds="True">
        <Grid>
          <MediaElement x:Name="Player" LoadedBehavior="Manual" UnloadedBehavior="Stop" Stretch="Uniform" Volume="0.4"/>
          <TextBlock x:Name="Caption" Text="" Foreground="#C9CBD6" FontSize="14" Margin="12" VerticalAlignment="Top" HorizontalAlignment="Left" Background="#99000000" Padding="8,4"/>
        </Grid>
      </Border>
      <TextBlock Grid.Row="2" Text="Videos on its Steam page (click one for a preview)" Foreground="#9A9DAD" FontSize="13" Margin="2,12,0,6"/>
      <ScrollViewer Grid.Row="3" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled">
        <StackPanel x:Name="Cards" Orientation="Horizontal"/>
      </ScrollViewer>
      <DockPanel Grid.Row="4" Margin="0,12,0,0" LastChildFill="True">
        <Button x:Name="UseBtn" DockPanel.Dock="Right" Content="Use this trailer" Background="#7A5E12" IsEnabled="False" Margin="10,0,0,0"/>
        <Button x:Name="RefetchBtn" DockPanel.Dock="Right" Content="Fetch pictures again" IsEnabled="False"/>
        <TextBlock x:Name="Status" Text="" Foreground="#C9CBD6" FontSize="13" VerticalAlignment="Center" TextWrapping="Wrap"/>
      </DockPanel>
    </Grid>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in @('Games', 'Title', 'Player', 'Caption', 'Cards', 'UseBtn', 'RefetchBtn', 'Status')) { $ui[$n] = $win.FindName($n) }

$script:Cur = $null        # the chosen game (target)
$script:Info = $null       # its store answer
$script:Sel = $null        # the chosen movie
$script:Job = $null        # a running hidden process: @{ P; Kind; Out; Then }


function Set-Status([string]$t) { $ui.Status.Text = $t }
function Pump { $win.Dispatcher.Invoke([action]{ }, [System.Windows.Threading.DispatcherPriority]::Background) }
$bc = New-Object System.Windows.Media.BrushConverter
function Get-Brush([string]$hex) { return $bc.ConvertFromString($hex) }
$gold = Get-Brush '#E5B83B'
$edge = Get-Brush '#2C3040'

function Play-File([string]$path, [string]$caption) {
    try {
        $ui.Player.Stop()
        $ui.Player.Source = New-Object System.Uri($path)
        $ui.Player.Play()
        $ui.Caption.Text = $caption
    } catch { $ui.Caption.Text = 'Could not play that one.' }
}
$ui.Player.Add_MediaEnded({ $ui.Player.Position = [TimeSpan]::Zero; $ui.Player.Play() })

# --- the game list --------------------------------------------------------
$targets = @(Get-SteamArtworkTargets -Root $Root | Sort-Object { $_.Game.Name })
foreach ($t in $targets) {
    $tile = ConvertTo-SafeShortcutName -Name $t.Game.Name
    $has = Test-Path -LiteralPath (Join-Path $Root ('roms\' + $t.System + '\videos\' + $tile + '-video.mp4'))
    $label = $t.Game.Name
    if ($t.System -ne 'steam') { $label += '   (' + $t.System + ')' }
    if (-not $has) { $label += '   - no trailer yet' }
    $item = New-Object System.Windows.Controls.ListBoxItem
    $item.Content = $label; $item.Tag = $t; $item.Padding = (New-Object System.Windows.Thickness(8, 6, 8, 6))
    [void]$ui.Games.Items.Add($item)
}
if ($targets.Count -eq 0) { Set-Status 'No Steam games have tiles on this computer. Connect Steam first.' }

function Start-Job2([string]$kind, [string[]]$extra, [scriptblock]$then) {
    $out = Join-Path $PrevDir ('job-' + [guid]::NewGuid().ToString('N') + '.txt')
    $args2 = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $PSCommandPath + '"'), '-Worker', $kind, '-Result', ('"' + $out + '"')) + $extra
    $p = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList ($args2 -join ' ') -WindowStyle Hidden -PassThru
    $script:Job = @{ P = $p; Out = $out; Then = $then }
    $ui.UseBtn.IsEnabled = $false; $ui.RefetchBtn.IsEnabled = $false
}

# A small preview: about ten seconds from a little way in, made with the
# drive's own ffmpeg, kept in Cache\trailers so a second click is instant.
function Start-Preview($m) {
    $file = Join-Path $PrevDir ($script:Cur.Game.AppId + '-' + $m.Id + '.mp4')
    if (Test-Path -LiteralPath $file) { Play-File $file ('Preview: ' + $m.Name); Set-Status ''; return }
    $src = $m.Mp4; if ($src -eq '') { $src = $m.Stream }
    if ($src -eq '' -or -not (Test-Path -LiteralPath $Ffmpeg)) { Set-Status 'No preview for this one, but it can still be used.'; return }
    Set-Status ('Making a preview of "' + $m.Name + '"...')
    $a = '-y -loglevel error -ss 6 -t 10 -i "' + $src + '" -map 0:v:0 -map 0:a:0? -vf scale=640:-2 -c:v libx264 -preset veryfast -crf 27 -c:a aac -b:a 96k -movflags +faststart "' + $file + '"'
    $p = Start-Process -FilePath $Ffmpeg -ArgumentList $a -WindowStyle Hidden -PassThru
    $script:Job = @{ P = $p; Out = ''; File = $file; Name = $m.Name; Then = $null }
}

function Show-Cards {
    $ui.Cards.Children.Clear()
    $pick = Get-SaTrailerPick -Root $Root -AppId $script:Cur.Game.AppId
    $movies = @($script:Info.Movies)
    for ($i = 0; $i -lt $movies.Count; $i++) {
        $m = $movies[$i]
        $tag = ''
        if ($pick -eq $m.Id) { $tag = 'your pick' } elseif ($pick -eq '' -and $i -eq $movies.Count - 1) { $tag = 'automatic pick' }
        $card = New-Object System.Windows.Controls.Border
        $card.Width = 230; $card.Margin = (New-Object System.Windows.Thickness(0, 0, 12, 0))
        $card.CornerRadius = (New-Object System.Windows.CornerRadius(10)); $card.Background = (Get-Brush '#1C1F29')
        $card.BorderThickness = (New-Object System.Windows.Thickness(2)); $card.BorderBrush = $edge
        $card.Cursor = [System.Windows.Input.Cursors]::Hand; $card.Tag = $m
        $sp = New-Object System.Windows.Controls.StackPanel
        $img = New-Object System.Windows.Controls.Image
        $img.Height = 120; $img.Stretch = [System.Windows.Media.Stretch]::UniformToFill; $img.Margin = (New-Object System.Windows.Thickness(6, 6, 6, 4))
        try { if ($m.Thumb -ne '') { $img.Source = New-Object System.Windows.Media.Imaging.BitmapImage((New-Object System.Uri($m.Thumb))) } } catch { }
        [void]$sp.Children.Add($img)
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = ('#' + ($i + 1) + '  ' + $m.Name); $tb.TextWrapping = [System.Windows.TextWrapping]::Wrap; $tb.Margin = (New-Object System.Windows.Thickness(10, 0, 10, 2)); $tb.FontSize = 13
        [void]$sp.Children.Add($tb)
        if ($tag -ne '') {
            $tt = New-Object System.Windows.Controls.TextBlock
            $tt.Text = $tag; $tt.Foreground = $gold; $tt.Margin = (New-Object System.Windows.Thickness(10, 0, 10, 8)); $tt.FontSize = 12
            [void]$sp.Children.Add($tt)
        }
        $card.Child = $sp
        $card.Add_MouseLeftButtonUp({
            param($s, $e)
            if ($null -ne $script:Job) { return }
            foreach ($c in $ui.Cards.Children) { $c.BorderBrush = $edge }
            $s.BorderBrush = $gold
            $script:Sel = $s.Tag
            $ui.UseBtn.IsEnabled = $true
            Start-Preview $s.Tag
        })
        [void]$ui.Cards.Children.Add($card)
    }
    if ($movies.Count -eq 0) { Set-Status 'Steam lists no videos for this game.' }
}

$ui.Games.Add_SelectionChanged({
    $it = $ui.Games.SelectedItem
    if ($null -eq $it -or $null -ne $script:Job) { return }
    $script:Cur = $it.Tag; $script:Sel = $null; $script:Info = $null
    $ui.UseBtn.IsEnabled = $false
    $ui.Cards.Children.Clear()
    $ui.Title.Text = $script:Cur.Game.Name
    $tile = ConvertTo-SafeShortcutName -Name $script:Cur.Game.Name
    $now = Join-Path $Root ('roms\' + $script:Cur.System + '\videos\' + $tile + '-video.mp4')
    if (Test-Path -LiteralPath $now) { Play-File $now 'On the shelf now' } else { $ui.Player.Stop(); $ui.Player.Source = $null; $ui.Caption.Text = 'No trailer on the shelf yet' }
    Set-Status 'Asking Steam for its videos...'
    Pump
    try { $script:Info = Get-SaStoreInfo -AppId ([string]$script:Cur.Game.AppId) } catch { }
    if ($null -eq $script:Info) { Set-Status 'Steam did not answer. Check the internet and pick the game again.'; return }
    Set-Status ''
    $ui.RefetchBtn.IsEnabled = $true
    Show-Cards
})

$ui.UseBtn.Add_Click({
    if ($null -eq $script:Cur -or $null -eq $script:Sel) { return }
    if (Test-RetroBatOpen) { Set-Status 'Close RetroBat first: it rewrites its game lists when it closes.'; return }
    $tile = ConvertTo-SafeShortcutName -Name $script:Cur.Game.Name
    $ui.Player.Stop(); $ui.Player.Source = $null
    Set-Status ('Downloading "' + $script:Sel.Name + '" in full. Bigger trailers take a minute...')
    Start-Job2 'trailer' @('-AppId', $script:Cur.Game.AppId, '-Movie', $script:Sel.Id, '-Tile', ('"' + $tile + '"'), '-System', $script:Cur.System) {
        param($text)
        Set-Status ($text -replace '^(OK|FAIL)\|', '')
        $tile2 = ConvertTo-SafeShortcutName -Name $script:Cur.Game.Name
        $now = Join-Path $Root ('roms\' + $script:Cur.System + '\videos\' + $tile2 + '-video.mp4')
        if ($text.StartsWith('OK') -and (Test-Path -LiteralPath $now)) { Play-File $now 'On the shelf now'; Show-Cards }
    }
})

$ui.RefetchBtn.Add_Click({
    if ($null -eq $script:Cur) { return }
    if (Test-RetroBatOpen) { Set-Status 'Close RetroBat first: it rewrites its game lists when it closes.'; return }
    $tile = ConvertTo-SafeShortcutName -Name $script:Cur.Game.Name
    $ui.Player.Stop(); $ui.Player.Source = $null
    Set-Status ('Fetching pictures and trailer again for ' + $script:Cur.Game.Name + '...')
    Start-Job2 'refetch' @('-AppId', $script:Cur.Game.AppId, '-Tile', ('"' + $tile + '"'), '-System', $script:Cur.System) {
        param($text)
        Set-Status ($text -replace '^(OK|FAIL)\|', '')
        $tile2 = ConvertTo-SafeShortcutName -Name $script:Cur.Game.Name
        $now = Join-Path $Root ('roms\' + $script:Cur.System + '\videos\' + $tile2 + '-video.mp4')
        if (Test-Path -LiteralPath $now) { Play-File $now 'On the shelf now' }
    }
})

# One timer watches whatever is running in the background.
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
    if ($null -eq $script:Job) { return }
    if (-not $script:Job.P.HasExited) { return }
    $j = $script:Job; $script:Job = $null
    $text = ''
    if ($j.Out -ne '' -and (Test-Path -LiteralPath $j.Out)) { $text = [System.IO.File]::ReadAllText($j.Out); Remove-Item -LiteralPath $j.Out -Force -ErrorAction SilentlyContinue }
    if ($null -eq $j.Then) {
        # a preview finished
        if (Test-Path -LiteralPath $j.File) { Play-File $j.File ('Preview: ' + $j.Name); Set-Status '' }
        else { Set-Status 'That preview did not work. You can still use the video.' }
    }
    else { try { & $j.Then $text } catch { } }
    if ($null -ne $script:Cur) { $ui.RefetchBtn.IsEnabled = $true }
    if ($null -ne $script:Sel) { $ui.UseBtn.IsEnabled = $true }
})
$timer.Start()

if (Test-RetroBatOpen) { Set-Status 'RetroBat is open: previews work, but close it before saving a trailer.' }
[void]$win.ShowDialog()
$timer.Stop()
try { $ui.Player.Close() } catch { }
