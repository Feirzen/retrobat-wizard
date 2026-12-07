<#
    Show-LogoGlow.ps1 - the Logo outlines picker.
    ---------------------------------------------------------------------------
    Steven, 2026-11-28: "we'll probably make a picker for it ... I don't like
    that it is getting random glowing spots on logos ... a brighter white and
    less glow, close to a white outline ... allow me to toggle outline or glow
    and then scale them up or down and maybe choose different areas? Or just a
    slider of try to get more or less."

    LEFT: views (Outlined now, Worth a look, Your picks, All logos) and every console.
    MIDDLE: the logos as they look now, on black. Click one to edit it.
    RIGHT: the editor:
        Auto / On / Off        Auto = the wizard decides (only clear cases)
        Outline / Glow         a thin white line, or a soft haze
        Thickness, Brightness, Catch more or fewer dark parts
        Click a letter on the big picture to add it, right-click to take it away;
        Shift+click for the whole word (2026-11-30).
        Save this logo / Use as the default for every logo
    Saving changes the logo straight away (RetroBat shows it the next time it
    opens) and writes Settings\logo-glow.txt, which PLAY follows too.

    Opened from the wizard (Features > Logo outlines) or Buttons\Logo Outlines.bat.
    Its own window, so a problem here never touches the wizard.
    Log: _Wizard\Cache\logs\logo-glow.log. ASCII ONLY, Windows PowerShell 5.1.
#>
# (2026-12-05) -Open <system/images/file> opens straight on that logo (used by Logo backgrounds'
# "Save + open in Logo outlines"). Without it the window opens exactly as before.
param([string]$Open = '')
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
$Ws   = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent      # _Wizard
$Root = Split-Path $Ws -Parent                                       # RetroBat
$LogFile = Join-Path $Ws 'Cache\logs\logo-glow.log'
function Write-LgLog([string]$m) { try { Add-Content -LiteralPath $LogFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m) } catch { } }
. (Join-Path $PSScriptRoot 'LogoGlow.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$IC = [System.Globalization.CultureInfo]::InvariantCulture

function Get-LgPicture([string]$Path, [int]$DecodeW) {
    $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
    $fs = [System.IO.File]::OpenRead($Path)     # a stream, so names with # or % still load, and the file is never locked
    try {
        $bmp.BeginInit(); $bmp.StreamSource = $fs
        if ($DecodeW -gt 0) { $bmp.DecodePixelWidth = $DecodeW }
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad; $bmp.EndInit(); $bmp.Freeze()
    } finally { $fs.Dispose() }
    return $bmp
}
function Get-LgPictureBytes([byte[]]$Bytes) {
    $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
    $ms = New-Object System.IO.MemoryStream(, $Bytes)
    try {
        $bmp.BeginInit(); $bmp.StreamSource = $ms
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad; $bmp.EndInit(); $bmp.Freeze()
    } finally { $ms.Dispose() }
    return $bmp
}

# every logo, with what the outline does to it now
function Get-LgLogos {
    $S = Read-LogoGlowState $Ws
    $rules = Read-LogoGlowRules $Ws
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($f in @(Get-ChildItem -Path (Join-Path $Root 'roms\*\images\*-marquee.png') -File -ErrorAction SilentlyContinue | Sort-Object FullName)) {
        $sys = $f.Directory.Parent.Name
        $rel = $sys + '/images/' + $f.Name
        $st = $S.Map[$rel]
        $ch = Get-LogoGlowChoice $rules $rel
        $score = -1.0
        if ($null -ne $st -and $st.Score -ne '') { [void][double]::TryParse($st.Score, [System.Globalization.NumberStyles]::Float, $IC, [ref]$score) }
        $on = ($null -ne $st -and $st.Kind -eq 'glow')
        # (2026-11-30) worked out first: a "-replace 'x', ''" inside $out.Add( ... ) reads its comma
        # as a second argument, and Windows PowerShell refused the whole file because of it
        $nm = ($f.Name -replace '-marquee\.png$', '') -replace '\s*\((USA|Europe|Japan|World|En|Rev|v\d)[^)]*\)', ''
        $out.Add([pscustomobject]@{
            Rel = $rel; Console = $sys; Live = $f.FullName
            Name = $nm
            On = $on; Rule = $ch.Rule; Mine = $rules.Per.ContainsKey($rel.ToLowerInvariant()); Score = $score
        })
    }
    return $out
}

# ===========================================================================
#  THE WINDOW
# ===========================================================================
try {
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Logo outlines" Width="1440" Height="860" WindowStartupLocation="CenterScreen"
        Background="#15171E" Foreground="#E8E9EE" FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#2A2E3D"/>
      <Setter Property="Foreground" Value="#F2F2F5"/>
      <Setter Property="BorderBrush" Value="#3A3F52"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="FontSize" Value="13.5"/>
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
    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="#E8E9EE"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Margin" Value="0,0,18,0"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#C9CBD6"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="VerticalContentAlignment" Value="Center"/>
    </Style>
    <Style x:Key="TB" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Padding" Value="7,4"/>
      <Setter Property="Margin" Value="1,0"/>
      <Setter Property="MinWidth" Value="28"/>
      <Setter Property="FontSize" Value="12"/>
    </Style>
    <Style x:Key="Gi" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="Lbl" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#9A9DAD"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Margin" Value="0,12,0,3"/>
    </Style>
  </Window.Resources>
  <Grid x:Name="MainGrid" Margin="18">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="230"/>
      <ColumnDefinition Width="16"/>
      <ColumnDefinition Width="*"/>
      <ColumnDefinition Width="16"/>
      <ColumnDefinition Width="470"/>
    </Grid.ColumnDefinitions>

    <DockPanel Grid.Column="0">
      <TextBlock DockPanel.Dock="Top" Text="Logo outlines" FontSize="20" FontWeight="SemiBold" Margin="2,0,0,4"/>
      <TextBlock DockPanel.Dock="Top" Text="A thin white line around dark words that vanish on black." Foreground="#9A9DAD" FontSize="12" TextWrapping="Wrap" Margin="2,0,0,10"/>
      <Button x:Name="AllNowBtn" DockPanel.Dock="Bottom" Content="Apply to all logos now" Margin="0,10,0,0" ToolTip="Does now what PLAY does anyway: logos you set yourself keep exactly what you chose; the rest get the default."/>
      <Button x:Name="BgBtn" DockPanel.Dock="Bottom" Content="Remove backgrounds..." Margin="0,10,0,0" ToolTip="Opens Logo backgrounds: takes the plain block of colour off logos (Flashpoint's come on one), same controls as this window."/>
      <ListBox x:Name="Views" Background="#1C1F29" BorderBrush="#2C3040" Foreground="#E8E9EE" FontSize="13.5" Padding="4"/>
    </DockPanel>

    <Grid Grid.Column="2">
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>
      <TextBlock x:Name="Head" Grid.Row="0" Text="" FontSize="20" FontWeight="SemiBold"/>
      <TextBlock x:Name="Sub" Grid.Row="1" Text="Click a logo to change it." Foreground="#9A9DAD" FontSize="13" Margin="0,4,0,10" TextWrapping="Wrap"/>
      <ScrollViewer x:Name="Scroll" Grid.Row="2" VerticalScrollBarVisibility="Auto" Background="#0B0C10">
        <WrapPanel x:Name="Cards" Margin="8"/>
      </ScrollViewer>
    </Grid>

    <Border Grid.Column="4" Background="#1C1F29" BorderBrush="#2C3040" BorderThickness="1" CornerRadius="12" Padding="16">
      <DockPanel>
        <TextBlock x:Name="EdName" DockPanel.Dock="Top" Text="Pick a logo" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="EdInfo" DockPanel.Dock="Top" Text="" Foreground="#9A9DAD" FontSize="12" TextWrapping="Wrap" Margin="0,2,0,8"/>
        <StackPanel DockPanel.Dock="Bottom">
          <TextBlock x:Name="Status" Text="" Foreground="#E5B83B" FontSize="13" TextWrapping="Wrap" Margin="0,10,0,8"/>
          <DockPanel LastChildFill="False">
            <Button x:Name="SaveBtn" DockPanel.Dock="Right" Content="Save this logo" Background="#3B5A3A" FontWeight="SemiBold" IsEnabled="False"/>
            <Button x:Name="UndoBtn" DockPanel.Dock="Left" Content="Undo" IsEnabled="False" Margin="0,0,8,0" ToolTip="Back one change (Ctrl+Z). Up to 30 changes on this logo."/>
            <Button x:Name="DefBtn" DockPanel.Dock="Left" Content="Use as default" IsEnabled="False" ToolTip="Make this style (outline or glow, thickness, brightness, catch more or fewer) the default for every logo you haven't set yourself."/>
          </DockPanel>
        </StackPanel>
        <StackPanel>
          <Border x:Name="PrevBox" Background="#000000" CornerRadius="8" Height="230" Padding="10" ClipToBounds="True">
            <Grid>
            <ScrollViewer x:Name="PrevScroll" HorizontalScrollBarVisibility="Disabled" VerticalScrollBarVisibility="Disabled" Focusable="False">
              <Image x:Name="Prev" Stretch="Fill" HorizontalAlignment="Center" VerticalAlignment="Center" Cursor="Cross"/>
            </ScrollViewer>
            <Border HorizontalAlignment="Left" VerticalAlignment="Top" Background="#E615171E" BorderBrush="#3A3F52" BorderThickness="1" CornerRadius="9" Padding="3">
              <StackPanel Orientation="Horizontal">
                <Button x:Name="GAdd" Style="{StaticResource TB}" ToolTip="Add: a left click gives what is under it the outline"><TextBlock Style="{StaticResource Gi}" Text="&#xE710;" Foreground="#8FE08A"/></Button>
                <Button x:Name="GRem" Style="{StaticResource TB}" ToolTip="Take away: a left click takes the outline off what is under it"><TextBlock Style="{StaticResource Gi}" Text="&#xE738;" Foreground="#FF8A7A"/></Button>
                <Rectangle Width="1" Fill="#3A3F52" Margin="3,3"/>
                <Button x:Name="GPiece" Style="{StaticResource TB}" ToolTip="Piece: just the letter (or two) under the click"><TextBlock Text="Letter"/></Button>
                <Button x:Name="GWord" Style="{StaticResource TB}" ToolTip="Word: the whole word under the click"><TextBlock Text="Word"/></Button>
                <Rectangle Width="1" Fill="#3A3F52" Margin="3,3"/>
                <Button x:Name="GFine" Style="{StaticResource TB}" ToolTip="Fine detail: looks at the logo much more closely, so thin letters can be picked (A Link to the Past's black lettering). The outline looks the same."><TextBlock Text="Fine"/></Button>
              </StackPanel>
            </Border>
            </Grid>
          </Border>
          <DockPanel x:Name="ZoomRow" Margin="0,6,0,0" LastChildFill="False">
            <Button x:Name="ZoomOut" Content=" - " Padding="10,2" FontSize="13" ToolTip="Zoom out (or the mouse wheel)"/>
            <TextBlock x:Name="ZoomLbl" Text="100%" Width="48" TextAlignment="Center" VerticalAlignment="Center" Foreground="#9A9DAD" FontSize="12.5"/>
            <Button x:Name="ZoomIn" Content=" + " Padding="10,2" FontSize="13" ToolTip="Zoom in (or the mouse wheel; drag with the middle button to move around)"/>
            <Button x:Name="ZoomFit" Content="Fit" Padding="10,2" FontSize="12.5" Margin="6,0,0,0"/>
            <Button x:Name="BigBtn" DockPanel.Dock="Right" Content="Big editor" Padding="12,2" FontSize="12.5" ToolTip="Hide the lists so the editor fills the window (Esc to go back)"/>
          </DockPanel>
          <DockPanel Margin="0,6,0,0">
            <CheckBox x:Name="Orig" DockPanel.Dock="Right" Content="Show the original"/>
            <TextBlock Text="left: add or take away (tools in the corner)  |  right-drag: move  |  wheel: zoom" Foreground="#9A9DAD" FontSize="12" VerticalAlignment="Center" TextWrapping="Wrap"/>
          </DockPanel>
          <TextBlock Style="{StaticResource Lbl}" Text="This logo"/>
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="RAuto" GroupName="rule" Content="Auto"/>
            <RadioButton x:Name="ROn" GroupName="rule" Content="On"/>
            <RadioButton x:Name="ROff" GroupName="rule" Content="Off"/>
          </StackPanel>
          <TextBlock Style="{StaticResource Lbl}" Text="Style"/>
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="MOut" GroupName="mode" Content="Outline"/>
            <RadioButton x:Name="MGlow" GroupName="mode" Content="Glow"/>
          </StackPanel>
          <TextBlock x:Name="LSize" Style="{StaticResource Lbl}" Text="Thickness"/>
          <Slider x:Name="SSize" Minimum="0.5" Maximum="6" SmallChange="0.25" LargeChange="0.5" IsSnapToTickEnabled="True" TickFrequency="0.25"/>
          <TextBlock x:Name="LStr" Style="{StaticResource Lbl}" Text="Brightness"/>
          <Slider x:Name="SStr" Minimum="0.1" Maximum="1" SmallChange="0.05" LargeChange="0.1" IsSnapToTickEnabled="True" TickFrequency="0.05"/>
          <TextBlock x:Name="LSens" Style="{StaticResource Lbl}" Text="Catch fewer or more dark parts"/>
          <Slider x:Name="SSens" Minimum="0" Maximum="1" SmallChange="0.05" LargeChange="0.1" IsSnapToTickEnabled="True" TickFrequency="0.05"/>
          <DockPanel Margin="0,10,0,0" LastChildFill="False">
            <Button x:Name="ClearBtn" DockPanel.Dock="Left" Content="Clear my clicks" Padding="10,4" FontSize="12.5"/>
            <TextBlock x:Name="Clicks" DockPanel.Dock="Left" Text="" Foreground="#9A9DAD" FontSize="12" VerticalAlignment="Center" Margin="10,0,0,0"/>
          </DockPanel>
        </StackPanel>
      </DockPanel>
    </Border>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
# 2026-11-30: never bigger than the screen. With Windows display scaling
# 1440 x 860 could run past the edge and hide the X; shrink it to fit.
try {
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($win.Width -gt ($wa.Width - 16)) { $win.Width = $wa.Width - 16 }
    if ($win.Height -gt ($wa.Height - 16)) { $win.Height = $wa.Height - 16 }
} catch { }
$ui = @{}
foreach ($n in @('AllNowBtn', 'Views', 'Head', 'Sub', 'Scroll', 'Cards', 'EdName', 'EdInfo', 'Status', 'SaveBtn', 'DefBtn', 'Prev', 'Orig',
                 'RAuto', 'ROn', 'ROff', 'MOut', 'MGlow', 'LSize', 'SSize', 'LStr', 'SStr', 'LSens', 'SSens', 'ClearBtn', 'Clicks',
                 'GAdd', 'GRem', 'GPiece', 'GWord', 'GFine', 'UndoBtn')) { $ui[$n] = $win.FindName($n) }
$bc = New-Object System.Windows.Media.BrushConverter
function Get-Brush([string]$hex) { return $bc.ConvertFromString($hex) }

$script:Logos = @(); $script:Shown = @(); $script:CardOf = @{}
$script:Cur = $null          # @{ Logo; Src; Rule; Opts }
$script:Loading = $false
$script:CodeOk = Initialize-LogoGlowCode
# (2026-12-05) zoom and "Big editor" for the big picture (PreviewZoom.ps1, shared with Logo backgrounds).
# Original: Show-LogoGlow.ps1.before-zoom
foreach ($n in @('MainGrid', 'PrevBox', 'PrevScroll', 'ZoomOut', 'ZoomIn', 'ZoomFit', 'ZoomLbl', 'BigBtn')) { $ui[$n] = $win.FindName($n) }
$pzLib = Join-Path $PSScriptRoot 'PreviewZoom.ps1'
$script:ZmRightPan = $true      # (2026-12-06) right button drags the picture; left is the tool
if (Test-Path -LiteralPath $pzLib) { try { . $pzLib; Enable-PreviewZoom $win $ui } catch { Write-LgLog ('zoom: ' + $_.Exception.Message) } }
# (2026-12-05) the one change to this window: a button that opens its twin, Logo backgrounds
# (Show-LogoBackground.ps1), in its own window. Nothing else here changed. Original: .before-bgbutton
$script:BgScript = Join-Path $PSScriptRoot 'Show-LogoBackground.ps1'
$bgb = $win.FindName('BgBtn')
if ($null -ne $bgb) {
    $bgb.Add_Click({
        try {
            Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"' + $script:BgScript + '"'))
            Write-LgLog 'opened Logo backgrounds'
        } catch { $ui.Status.Text = 'Could not open Logo backgrounds: ' + $_.Exception.Message }
    })
}

# ---------- the editor ----------
function Get-EdOpts {
    # the settings text from the controls plus the clicks already made
    $o = [LogoGlowOpts]::Parse($script:Cur.Opts)
    $o.Mode = $(if ($ui.MGlow.IsChecked) { 'glow' } else { 'outline' })
    $o.Size = [double]$ui.SSize.Value; $o.Str = [double]$ui.SStr.Value; $o.Sens = [double]$ui.SSens.Value
    $o.Fine = [bool]$script:Fine
    return $o.ToString()
}
function Get-EdRule { if ($ui.ROn.IsChecked) { return 'on' } elseif ($ui.ROff.IsChecked) { return 'off' } else { return 'auto' } }
function Update-EdLabels {
    $ui.LSize.Text = 'Thickness  ' + ([double]$ui.SSize.Value).ToString('0.##', $IC)
    $ui.LStr.Text = 'Brightness  ' + [int]([double]$ui.SStr.Value * 100) + '%'
    $s = [double]$ui.SSens.Value
    $ui.LSens.Text = 'Catch fewer or more dark parts  ' + $(if ($s -lt 0.35) { '(fewer)' } elseif ($s -gt 0.65) { '(more)' } else { '(normal)' })
    $n = 0; if ($null -ne $script:Cur) { $n = ([LogoGlowOpts]::Parse($script:Cur.Opts)).Pts.Count }
    $ui.Clicks.Text = $(if ($n -gt 0) { $n.ToString() + ' click(s) on this logo' } else { '' })
}
$script:PrevPadded = $false
# ---------- undo, the tool bar in the picture's corner (2026-12-06) ----------
# Steven: "please add an undo, and the right click move thing to the outline adder"
$script:Hist = New-Object System.Collections.Generic.List[string]
$script:LastSnap = $null; $script:Undoing = $false
$script:GAct = 'add'; $script:GSel = 'piece'; $script:Fine = $false
function Push-EdUndo([string]$rule, [string]$opts) {
    $snap = $rule + '|' + $opts
    if ($null -ne $script:LastSnap -and $snap -ne $script:LastSnap -and -not $script:Undoing) {
        $script:Hist.Add($script:LastSnap)
        while ($script:Hist.Count -gt 30) { $script:Hist.RemoveAt(0) }
    }
    $script:LastSnap = $snap
    $ui.UndoBtn.IsEnabled = ($script:Hist.Count -gt 0)
}
function Update-GBar {
    $off = Get-Brush '#2A2E3D'
    $ui.GAdd.Background = $(if ($script:GAct -eq 'add') { Get-Brush '#3B5A3A' } else { $off })
    $ui.GRem.Background = $(if ($script:GAct -eq 'rem') { Get-Brush '#7A3A3A' } else { $off })
    $ui.GPiece.Background = $(if ($script:GSel -eq 'piece') { Get-Brush '#4A5A86' } else { $off })
    $ui.GWord.Background = $(if ($script:GSel -eq 'word') { Get-Brush '#4A5A86' } else { $off })
    $ui.GFine.Background = $(if ($script:Fine) { Get-Brush '#7A6A2A' } else { $off })
}
function Set-EdControls([string]$rule, [string]$opts) {
    $o = [LogoGlowOpts]::Parse($opts)
    $script:Loading = $true
    $ui.RAuto.IsChecked = ($rule -eq 'auto'); $ui.ROn.IsChecked = ($rule -eq 'on'); $ui.ROff.IsChecked = ($rule -eq 'off')
    $ui.MOut.IsChecked = ($o.Mode -ne 'glow'); $ui.MGlow.IsChecked = ($o.Mode -eq 'glow')
    $ui.SSize.Value = $o.Size; $ui.SStr.Value = $o.Str; $ui.SSens.Value = $o.Sens
    $script:Fine = $o.Fine
    $script:Loading = $false
    Update-GBar
}
function Invoke-EdUndo {
    if ($null -eq $script:Cur -or $script:Hist.Count -eq 0) { return }
    $snap = $script:Hist[$script:Hist.Count - 1]; $script:Hist.RemoveAt($script:Hist.Count - 1)
    $bar = $snap.IndexOf('|'); $rule = $snap.Substring(0, $bar); $opts = $snap.Substring($bar + 1)
    $script:Cur.Opts = $opts
    Set-EdControls $rule $opts
    $script:Undoing = $true
    try { Update-Preview } finally { $script:Undoing = $false }
    $script:LastSnap = $snap
    $ui.UndoBtn.IsEnabled = ($script:Hist.Count -gt 0)
    $ui.Status.Text = 'Undone.' + $(if ($script:Hist.Count -gt 0) { ' (' + $script:Hist.Count + ' more)' } else { '' })
}
$ui.UndoBtn.Add_Click({ Invoke-EdUndo })
$win.Add_PreviewKeyDown({
    param($s, $e)
    if ($e.Key -eq 'Z' -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0 -and -not ($e.OriginalSource -is [System.Windows.Controls.TextBox])) { Invoke-EdUndo; $e.Handled = $true }
})
$ui.GAdd.Add_Click({ $script:GAct = 'add'; Update-GBar })
$ui.GRem.Add_Click({ $script:GAct = 'rem'; Update-GBar })
$ui.GPiece.Add_Click({ $script:GSel = 'piece'; Update-GBar })
$ui.GWord.Add_Click({ $script:GSel = 'word'; Update-GBar })
$ui.GFine.Add_Click({
    $script:Fine = -not $script:Fine; Update-GBar
    if ($null -ne $script:Cur) { Update-Preview; $ui.Status.Text = $(if ($script:Fine) { 'Fine detail on: thin letters can be picked now. Click the ones that were missing.' } else { 'Fine detail off.' }) }
})

function Update-Preview {
    if ($null -eq $script:Cur -or $script:Loading) { return }
    $script:Cur.Opts = Get-EdOpts
    $rule = Get-EdRule
    Update-EdLabels
    Push-EdUndo $rule $script:Cur.Opts
    $src = $script:Cur.Src
    $show = ($rule -eq 'on')
    $note = ''
    try {
        if ($rule -eq 'auto') {
            $px = 0; $sc = [LogoGlow]::Score($src, $script:Cur.Opts, [ref]$px)
            $show = ($sc -ge $script:LgAutoScore -and $px -ge $script:LgAutoPixels)
            $note = $(if ($sc -lt 0) { 'Auto: this logo has a solid background, so it stays as it is.' } elseif ($show) { 'Auto: gets the outline.' } else { 'Auto: stays plain (only clear cases get it by themselves). Pick On to see it.' })
        }
        elseif ($rule -eq 'off') { $note = 'Off: the original logo.' }
        else { $note = 'On.' }
        if ($ui.Orig.IsChecked -or -not $show) {
            $ui.Prev.Source = Get-LgPicture $src 0; $script:PrevPadded = $false
        } else {
            $ui.Prev.Source = Get-LgPictureBytes ([LogoGlow]::RenderPng($src, $script:Cur.Opts)); $script:PrevPadded = $true
        }
    } catch { $note = 'Could not draw this logo: ' + $_.Exception.Message }
    $ui.EdInfo.Text = $script:Cur.Logo.Console + '   ' + $note
}
$script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(180)
$script:Timer.Add_Tick({ $script:Timer.Stop(); Update-Preview })
function Request-Preview { if ($script:Loading) { return }; $script:Timer.Stop(); $script:Timer.Start() }

function Open-Logo($lg) {
    if (-not $script:CodeOk) { $ui.Status.Text = 'LogoGlow.cs is missing, so the editor cannot draw.'; return }
    $S = Read-LogoGlowState $Ws
    $st = $S.Map[$lg.Rel]
    $arc = Get-LogoGlowArchive $Ws $lg.Rel
    $src = $lg.Live
    if ($null -ne $st -and $st.Kind -eq 'glow' -and (Test-Path -LiteralPath $arc)) {
        try { if ((Get-LgHash $lg.Live) -eq $st.Hash) { $src = $arc } } catch { }
    }
    $rules = Read-LogoGlowRules $Ws
    $ch = Get-LogoGlowChoice $rules $lg.Rel
    $script:Cur = @{ Logo = $lg; Src = $src; Rule = $ch.Rule; Opts = $ch.Opts }
    Set-EdControls $ch.Rule $ch.Opts
    $script:Loading = $true; $ui.Orig.IsChecked = $false; $script:Loading = $false
    $script:Hist.Clear(); $script:LastSnap = $null; $ui.UndoBtn.IsEnabled = $false
    $ui.EdName.Text = $lg.Name
    $ui.SaveBtn.IsEnabled = $true; $ui.DefBtn.IsEnabled = $true
    $ui.Status.Text = ''
    Update-Preview
}

# a click on the big picture: add (left) or take away (right) the word under it
function Add-EdClick($e, [bool]$add) {
    if ($null -eq $script:Cur -or $null -eq $ui.Prev.Source) { return }
    $p = $e.GetPosition($ui.Prev)
    if ($ui.Prev.ActualWidth -le 0 -or $ui.Prev.ActualHeight -le 0) { return }
    $nx = $p.X / $ui.Prev.ActualWidth; $ny = $p.Y / $ui.Prev.ActualHeight
    $opts = Get-EdOpts
    if ($script:PrevPadded) { $xy = [LogoGlow]::ToOriginal($script:Cur.Src, $opts, $nx, $ny); $nx = $xy[0]; $ny = $xy[1] }
    # (2026-11-30, Steven: "trying to click one word sometimes gets an entire massive thing, when I
    # just wanted the couple letters it missed") a click takes only the piece under it; Shift+click the whole word
    $word = ($script:GSel -eq 'word') -or (([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0)
    $script:Cur.Opts = [LogoGlow]::AddPoint($opts, $nx, $ny, $add, (-not $word))
    if ($add -and -not $ui.ROn.IsChecked) { $script:Loading = $true; $ui.ROn.IsChecked = $true; $script:Loading = $false }
    $ui.Orig.IsChecked = $false
    Update-Preview
    $ui.Status.Text = $(if ($add) { 'Added' } else { 'Taken away' }) + $(if ($word) { ' (the whole word).' } else { ' (just that letter or two).' }) + ' Save when it looks right.' + $(if ($add -and -not $script:Fine) { ' Thin letters will not pick? Press Fine in the corner.' } else { '' })
}
$ui.Prev.Add_MouseLeftButtonUp({ param($s, $e) Add-EdClick $e ($script:GAct -eq 'add') })
$ui.ClearBtn.Add_Click({
    if ($null -eq $script:Cur) { return }
    $o = [LogoGlowOpts]::Parse((Get-EdOpts)); $o.Pts.Clear(); $script:Cur.Opts = $o.ToString()
    Update-Preview; $ui.Status.Text = 'Clicks cleared.'
})
foreach ($c in @('RAuto', 'ROn', 'ROff', 'MOut', 'MGlow')) { $ui[$c].Add_Checked({ Request-Preview }) }
$ui.Orig.Add_Checked({ Request-Preview }); $ui.Orig.Add_Unchecked({ Request-Preview })
foreach ($c in @('SSize', 'SStr', 'SSens')) { $ui[$c].Add_ValueChanged({ if ($null -ne $script:Cur) { Update-EdLabels }; Request-Preview }) }

function Test-RetroBatOpen { return ($null -ne (Get-Process -Name 'emulationstation', 'retrobat' -ErrorAction SilentlyContinue)) }

$ui.SaveBtn.Add_Click({
    if ($null -eq $script:Cur) { return }
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    try {
        $opts = Get-EdOpts; $rule = Get-EdRule
        $rules = Read-LogoGlowRules $Ws
        $k = $script:Cur.Logo.Rel.ToLowerInvariant()
        $plain = ([LogoGlowOpts]::Parse($opts)).Pts.Count -eq 0 -and [LogoGlow]::Clean($opts) -eq [LogoGlow]::Clean($rules.Default)
        if ($rule -eq 'auto' -and $plain) { [void]$rules.Per.Remove($k) }
        else { $rules.Per[$k] = @{ Rel = $script:Cur.Logo.Rel; Rule = $rule; Opts = $(if ($plain) { '' } else { $opts }) } }
        Write-LogoGlowRules $Ws $rules
        $r = Sync-LogoGlow $Root $Ws $script:Cur.Logo.Rel
        Write-LgLog ('saved ' + $script:Cur.Logo.Rel + ' | ' + $rule + ' | ' + $opts + '  -> ' + $r.Message)
        Update-Card $script:Cur.Logo.Rel
        $ui.Status.Text = 'Saved.' + $(if (Test-RetroBatOpen) { ' RetroBat is open, so it shows the new logo the next time it starts.' } else { '' })
    } catch { $ui.Status.Text = 'Could not save: ' + $_.Exception.Message; Write-LgLog $ui.Status.Text }
    $win.Cursor = $null
})
$ui.DefBtn.Add_Click({
    if ($null -eq $script:Cur) { return }
    $o = [LogoGlowOpts]::Parse((Get-EdOpts)); $o.Pts.Clear()
    $rules = Read-LogoGlowRules $Ws
    $rules.Default = $o.ToString()
    Write-LogoGlowRules $Ws $rules
    Write-LgLog ('default is now ' + $rules.Default)
    $ui.Status.Text = 'Default saved: every logo you have not set yourself uses it from the next PLAY, or press "Apply to all logos now".'
})
$ui.AllNowBtn.Add_Click({
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    $ui.Status.Text = 'Updating every logo (this can take a minute)...'
    $win.Dispatcher.Invoke([action]{ }, [System.Windows.Threading.DispatcherPriority]::Background)
    try { $r = Sync-LogoGlow $Root $Ws; $ui.Status.Text = $r.Message; Write-LgLog ('update all: ' + $r.Message) } catch { $ui.Status.Text = 'Could not update: ' + $_.Exception.Message }
    $keep = $(if ($null -ne $ui.Views.SelectedItem) { [string]$ui.Views.SelectedItem.Tag } else { 'on' })
    Fill-Views $keep
    $win.Cursor = $null
})

# ---------- the cards ----------
function Set-CardLook($card, $lg) {
    $sel = ($null -ne $script:Cur -and $script:Cur.Logo.Rel -eq $lg.Rel)
    $card.BorderBrush = $(if ($sel) { Get-Brush '#E5B83B' } elseif ($lg.On) { Get-Brush '#4C5A7A' } else { Get-Brush '#22252F' })
}
function New-Card($lg) {
    $card = New-Object System.Windows.Controls.Border
    $card.Width = 212; $card.Margin = (New-Object System.Windows.Thickness(0, 0, 10, 10)); $card.Padding = (New-Object System.Windows.Thickness(8))
    $card.CornerRadius = (New-Object System.Windows.CornerRadius(10)); $card.BorderThickness = (New-Object System.Windows.Thickness(2))
    $card.Background = (Get-Brush '#000000'); $card.Cursor = [System.Windows.Input.Cursors]::Hand
    $card.Tag = $lg.Rel
    $sp = New-Object System.Windows.Controls.StackPanel
    $img = New-Object System.Windows.Controls.Image
    $img.Height = 92; $img.Stretch = [System.Windows.Media.Stretch]::Uniform
    try { $img.Source = Get-LgPicture $lg.Live 360 } catch { }
    [void]$sp.Children.Add($img)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $lg.Name; $tb.FontSize = 12; $tb.Foreground = (Get-Brush '#C9CBD6'); $tb.TextTrimming = 'CharacterEllipsis'; $tb.Margin = (New-Object System.Windows.Thickness(0, 6, 0, 0))
    [void]$sp.Children.Add($tb)
    $tw = New-Object System.Windows.Controls.TextBlock
    $what = $(if ($lg.On) { 'Outlined' } else { 'Plain' })
    if ($lg.Mine) { $what += ' - your pick' } elseif ($lg.Rule -ne 'auto') { $what += ' - by name rule' }
    $tw.Text = $what + '   (' + $lg.Console + ')'; $tw.FontSize = 11
    $tw.Foreground = $(if ($lg.On) { Get-Brush '#9FB7FF' } else { Get-Brush '#6F7385' })
    [void]$sp.Children.Add($tw)
    $card.Child = $sp
    Set-CardLook $card $lg
    $card.Add_MouseLeftButtonUp({
        param($s, $e)
        $rel = [string]$s.Tag
        $lg2 = $script:Logos | Where-Object { $_.Rel -eq $rel } | Select-Object -First 1
        if ($null -eq $lg2) { return }
        $old = $script:Cur
        Open-Logo $lg2
        if ($null -ne $old -and $script:CardOf.ContainsKey($old.Logo.Rel)) { Set-CardLook $script:CardOf[$old.Logo.Rel] $old.Logo }
        Set-CardLook $s $lg2
    })
    $script:CardOf[$lg.Rel] = $card
    return $card
}
# after a save: re-read that logo and redraw its card in place
function Update-Card([string]$rel) {
    $fresh = @(Get-LgLogos)
    $script:Logos = $fresh
    $lg = $fresh | Where-Object { $_.Rel -eq $rel } | Select-Object -First 1
    if ($null -eq $lg) { return }
    if ($null -ne $script:Cur) { $script:Cur.Logo = $lg }
    if ($script:CardOf.ContainsKey($rel)) {
        $old = $script:CardOf[$rel]; $i = $ui.Cards.Children.IndexOf($old)
        if ($i -ge 0) { $ui.Cards.Children.RemoveAt($i); $ui.Cards.Children.Insert($i, (New-Card $lg)) }
    }
}

function Get-View([string]$key) {
    switch -Regex ($key) {
        '^on$'    { return @($script:Logos | Where-Object { $_.On }) }
        '^maybe$' { return @($script:Logos | Where-Object { -not $_.On -and $_.Rule -eq 'auto' -and $_.Score -ge 0.005 }) }
        '^mine$'  { return @($script:Logos | Where-Object { $_.Mine -or $_.Rule -ne 'auto' }) }
        '^all$'   { return @($script:Logos) }
        '^sys:(.+)$' { $c = $Matches[1]; return @($script:Logos | Where-Object { $_.Console -eq $c }) }
    }
    return @()
}
$script:Subs = @{
    'on' = 'These have the outline now. Click one to change it or switch it off.'
    'maybe' = 'Plain now, but they have some dark parts that might vanish on black. Click one and pick On if it needs it.'
    'mine' = 'Logos you have set yourself.'
    'all' = 'Every logo. Click one to change it.'
}
function Show-View {
    $it = $ui.Views.SelectedItem; if ($null -eq $it) { return }
    $key = [string]$it.Tag
    $script:Shown = @(Get-View $key | Sort-Object @{ Expression = { -not $_.On } }, @{ Expression = { -$_.Score } }, Name)
    $ui.Head.Text = ([string]$it.Content).Trim() -replace '\s+\(\d+.*$', ''
    $ui.Sub.Text = $(if ($script:Subs.ContainsKey($key)) { $script:Subs[$key] } else { 'Click a logo to change it.' })
    $ui.Cards.Children.Clear(); $script:CardOf = @{}
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    $i = 0
    foreach ($lg in $script:Shown) {
        [void]$ui.Cards.Children.Add((New-Card $lg)); $i++
        if ($i % 30 -eq 0) { $win.Dispatcher.Invoke([action]{ }, [System.Windows.Threading.DispatcherPriority]::Background) }
    }
    $win.Cursor = $null
    $ui.Scroll.ScrollToTop()
}
function Fill-Views([string]$keep) {
    $script:Logos = @(Get-LgLogos)
    $ui.Views.Items.Clear()
    $add = {
        param($label, $tag)
        $li = New-Object System.Windows.Controls.ListBoxItem
        $li.Content = $label; $li.Tag = $tag; $li.Padding = (New-Object System.Windows.Thickness(8, 6, 8, 6))
        [void]$ui.Views.Items.Add($li)
    }
    $c = { param($k) @(Get-View $k).Count }
    & $add ('Outlined now  (' + (& $c 'on') + ')') 'on'
    & $add ('Worth a look  (' + (& $c 'maybe') + ')') 'maybe'
    & $add ('Your picks  (' + (& $c 'mine') + ')') 'mine'
    & $add ('All logos  (' + $script:Logos.Count + ')') 'all'
    foreach ($grp in @($script:Logos | Group-Object Console | Sort-Object Name)) {
        $o = @($grp.Group | Where-Object { $_.On }).Count
        & $add ('   ' + $grp.Name + '  (' + $grp.Count + $(if ($o -gt 0) { ', ' + $o + ' outlined' } else { '' }) + ')') ('sys:' + $grp.Name)
    }
    $pick = 0
    for ($i = 0; $i -lt $ui.Views.Items.Count; $i++) { if ([string]$ui.Views.Items[$i].Tag -eq $keep) { $pick = $i } }
    $ui.Views.SelectedIndex = $pick
}
$ui.Views.Add_SelectionChanged({ Show-View })

# first open after an update: every logo is looked at once so the lists are right
$win.Add_ContentRendered({
    $S = Read-LogoGlowState $Ws
    if ($S.Ver -ne 'v4' -and $script:CodeOk) {
        $ui.Head.Text = 'Checking every logo once...'
        $ui.Sub.Text = 'This takes about a minute the first time. Logos the old glow changed are put back first.'
        $win.Cursor = [System.Windows.Input.Cursors]::Wait
        $win.Dispatcher.Invoke([action]{ }, [System.Windows.Threading.DispatcherPriority]::Background)
        try { $r = Sync-LogoGlow $Root $Ws; Write-LgLog ('first check: ' + $r.Message); $ui.Status.Text = $r.Message } catch { Write-LgLog ('first check failed: ' + $_.Exception.Message) }
        $win.Cursor = $null
    }
    if ($Open -ne '') {
        Fill-Views 'all'
        $lgO = $script:Logos | Where-Object { $_.Rel -eq $Open } | Select-Object -First 1
        if ($null -ne $lgO) {
            Open-Logo $lgO
            if ($script:CardOf.ContainsKey($lgO.Rel)) { $cO = $script:CardOf[$lgO.Rel]; Set-CardLook $cO $lgO; try { $cO.BringIntoView() } catch { } }
        }
    } else {
    Fill-Views 'on'
    }
    if (-not $script:CodeOk) { $ui.Status.Text = 'LogoGlow.cs could not load, so pictures cannot be changed here.' }
})
$ui.SSize.Value = 1.5; $ui.SStr.Value = 0.9; $ui.SSens.Value = 0.5
Update-GBar
Write-LgLog 'opened'
[void]$win.ShowDialog()
}
catch {
    Write-LgLog ('crashed: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
    try { [void][System.Windows.MessageBox]::Show('The Logo outlines window hit a problem: ' + $_.Exception.Message + "`n`nDetails are in _Wizard\Cache\logs\logo-glow.log", 'Logo outlines') } catch { }
}
