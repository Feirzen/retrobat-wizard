<#
    Show-FamilyManager.ps1 - see and choose what family-friendly hides, with the games' pictures.
    ---------------------------------------------------------------------------
    Steven, 2026-11-28: "make it show me a list, and include the game's icons ...
    marking ones I've marked specifically, OR ones you recommended hiding that
    aren't currently hidden ... allow me to add games multiple at a time, and
    maybe allow me to open per system."

    LEFT: views (Hidden, Suggested, Let through, Needs a look) and every console.
    RIGHT: the games as picture cards. Click cards to select several, then
    "Hide selected" or "Let selected through". Each card says why:
        M-rated list   the list that ships with the wizard (defaults\mature-games.txt)
        Your list      Settings\family-hide.txt
        Suggested      Settings\family-suggest.txt (Claude's suggestions; never hides by itself)
        Let through    a "!" line in family-hide.txt
    With RetroBat closed the change happens at once; otherwise at the next PLAY.

    Opened from the wizard (Features > Family-friendly > "See and choose games")
    or Buttons\Family Filter.bat. Runs as its own window, so a problem here never
    touches the wizard. Log: _Wizard\Cache\logs\family-manager.log
    ASCII ONLY, Windows PowerShell 5.1.
#>
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
$Ws   = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent      # _Wizard
$Root = Split-Path $Ws -Parent                                       # RetroBat
$LogFile = Join-Path $Ws 'Cache\logs\family-manager.log'
function Write-FmLog([string]$m) { try { Add-Content -LiteralPath $LogFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m) } catch { } }
. (Join-Path $PSScriptRoot 'FamilyFilter.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$OwnFile = Join-Path $Ws 'Settings\family-hide.txt'
$SugFile = Join-Path $Ws 'Settings\family-suggest.txt'
$Utf8 = New-Object System.Text.UTF8Encoding($false)

# one list file -> @{ Exact; Prefix; Allow }, the same rules FamilyFilter uses
function Get-FmKeys([string]$Path) {
    $r = @{ Exact = @{}; Prefix = @(); Allow = @{} }
    if (-not (Test-Path -LiteralPath $Path)) { return $r }
    foreach ($raw in [System.IO.File]::ReadAllLines($Path)) {
        $t = $raw.Trim()
        if ($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')) { continue }
        if ($t.StartsWith('!')) { $k = ConvertTo-FfKey $t.Substring(1); if ($k -ne '') { $r.Allow[$k] = $true }; continue }
        if ($t.EndsWith('*')) { $k = ConvertTo-FfKey $t.TrimEnd('*'); if ($k -ne '') { $r.Prefix += $k }; continue }
        $k = ConvertTo-FfKey $t
        if ($k -ne '') { $r.Exact[$k] = $true }
    }
    return $r
}
function Test-FmHit($L, [string[]]$Keys) {
    foreach ($k in $Keys) {
        if ($k -eq '') { continue }
        if ($L.Exact.ContainsKey($k)) { return $true }
        foreach ($p in $L.Prefix) { if ($k -eq $p -or $k.StartsWith($p + ' ')) { return $true } }
    }
    return $false
}
function Test-FmAllow($L, [string[]]$Keys) { foreach ($k in $Keys) { if ($k -ne '' -and $L.Allow.ContainsKey($k)) { return $true } }; return $false }

$rxGame = New-Object System.Text.RegularExpressions.Regex('<game\b[^>]*>.*?</game>', 'Singleline')
function Get-Tag([string]$g, [string]$tag) {
    $m = [regex]::Match($g, '<' + $tag + '>(.*?)</' + $tag + '>', 'Singleline')
    if ($m.Success) { return [System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value).Trim() }
    return ''
}

# every game on the setup, with why family-friendly does (or would) hide it
function Get-FmGames {
    $ship = Get-FmKeys (Join-Path $Ws 'Program\defaults\mature-games.txt')
    $own = Get-FmKeys $OwnFile
    $sug = Get-FmKeys $SugFile
    $out = New-Object System.Collections.Generic.List[object]
    $roms = Join-Path $Root 'roms'
    foreach ($dir in @(Get-ChildItem -LiteralPath $roms -Directory -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $gl = Join-Path $dir.FullName 'gamelist.xml'
        if (-not (Test-Path -LiteralPath $gl)) { continue }
        $text = ''
        try { $text = [System.IO.File]::ReadAllText($gl, $Utf8) } catch { continue }
        foreach ($m in $rxGame.Matches($text)) {
            $g = $m.Value
            $path = Get-Tag $g 'path'; if ($path -eq '') { continue }
            $name = Get-Tag $g 'name'
            if ($name -eq '') { $name = [System.IO.Path]::GetFileNameWithoutExtension($path.Replace('/', '\')) }
            $keys = @((ConvertTo-FfKey $name), (ConvertTo-FfKey ([System.IO.Path]::GetFileName($path.Replace('/', '\')))))
            $pic = ''
            foreach ($t in @('thumbnail', 'image', 'marquee')) {
                $v = Get-Tag $g $t
                if ($v -ne '') {
                    $full = [System.IO.Path]::GetFullPath((Join-Path $dir.FullName ($v.Replace('/', '\'))))
                    if (Test-Path -LiteralPath $full) { $pic = $full; break }
                }
            }
            $allow = Test-FmAllow $own $keys
            $why = ''
            if ($allow) { $why = 'Let through' }
            elseif (Test-FmHit $own $keys) { $why = 'Your list' }
            elseif (Test-FmHit $ship $keys) { $why = 'M-rated list' }
            elseif (Test-FmHit $sug $keys) { $why = 'Suggested' }
            $out.Add([pscustomobject]@{
                Id = $dir.Name + '|' + $path; Console = $dir.Name; Name = $name; Pic = $pic; Why = $why
                Hidden = ($g -match '<hidden>\s*true\s*</hidden>')
                WillHide = (-not $allow) -and ($why -eq 'Your list' -or $why -eq 'M-rated list')
            })
        }
    }
    return $out
}

# ---- changing the lists ----
function Get-OwnLines { if (Test-Path -LiteralPath $OwnFile) { return @([System.IO.File]::ReadAllLines($OwnFile)) } else { return @('; This setup''s own family-friendly list. One game name per line.', '; A name ending in * hides the whole series. A line starting with ! lets a', '; game through that the shipped list (defaults\mature-games.txt) hides.') } }
function Save-OwnLines([string[]]$Lines) { [System.IO.File]::WriteAllLines($OwnFile, $Lines, $Utf8) }
function Remove-OwnLine([string[]]$Lines, [string]$Key, [bool]$AllowLines) {
    return @($Lines | Where-Object {
        $t = $_.Trim()
        if ($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')) { return $true }
        $isAllow = $t.StartsWith('!')
        if ($isAllow -ne $AllowLines) { return $true }
        $n = $(if ($isAllow) { $t.Substring(1) } else { $t })
        return ((ConvertTo-FfKey $n) -ne $Key)
    })
}
function Set-FmChoice($Games, [bool]$Hide) {
    $lines = Get-OwnLines
    $stamp = '; --- ' + $(if ($Hide) { 'hidden' } else { 'let through' }) + ' in the Family filter window ' + (Get-Date -Format 'yyyy-MM-dd') + ' ---'
    $added = $false
    foreach ($g in $Games) {
        $k = ConvertTo-FfKey $g.Name
        if ($Hide) {
            $lines = Remove-OwnLine $lines $k $true                 # no longer let through
            if ($g.Why -ne 'M-rated list' -and $g.Why -ne 'Your list') {
                if (-not $added) { $lines += $stamp; $added = $true }
                $lines += $g.Name
            }
        } else {
            $lines = Remove-OwnLine $lines $k $false                # off my own list
            if ($g.Why -eq 'M-rated list' -or $g.Why -eq 'Your list') {   # a "!" line wins over every list
                if (-not $added) { $lines += $stamp; $added = $true }
                $lines += ('!' + $g.Name)
            }
        }
    }
    Save-OwnLines ([string[]]$lines)
    Write-FmLog ('{0} {1} game(s): {2}' -f $(if ($Hide) { 'hid' } else { 'let through' }), @($Games).Count, ((@($Games) | ForEach-Object { $_.Name }) -join '; '))
    if ($null -eq (Get-Process -Name 'emulationstation', 'retrobat' -ErrorAction SilentlyContinue)) {
        $r = Sync-FamilyFilter $Root $Ws
        Write-FmLog ('applied now: ' + $r.Message)
        return 'Done. RetroBat already shows the change.'
    }
    return 'Saved. RetroBat is open, so it changes the next time you press PLAY.'
}

# ===========================================================================
#  THE WINDOW
# ===========================================================================
try {
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Family filter" Width="1240" Height="800" WindowStartupLocation="CenterScreen"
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
      <ColumnDefinition Width="260"/>
      <ColumnDefinition Width="18"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>
    <DockPanel Grid.Column="0">
      <TextBlock DockPanel.Dock="Top" Text="Family filter" FontSize="20" FontWeight="SemiBold" Margin="2,0,0,4"/>
      <TextBlock x:Name="OnOff" DockPanel.Dock="Top" Text="" Foreground="#9A9DAD" FontSize="12" TextWrapping="Wrap" Margin="2,0,0,10"/>
      <ListBox x:Name="Views" Background="#1C1F29" BorderBrush="#2C3040" Foreground="#E8E9EE" FontSize="14" Padding="4"/>
    </DockPanel>
    <Grid Grid.Column="2">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <TextBlock x:Name="Head" Grid.Row="0" Text="" FontSize="20" FontWeight="SemiBold"/>
      <TextBlock x:Name="Sub" Grid.Row="1" Text="Click games to select several, then hide them or let them through." Foreground="#9A9DAD" FontSize="13" Margin="0,4,0,10"/>
      <ScrollViewer x:Name="Scroll" Grid.Row="2" VerticalScrollBarVisibility="Auto" Background="#111319">
        <WrapPanel x:Name="Cards" Margin="8"/>
      </ScrollViewer>
      <DockPanel Grid.Row="3" Margin="0,12,0,0" LastChildFill="True">
        <Button x:Name="CloseBtn" DockPanel.Dock="Right" Content="Close" Margin="10,0,0,0"/>
        <Button x:Name="ShowBtn" DockPanel.Dock="Right" Content="Let selected through" IsEnabled="False" Margin="10,0,0,0"/>
        <Button x:Name="HideBtn" DockPanel.Dock="Right" Content="Hide selected" Background="#7A2E36" IsEnabled="False" Margin="10,0,0,0"/>
        <Button x:Name="NoneBtn" DockPanel.Dock="Right" Content="Clear" Margin="10,0,0,0"/>
        <Button x:Name="AllBtn" DockPanel.Dock="Right" Content="Select all here"/>
        <TextBlock x:Name="Status" Text="" Foreground="#C9CBD6" FontSize="13" VerticalAlignment="Center" TextWrapping="Wrap"/>
      </DockPanel>
    </Grid>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
# 2026-11-30: never bigger than the screen (Windows display scaling can push the X off the edge).
try {
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($win.Width -gt ($wa.Width - 16)) { $win.Width = $wa.Width - 16 }
    if ($win.Height -gt ($wa.Height - 16)) { $win.Height = $wa.Height - 16 }
} catch { }
$ui = @{}
foreach ($n in @('OnOff', 'Views', 'Head', 'Sub', 'Scroll', 'Cards', 'CloseBtn', 'ShowBtn', 'HideBtn', 'NoneBtn', 'AllBtn', 'Status')) { $ui[$n] = $win.FindName($n) }
$bc = New-Object System.Windows.Media.BrushConverter
function Get-Brush([string]$hex) { return $bc.ConvertFromString($hex) }
$script:WhyColour = @{ 'M-rated list' = '#FF8A95'; 'Your list' = '#FFB86B'; 'Suggested' = '#E5B83B'; 'Let through' = '#7FD6A8'; '' = '#6F7385' }
$script:Games = @(); $script:Shown = @(); $script:Sel = @{}; $script:CardOf = @{}

function Update-Buttons {
    $n = $script:Sel.Count
    $ui.HideBtn.IsEnabled = ($n -gt 0); $ui.ShowBtn.IsEnabled = ($n -gt 0)
    $ui.HideBtn.Content = $(if ($n -gt 0) { 'Hide ' + $n } else { 'Hide selected' })
    $ui.ShowBtn.Content = $(if ($n -gt 0) { 'Let ' + $n + ' through' } else { 'Let selected through' })
}
function Set-CardLook($card, [bool]$on) {
    $card.BorderBrush = $(if ($on) { Get-Brush '#E5B83B' } else { Get-Brush '#2C3040' })
    $card.Background = $(if ($on) { Get-Brush '#2B2A22' } else { Get-Brush '#1C1F29' })
}
function New-Card($g) {
    $card = New-Object System.Windows.Controls.Border
    $card.Width = 158; $card.Margin = (New-Object System.Windows.Thickness(0, 0, 10, 10)); $card.Padding = (New-Object System.Windows.Thickness(6))
    $card.CornerRadius = (New-Object System.Windows.CornerRadius(10)); $card.BorderThickness = (New-Object System.Windows.Thickness(2)); $card.Cursor = [System.Windows.Input.Cursors]::Hand
    $card.Tag = $g.Id
    $sp = New-Object System.Windows.Controls.StackPanel
    $img = New-Object System.Windows.Controls.Image
    $img.Height = 120; $img.Stretch = [System.Windows.Media.Stretch]::Uniform
    if ($g.Pic -ne '') {
        try {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $fs = [System.IO.File]::OpenRead($g.Pic)    # a stream, so names with # or % in them still load
            try {
                $bmp.BeginInit(); $bmp.StreamSource = $fs; $bmp.DecodePixelHeight = 120
                $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad; $bmp.EndInit(); $bmp.Freeze()
            } finally { $fs.Dispose() }
            $img.Source = $bmp
        } catch { }
    }
    [void]$sp.Children.Add($img)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $g.Name; $tb.TextWrapping = 'Wrap'; $tb.FontSize = 12.5; $tb.Margin = (New-Object System.Windows.Thickness(2, 6, 2, 0)); $tb.MaxHeight = 36; $tb.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($tb)
    $state = $(if ($g.Hidden) { 'Hidden' } elseif ($g.WillHide) { 'Hides at next PLAY' } else { 'Showing' })
    $tw = New-Object System.Windows.Controls.TextBlock
    $tw.Text = $(if ($g.Why -ne '') { $g.Why + ' - ' + $state } else { $state }) + '   (' + $g.Console + ')'
    $tw.Foreground = (Get-Brush $script:WhyColour[$g.Why]); $tw.FontSize = 11; $tw.TextWrapping = 'Wrap'; $tw.Margin = (New-Object System.Windows.Thickness(2, 2, 2, 0))
    [void]$sp.Children.Add($tw)
    $card.Child = $sp
    Set-CardLook $card $script:Sel.ContainsKey($g.Id)
    $card.Add_MouseLeftButtonUp({
        param($s, $e)
        $id = [string]$s.Tag
        if ($script:Sel.ContainsKey($id)) { $script:Sel.Remove($id) } else { $script:Sel[$id] = $true }
        Set-CardLook $s $script:Sel.ContainsKey($id)
        Update-Buttons
    })
    return $card
}

function Get-View([string]$key) {
    switch -Regex ($key) {
        '^look$'    { return @($script:Games | Where-Object { $_.Hidden -or $_.WillHide -or $_.Why -eq 'Suggested' }) }
        '^hidden$'  { return @($script:Games | Where-Object { $_.Hidden -or $_.WillHide }) }
        '^suggest$' { return @($script:Games | Where-Object { $_.Why -eq 'Suggested' -and -not $_.Hidden }) }
        '^allow$'   { return @($script:Games | Where-Object { $_.Why -eq 'Let through' }) }
        '^all$'     { return @($script:Games) }
        '^sys:(.+)$' { $c = $Matches[1]; return @($script:Games | Where-Object { $_.Console -eq $c }) }
    }
    return @()
}
function Show-View {
    $it = $ui.Views.SelectedItem; if ($null -eq $it) { return }
    $script:Shown = @(Get-View ([string]$it.Tag) | Sort-Object @{ Expression = { -not ($_.Hidden -or $_.WillHide) } }, @{ Expression = { $_.Why -ne 'Suggested' } }, Name)
    $ui.Head.Text = ([string]$it.Content) -replace '\s+\(\d+.*$', ''
    $ui.Cards.Children.Clear()
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    $i = 0
    foreach ($g in $script:Shown) {
        [void]$ui.Cards.Children.Add((New-Card $g)); $i++
        if ($i % 40 -eq 0) { $win.Dispatcher.Invoke([action]{ }, [System.Windows.Threading.DispatcherPriority]::Background) }
    }
    $win.Cursor = $null
    $ui.Scroll.ScrollToTop()
    if ($script:Shown.Count -eq 0) { $ui.Status.Text = 'Nothing here.' } else { $ui.Status.Text = ('{0} game(s). Selected: {1}' -f $script:Shown.Count, $script:Sel.Count) }
}
function Fill-Views([string]$keep) {
    $script:Games = @(Get-FmGames)
    $ui.Views.Items.Clear()
    $add = {
        param($label, $tag)
        $li = New-Object System.Windows.Controls.ListBoxItem
        $li.Content = $label; $li.Tag = $tag; $li.Padding = (New-Object System.Windows.Thickness(8, 6, 8, 6))
        [void]$ui.Views.Items.Add($li)
        return $li
    }
    $c = { param($k) @(Get-View $k).Count }
    [void](& $add ('Needs a look  (' + (& $c 'look') + ')') 'look')
    [void](& $add ('Hidden  (' + (& $c 'hidden') + ')') 'hidden')
    [void](& $add ('Suggested, not hidden  (' + (& $c 'suggest') + ')') 'suggest')
    [void](& $add ('Let through  (' + (& $c 'allow') + ')') 'allow')
    [void](& $add ('All games  (' + $script:Games.Count + ')') 'all')
    foreach ($grp in @($script:Games | Group-Object Console | Sort-Object Name)) {
        $h = @($grp.Group | Where-Object { $_.Hidden -or $_.WillHide }).Count
        [void](& $add ('   ' + $grp.Name + '  (' + $grp.Count + $(if ($h -gt 0) { ', ' + $h + ' hidden' } else { '' }) + ')') ('sys:' + $grp.Name))
    }
    $pick = 0
    for ($i = 0; $i -lt $ui.Views.Items.Count; $i++) { if ([string]$ui.Views.Items[$i].Tag -eq $keep) { $pick = $i } }
    $ui.Views.SelectedIndex = $pick
    $ui.OnOff.Text = $(if (Test-FfOn $Ws) { 'Family-friendly is ON. Hidden games stay out of RetroBat, the online library and Jump in.' } else { 'Family-friendly is OFF (Features page), so nothing is hidden right now. Choices here still count once it is on.' })
}

$ui.Views.Add_SelectionChanged({ Show-View })
$ui.AllBtn.Add_Click({ foreach ($g in $script:Shown) { $script:Sel[$g.Id] = $true }; foreach ($cd in $ui.Cards.Children) { Set-CardLook $cd $true }; Update-Buttons; $ui.Status.Text = ('Selected: {0}' -f $script:Sel.Count) })
$ui.NoneBtn.Add_Click({ $script:Sel = @{}; foreach ($cd in $ui.Cards.Children) { Set-CardLook $cd $false }; Update-Buttons; $ui.Status.Text = 'Selection cleared.' })
$doIt = {
    param([bool]$hide)
    $pick = @($script:Games | Where-Object { $script:Sel.ContainsKey($_.Id) })
    if ($pick.Count -eq 0) { return }
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    $msg = ''
    try { $msg = Set-FmChoice $pick $hide } catch { $msg = 'Could not save: ' + $_.Exception.Message; Write-FmLog $msg }
    $keep = [string]$ui.Views.SelectedItem.Tag
    $script:Sel = @{}
    Fill-Views $keep
    Update-Buttons
    $win.Cursor = $null
    $ui.Status.Text = $msg
}
$ui.HideBtn.Add_Click({ & $doIt $true })
$ui.ShowBtn.Add_Click({ & $doIt $false })
$ui.CloseBtn.Add_Click({ $win.Close() })

Fill-Views 'look'
Update-Buttons
Write-FmLog ('opened: {0} games' -f $script:Games.Count)
[void]$win.ShowDialog()
}
catch {
    Write-FmLog ('crashed: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
    try { [void][System.Windows.MessageBox]::Show('The Family filter window hit a problem: ' + $_.Exception.Message + "`n`nDetails are in _Wizard\Cache\logs\family-manager.log", 'Family filter') } catch { }
}
