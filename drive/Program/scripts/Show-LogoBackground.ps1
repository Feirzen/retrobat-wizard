<#
    Show-LogoBackground.ps1 - the Logo backgrounds window.
    ---------------------------------------------------------------------------
    Steven, 2026-12-05: "the logos are straight blocks, so we'll have to remove
    backgrounds ... incorporate it into our glow editor ... default only looks
    at all the flash ones but optionally can search any game ... using the same
    controls as the glow editor. Don't change anything about how the current
    glow and outline editor works."

    So this is the Logo outlines window's twin: the same layout, look and
    controls, its own settings, and the outline window itself is untouched
    apart from one button that opens this one ("Remove backgrounds...").

    LEFT: Flash logos (the start), Background removed, Your picks, and a
         search box that looks through every game's logo on every shelf.
    MIDDLE: the logos as they look now, on a checkerboard so see-through shows.
    RIGHT: the editor, laid out like the outline one:
        Auto / On / Off       Auto = Flash logos on one plain colour only
        From the edges / That colour everywhere
        How much counts as background, Edge softness, Clean the edge
        Trim the empty space
        Click the big picture to take that area away too, right-click to keep
        it; Shift+click = that colour everywhere in the logo. (2026-12-05) A
        click only reaches as far as "Click reach" says (12% of the logo by
        default), so it stays near the mouse.
        Zoom (- / + / Fit, mouse wheel, middle-drag) and "Big editor" come from
        PreviewZoom.ps1, shared with Logo outlines.
        Save this logo / Use as default
    Added 2026-12-05 (Steven: "rotate the logos ... some are at an angle in a
    picture, and I want to be able to turn them so theyre flatter and then
    save them that way"):
        Turn: a slider (45 degrees either way), Turn 90 left / right,
        "Level it" (click two points along something that should be flat, like
        the bottom of the letters, and it turns to match) and Straight. Saved
        as rot= in the logo's settings, like everything else here.
    Added 2026-12-05 (Steven: "shift straight from background remover to the glow
    adder ... add a solid line around the edge ... choose the color or use a
    dropper ... a reset all button (with a confirmation) and an undo button"):
        Edge line: none / a solid line, thickness, colour (White, Black, any
        RRGGBB, or "Pick from logo" then click the picture)
        Undo (also Ctrl+Z): back one change at a time, up to 30
        Reset...: this logo, or every logo (asks first; the old settings file is
        kept in Backups\Archive)
        Save + open in Logo outlines: saves, then opens the outline window on
        this same logo
    Saving cuts the logo straight away (then puts its outline back on top if
    it has one) and writes Settings\logo-background.txt, which PLAY follows.

    Opened from the Logo outlines window or Buttons\Logo Backgrounds.bat.
    Log: _Wizard\Cache\logs\logo-background.log. ASCII ONLY, Windows PowerShell 5.1.
#>
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
$Ws   = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent      # _Wizard
$Root = Split-Path $Ws -Parent                                       # RetroBat
$LogFile = Join-Path $Ws 'Cache\logs\logo-background.log'
function Write-LbLog([string]$m) { try { Add-Content -LiteralPath $LogFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m) } catch { } }
. (Join-Path $PSScriptRoot 'LogoGlow.ps1')
. (Join-Path $PSScriptRoot 'LogoBackground.ps1')
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$IC = [System.Globalization.CultureInfo]::InvariantCulture

function Get-LbPicture([string]$Path, [int]$DecodeW) {
    $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
    $fs = [System.IO.File]::OpenRead($Path)
    try {
        $bmp.BeginInit(); $bmp.StreamSource = $fs
        if ($DecodeW -gt 0) { $bmp.DecodePixelWidth = $DecodeW }
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad; $bmp.EndInit(); $bmp.Freeze()
    } finally { $fs.Dispose() }
    return $bmp
}
function Get-LbPictureBytes([byte[]]$Bytes) {
    $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
    $ms = New-Object System.IO.MemoryStream(, $Bytes)
    try {
        $bmp.BeginInit(); $bmp.StreamSource = $ms
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad; $bmp.EndInit(); $bmp.Freeze()
    } finally { $ms.Dispose() }
    return $bmp
}

# every logo on every shelf, with what the remover does to it now
function Get-LbLogos {
    $state = Read-LogoBgState $Ws
    $rules = Read-LogoBgRules $Ws
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($f in @(Get-ChildItem -Path (Join-Path $Root 'roms\*\images\*-marquee.png') -File -ErrorAction SilentlyContinue | Sort-Object FullName)) {
        $sys = $f.Directory.Parent.Name
        $rel = $sys + '/images/' + $f.Name
        $st = $state[$rel]
        $ch = Get-LogoBgChoice $rules $rel
        $nm = $f.Name -replace '-marquee\.png$', ''
        $nm = $nm -replace '\s*\((USA|Europe|Japan|World|En|Rev|v\d)[^)]*\)', ''
        $out.Add([pscustomobject]@{
            Rel = $rel; Console = $sys; Live = $f.FullName; Name = $nm
            On = ($null -ne $st -and $st.Kind -eq 'bg'); Rule = $ch.Rule; Mine = $rules.Per.ContainsKey($rel.ToLowerInvariant())
        })
    }
    return $out
}

try {
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Logo backgrounds" Width="1440" Height="860" WindowStartupLocation="CenterScreen"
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
    <Style x:Key="Ic" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="Foreground" Value="#E5B83B"/>
      <Setter Property="Margin" Value="0,0,7,0"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="IcSm" TargetType="TextBlock" BasedOn="{StaticResource Ic}">
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Foreground" Value="#B9BCCB"/>
      <Setter Property="Margin" Value="0,0,6,0"/>
    </Style>
    <Style x:Key="IcOnly" TargetType="TextBlock" BasedOn="{StaticResource Ic}">
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Foreground" Value="#F2F2F5"/>
      <Setter Property="Margin" Value="0"/>
    </Style>
    <Style x:Key="Sec" TargetType="TextBlock">
      <Setter Property="FontSize" Value="14.5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#E8E9EE"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="TB" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Padding" Value="7,4"/>
      <Setter Property="Margin" Value="1,0"/>
      <Setter Property="MinWidth" Value="28"/>
    </Style>
    <Style x:Key="SecBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#E8E9EE"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,8,0,2"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="#232633" CornerRadius="8" Padding="10,7">
              <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#2C3040"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Lbl" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#9A9DAD"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Margin" Value="0,12,0,3"/>
    </Style>
    <DrawingBrush x:Key="Checks" TileMode="Tile" Viewport="0,0,16,16" ViewportUnits="Absolute">
      <DrawingBrush.Drawing>
        <DrawingGroup>
          <GeometryDrawing Brush="#2B2E38" Geometry="M0,0 H2 V2 H0Z"/>
          <GeometryDrawing Brush="#1D1F27" Geometry="M0,0 H1 V1 H0Z M1,1 H2 V2 H1Z"/>
        </DrawingGroup>
      </DrawingBrush.Drawing>
    </DrawingBrush>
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
      <TextBlock DockPanel.Dock="Top" Text="Logo backgrounds" FontSize="20" FontWeight="SemiBold" Margin="2,0,0,4"/>
      <TextBlock DockPanel.Dock="Top" Text="Takes the plain block off a logo so it sits on black like a real logo." Foreground="#9A9DAD" FontSize="12" TextWrapping="Wrap" Margin="2,0,0,10"/>
      <TextBox x:Name="Search" DockPanel.Dock="Top" Margin="0,0,0,4" Padding="8,6" FontSize="13.5" Background="#1C1F29" Foreground="#E8E9EE" BorderBrush="#2C3040" CaretBrush="#E8E9EE" ToolTip="Type part of any game's name to find its logo on any shelf."/>
      <TextBlock DockPanel.Dock="Top" Text="Search every game (any shelf)" Foreground="#6F7385" FontSize="11.5" Margin="2,0,0,10"/>
      <Button x:Name="AllNowBtn" DockPanel.Dock="Bottom" Content="Apply to all logos now" Margin="0,10,0,0" ToolTip="Does now what PLAY does anyway: logos you set yourself keep exactly what you chose; Flash logos on one plain colour get the default."/>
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

    <Border Grid.Column="4" Background="#1C1F29" BorderBrush="#2C3040" BorderThickness="1" CornerRadius="12" Padding="14">
      <DockPanel>
        <TextBlock x:Name="EdName" DockPanel.Dock="Top" Text="Pick a logo" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="EdInfo" DockPanel.Dock="Top" Text="" Foreground="#9A9DAD" FontSize="12" TextWrapping="Wrap" Margin="0,2,0,8"/>
        <StackPanel x:Name="PrevHolder" DockPanel.Dock="Top">
          <Border x:Name="PrevBox" Background="{StaticResource Checks}" CornerRadius="8" Height="200" Padding="10" ClipToBounds="True">
            <Grid>
            <ScrollViewer x:Name="PrevScroll" HorizontalScrollBarVisibility="Disabled" VerticalScrollBarVisibility="Disabled" Focusable="False">
              <Grid>
                <Image x:Name="Prev" Stretch="Fill" HorizontalAlignment="Center" VerticalAlignment="Center" Cursor="Cross"/>
                <Canvas x:Name="Ovl" IsHitTestVisible="False" HorizontalAlignment="Center" VerticalAlignment="Center" Width="{Binding ActualWidth, ElementName=Prev}" Height="{Binding ActualHeight, ElementName=Prev}">
                  <Polygon x:Name="OvlShape" Stroke="#FFE5B83B" StrokeThickness="2" StrokeDashArray="4 2" Fill="#40FF5A5A"/>
                </Canvas>
              </Grid>
            </ScrollViewer>
            <Border x:Name="ToolBar" HorizontalAlignment="Left" VerticalAlignment="Top" Background="#E615171E" BorderBrush="#3A3F52" BorderThickness="1" CornerRadius="9" Padding="3">
              <StackPanel Orientation="Horizontal">
                <Button x:Name="TDel" Style="{StaticResource TB}" ToolTip="Take away: what the left button does removes"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE75C;" Foreground="#FF8A7A"/></Button>
                <Button x:Name="TRes" Style="{StaticResource TB}" ToolTip="Bring back: what the left button does brings the original back"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE73E;" Foreground="#8FE08A"/></Button>
                <Rectangle Width="1" Fill="#3A3F52" Margin="3,3"/>
                <Button x:Name="TClick" Style="{StaticResource TB}" ToolTip="Click: the area of one colour under the mouse (Shift = that colour everywhere)"><Ellipse Width="8" Height="8" Fill="#F2F2F5" Margin="3,0"/></Button>
                <Button x:Name="TBox" Style="{StaticResource TB}" ToolTip="Box: drag a box"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE739;"/></Button>
                <Button x:Name="TDraw" Style="{StaticResource TB}" ToolTip="Draw: hold the left button and draw around anything, then let go"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE70F;"/></Button>
                <Button x:Name="TOut" Style="{StaticResource TB}" ToolTip="Outside: a box or drawing that takes away works on everything OUTSIDE it (draw around the logo to clear the rest)"><TextBlock Text="Out" FontSize="11.5"/></Button>
              </StackPanel>
            </Border>
            </Grid>
          </Border>
          <DockPanel x:Name="ZoomRow" Margin="0,6,0,0" LastChildFill="False">
            <Button x:Name="ZoomOut" Padding="8,3" ToolTip="Zoom out (or the mouse wheel)"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE71F;"/></Button>
            <TextBlock x:Name="ZoomLbl" Text="100%" Width="44" TextAlignment="Center" VerticalAlignment="Center" Foreground="#9A9DAD" FontSize="12"/>
            <Button x:Name="ZoomIn" Padding="8,3" ToolTip="Zoom in (or the mouse wheel; drag with the middle button to move around)"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE8A3;"/></Button>
            <Button x:Name="ZoomFit" Padding="8,3" Margin="4,0,0,0" ToolTip="Fit the whole logo"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE9A6;"/></Button>
            <Button x:Name="BigBtn" DockPanel.Dock="Right" Padding="10,3" FontSize="12.5" ToolTip="Big editor: the logo fills the left of the window, the tools the right (Esc to go back)"/>
          </DockPanel>
          <DockPanel Margin="0,6,0,0" LastChildFill="False">
            <CheckBox x:Name="Orig" DockPanel.Dock="Left" Margin="0,0,12,0" ToolTip="Show the logo as it came"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE8B9;"/><TextBlock Text="Original" FontSize="12"/></StackPanel></CheckBox>
            <CheckBox x:Name="OnBlack" DockPanel.Dock="Left" ToolTip="Show it on black, like RetroBat does"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE706;"/><TextBlock Text="On black" FontSize="12"/></StackPanel></CheckBox>
            <TextBlock DockPanel.Dock="Right" Text="left: tool  |  right-drag: move  |  wheel: zoom" Foreground="#9A9DAD" FontSize="11.5" VerticalAlignment="Center"/>
          </DockPanel>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom">
          <TextBlock x:Name="Status" Text="" Foreground="#E5B83B" FontSize="12.5" TextWrapping="Wrap" Margin="0,6,0,6"/>
          <DockPanel LastChildFill="False">
            <Button x:Name="UndoBtn" DockPanel.Dock="Left" IsEnabled="False" Margin="0,0,6,0" Padding="10,6" ToolTip="Undo: back one change (Ctrl+Z). Up to 30 changes on this logo.">
              <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ic}" Text="&#xE7A7;"/><TextBlock Text="Undo"/></StackPanel></Button>
            <Button x:Name="ResetBtn" DockPanel.Dock="Left" Margin="0,0,6,0" Padding="10,6" ToolTip="Reset: forget the settings for this logo, or for every logo. Asks first.">
              <TextBlock Style="{StaticResource IcOnly}" Text="&#xE72C;"/></Button>
            <Button x:Name="DefBtn" DockPanel.Dock="Left" IsEnabled="False" Padding="10,6" ToolTip="Use as default: these settings (without the clicks, turn or position) for every logo you haven't set yourself.">
              <TextBlock Style="{StaticResource IcOnly}" Text="&#xE718;"/></Button>
            <Button x:Name="SaveBtn" DockPanel.Dock="Right" Background="#3B5A3A" FontWeight="SemiBold" IsEnabled="False" Padding="12,6" ToolTip="Save this logo. You can keep editing after; it always works from the original.">
              <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ic}" Text="&#xE74E;" Foreground="#CFF5C8"/><TextBlock Text="Save"/></StackPanel></Button>
            <Button x:Name="GlowBtn" DockPanel.Dock="Right" IsEnabled="False" Margin="0,0,6,0" Padding="10,6" ToolTip="Saves this logo, then opens the Logo outlines window on it, to add an outline or glow on top.">
              <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ic}" Text="&#xE706;"/><TextBlock Text="Outline"/></StackPanel></Button>
          </DockPanel>
        </StackPanel>
        <ScrollViewer x:Name="ToolScroll" VerticalScrollBarVisibility="Auto" Margin="0,8,0,0">
        <StackPanel x:Name="ToolStack" Margin="0,0,6,0">

          <Button x:Name="HdBg" Style="{StaticResource SecBtn}" Tag="BdBg">
            <DockPanel><TextBlock x:Name="ChBg" DockPanel.Dock="Right" Style="{StaticResource IcSm}" Text="&#xE70D;"/><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ic}" Text="&#xE75C;"/><TextBlock Style="{StaticResource Sec}" Text="Background"/></StackPanel></DockPanel></Button>
          <StackPanel x:Name="BdBg" Margin="4,2,0,6">
            <DockPanel Margin="0,2,0,0">
              <TextBlock Text="This logo" Width="92" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="RAuto" GroupName="rule" Margin="0,0,12,0" ToolTip="Auto: Flash logos on one plain colour lose it by themselves."><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE945;"/><TextBlock Text="Auto"/></StackPanel></RadioButton>
                <RadioButton x:Name="ROn" GroupName="rule" Margin="0,0,12,0" ToolTip="On: use these settings."><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE73E;"/><TextBlock Text="On"/></StackPanel></RadioButton>
                <RadioButton x:Name="ROff" GroupName="rule" ToolTip="Off: the logo as it came."><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE711;"/><TextBlock Text="Off"/></StackPanel></RadioButton>
              </StackPanel>
            </DockPanel>
            <DockPanel Margin="0,8,0,0">
              <TextBlock Text="Take off" Width="92" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="MEdge" GroupName="mode" Margin="0,0,12,0" ToolTip="Only background that touches the edge of the picture. The inside of letters stays."><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE7A8;"/><TextBlock Text="From the edges"/></StackPanel></RadioButton>
                <RadioButton x:Name="MAll" GroupName="mode" Margin="0,0,12,0" ToolTip="That colour everywhere, holes inside letters too."><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE8B3;"/><TextBlock Text="Everywhere"/></StackPanel></RadioButton>
                <RadioButton x:Name="MNone" GroupName="mode" ToolTip="No automatic cut: only your boxes, drawings and clicks."><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE711;"/><TextBlock Text="Nothing"/></StackPanel></RadioButton>
              </StackPanel>
            </DockPanel>
            <Grid Margin="0,8,0,0" ToolTip="How much of the background the first, automatic cut takes. Your clicks have their own strength below.">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="40"/></Grid.ColumnDefinitions>
              <TextBlock Text="Auto strength" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <Slider x:Name="STol" Grid.Column="1" Minimum="0.02" Maximum="0.6" SmallChange="0.01" LargeChange="0.05" IsSnapToTickEnabled="True" TickFrequency="0.01" VerticalAlignment="Center"/>
              <TextBlock x:Name="LTol" Grid.Column="2" Text="" Foreground="#E8E9EE" FontSize="12.5" TextAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
          </StackPanel>

          <Button x:Name="HdClk" Style="{StaticResource SecBtn}" Tag="BdClk">
            <DockPanel><TextBlock x:Name="ChClk" DockPanel.Dock="Right" Style="{StaticResource IcSm}" Text="&#xE70D;"/><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ic}" Text="&#xE70F;"/><TextBlock Style="{StaticResource Sec}" Text="Your clicks"/><TextBlock x:Name="Clicks" Text="" Foreground="#9A9DAD" FontSize="12" Margin="10,0,0,0" VerticalAlignment="Center"/></StackPanel></DockPanel></Button>
          <StackPanel x:Name="BdClk" Margin="4,2,0,6">
            <Grid Margin="0,2,0,0" ToolTip="How much a click takes away (or keeps). Only your clicks, the automatic cut keeps its own strength.">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="40"/></Grid.ColumnDefinitions>
              <TextBlock Text="Strength" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <Slider x:Name="SCTol" Grid.Column="1" Minimum="0.02" Maximum="0.6" SmallChange="0.01" LargeChange="0.05" IsSnapToTickEnabled="True" TickFrequency="0.01" VerticalAlignment="Center"/>
              <TextBlock x:Name="LCTol" Grid.Column="2" Text="" Foreground="#E8E9EE" FontSize="12.5" TextAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
            <Grid Margin="0,8,0,0" ToolTip="How far a new click may spread from the mouse. Far right = the whole connected area.">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="40"/></Grid.ColumnDefinitions>
              <TextBlock Text="Reach" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <Slider x:Name="SReach" Grid.Column="1" Minimum="0.02" Maximum="1" SmallChange="0.01" LargeChange="0.05" IsSnapToTickEnabled="True" TickFrequency="0.01" VerticalAlignment="Center"/>
              <TextBlock x:Name="LReach" Grid.Column="2" Text="" Foreground="#E8E9EE" FontSize="12.5" TextAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
            <WrapPanel Margin="0,8,0,0">
              <Button x:Name="ClearBtn" Padding="10,4" FontSize="12.5" Margin="0,0,6,0" ToolTip="Forget every click on this logo">
                <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE74D;"/><TextBlock Text="Clear clicks"/></StackPanel></Button>
              <Button x:Name="ClearShp" Padding="10,4" FontSize="12.5" ToolTip="Forget every box and drawing on this logo">
                <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE739;"/><TextBlock x:Name="ShpCount" Text="Clear shapes"/></StackPanel></Button>
            </WrapPanel>
          </StackPanel>

          <Button x:Name="HdTurn" Style="{StaticResource SecBtn}" Tag="BdTurn">
            <DockPanel><TextBlock x:Name="ChTurn" DockPanel.Dock="Right" Style="{StaticResource IcSm}" Text="&#xE76C;"/><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ic}" Text="&#xE7AD;"/><TextBlock Style="{StaticResource Sec}" Text="Turn and position"/><TextBlock x:Name="LTurnSum" Text="" Foreground="#9A9DAD" FontSize="12" Margin="10,0,0,0" VerticalAlignment="Center"/></StackPanel></DockPanel></Button>
          <StackPanel x:Name="BdTurn" Margin="4,2,0,6" Visibility="Collapsed">
            <Grid Margin="0,2,0,0" ToolTip="Turn the logo. Right = clockwise.">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="40"/></Grid.ColumnDefinitions>
              <TextBlock Text="Turn" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <Slider x:Name="SRot" Grid.Column="1" Minimum="-45" Maximum="45" SmallChange="0.5" LargeChange="5" IsSnapToTickEnabled="True" TickFrequency="0.5" VerticalAlignment="Center"/>
              <TextBlock x:Name="LRot" Grid.Column="2" Text="" Foreground="#E8E9EE" FontSize="12.5" TextAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
            <WrapPanel Margin="0,6,0,0">
              <Button x:Name="RotLevel" Padding="10,4" FontSize="12.5" Margin="0,0,6,4" ToolTip="Level it: then click two points on the big picture along something that should be flat (the bottom of the letters). The logo turns to match."/>
              <Button x:Name="RotL" Padding="9,4" Margin="0,0,6,4" ToolTip="Turn 90 degrees left">
                <TextBlock Style="{StaticResource IcOnly}" Text="&#xE7AD;" RenderTransformOrigin="0.5,0.5"><TextBlock.RenderTransform><ScaleTransform ScaleX="-1"/></TextBlock.RenderTransform></TextBlock></Button>
              <Button x:Name="RotR" Padding="9,4" Margin="0,0,6,4" ToolTip="Turn 90 degrees right"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE7AD;"/></Button>
              <Button x:Name="Rot0" Padding="9,4" Margin="0,0,6,4" ToolTip="Straight: no turn"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE72C;"/></Button>
            </WrapPanel>
            <WrapPanel Margin="0,4,0,0">
              <CheckBox x:Name="CenterChk" Margin="0,0,10,4" VerticalAlignment="Center" ToolTip="Put the logo in the middle of its picture (by its solid part)."><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE73F;"/><TextBlock Text="Center"/></StackPanel></CheckBox>
              <Button x:Name="NudgeL" Padding="7,3" Margin="0,0,3,4" ToolTip="Move left a little"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE76B;"/></Button>
              <Button x:Name="NudgeU" Padding="7,3" Margin="0,0,3,4" ToolTip="Move up a little"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE70E;"/></Button>
              <Button x:Name="NudgeD" Padding="7,3" Margin="0,0,3,4" ToolTip="Move down a little"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE70D;"/></Button>
              <Button x:Name="NudgeR" Padding="7,3" Margin="0,0,6,4" ToolTip="Move right a little"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE76C;"/></Button>
              <Button x:Name="PosReset" Padding="7,3" Margin="0,0,0,4" ToolTip="Undo the moves"><TextBlock Style="{StaticResource IcOnly}" Text="&#xE72C;"/></Button>
            </WrapPanel>
            <TextBlock x:Name="LPos" Text="" Foreground="#9A9DAD" FontSize="12"/>
          </StackPanel>

          <Button x:Name="HdEdge" Style="{StaticResource SecBtn}" Tag="BdEdge">
            <DockPanel><TextBlock x:Name="ChEdge" DockPanel.Dock="Right" Style="{StaticResource IcSm}" Text="&#xE76C;"/><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ic}" Text="&#xE7E6;"/><TextBlock Style="{StaticResource Sec}" Text="Edge and line"/></StackPanel></DockPanel></Button>
          <StackPanel x:Name="BdEdge" Margin="4,2,0,6" Visibility="Collapsed">
            <Grid Margin="0,2,0,0" ToolTip="How soft the cut edge is">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="40"/></Grid.ColumnDefinitions>
              <TextBlock Text="Softness" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <Slider x:Name="SSoft" Grid.Column="1" Minimum="0" Maximum="1" SmallChange="0.05" LargeChange="0.1" IsSnapToTickEnabled="True" TickFrequency="0.05" VerticalAlignment="Center"/>
              <TextBlock x:Name="LSoft" Grid.Column="2" Text="" Foreground="#E8E9EE" FontSize="12.5" TextAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
            <Grid Margin="0,8,0,0" ToolTip="How hard leftover background tint is pulled out of the edge">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="40"/></Grid.ColumnDefinitions>
              <TextBlock Text="Clean edge" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <Slider x:Name="SClean" Grid.Column="1" Minimum="0" Maximum="1" SmallChange="0.05" LargeChange="0.1" IsSnapToTickEnabled="True" TickFrequency="0.05" VerticalAlignment="Center"/>
              <TextBlock x:Name="LClean" Grid.Column="2" Text="" Foreground="#E8E9EE" FontSize="12.5" TextAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
            <CheckBox x:Name="Crop" Margin="0,8,0,0" ToolTip="Trim the empty space around the logo"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE7A8;"/><TextBlock Text="Trim the empty space"/></StackPanel></CheckBox>
            <DockPanel Margin="0,10,0,0">
              <TextBlock Text="Line" Width="92" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="LnOff" GroupName="line" Margin="0,0,12,0"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE711;"/><TextBlock Text="None"/></StackPanel></RadioButton>
                <RadioButton x:Name="LnOn" GroupName="line" ToolTip="A clean border that covers a rough cut"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource IcSm}" Text="&#xE7E6;"/><TextBlock Text="Solid line"/></StackPanel></RadioButton>
              </StackPanel>
            </DockPanel>
            <Grid Margin="0,8,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/><ColumnDefinition Width="40"/></Grid.ColumnDefinitions>
              <TextBlock Text="Thickness" Foreground="#9A9DAD" FontSize="12.5" VerticalAlignment="Center"/>
              <Slider x:Name="SLw" Grid.Column="1" Minimum="0.5" Maximum="12" SmallChange="0.5" LargeChange="1" IsSnapToTickEnabled="True" TickFrequency="0.5" VerticalAlignment="Center"/>
              <TextBlock x:Name="LLw" Grid.Column="2" Text="" Foreground="#E8E9EE" FontSize="12.5" TextAlignment="Right" VerticalAlignment="Center"/>
            </Grid>
            <WrapPanel Margin="0,8,0,0">
              <Border x:Name="Swatch" Width="28" Height="28" CornerRadius="7" BorderBrush="#5A6075" BorderThickness="1" Background="#FFFFFF" VerticalAlignment="Center" Margin="0,0,0,4"/>
              <TextBox x:Name="Hex" Width="74" Margin="8,0,8,4" Padding="6,4" FontSize="13" Background="#15171E" Foreground="#E8E9EE" BorderBrush="#2C3040" CaretBrush="#E8E9EE" VerticalAlignment="Center" MaxLength="7" ToolTip="Any colour as RRGGBB, e.g. FFD45A"/>
              <Button x:Name="CWhite" Padding="8,4" Margin="0,0,6,4" ToolTip="White"><Border Width="16" Height="16" CornerRadius="4" Background="#FFFFFF"/></Button>
              <Button x:Name="CBlack" Padding="8,4" Margin="0,0,6,4" ToolTip="Black"><Border Width="16" Height="16" CornerRadius="4" Background="#000000" BorderBrush="#5A6075" BorderThickness="1"/></Button>
              <Button x:Name="Dropper" Padding="10,4" FontSize="12.5" Margin="0,0,0,4" ToolTip="Pick a colour from the logo: then click anywhere on the big picture."/>
            </WrapPanel>
          </StackPanel>
        </StackPanel>
        </ScrollViewer>
      </DockPanel>
    </Border>
  </Grid>
</Window>
'@
$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
try {
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($win.Width -gt ($wa.Width - 16)) { $win.Width = $wa.Width - 16 }
    if ($win.Height -gt ($wa.Height - 16)) { $win.Height = $wa.Height - 16 }
} catch { }
$ui = @{}
foreach ($n in @('Search', 'AllNowBtn', 'Views', 'Head', 'Sub', 'Scroll', 'Cards', 'EdName', 'EdInfo', 'Status', 'SaveBtn', 'DefBtn', 'PrevBox', 'Prev', 'Orig', 'OnBlack',
                 'RAuto', 'ROn', 'ROff', 'MEdge', 'MAll', 'LTol', 'STol', 'LSoft', 'SSoft', 'LClean', 'SClean', 'ClearBtn', 'Clicks', 'Crop',
                 'LnOff', 'LnOn', 'LLw', 'SLw', 'Swatch', 'Hex', 'CWhite', 'CBlack', 'Dropper', 'UndoBtn', 'ResetBtn', 'GlowBtn',
                 'MainGrid', 'PrevScroll', 'ZoomOut', 'ZoomIn', 'ZoomFit', 'ZoomLbl', 'BigBtn', 'LReach', 'SReach', 'LRot', 'SRot', 'RotLevel', 'RotL', 'RotR', 'Rot0',
                 'ZoomRow', 'ToolScroll', 'ToolStack', 'SCTol', 'LCTol', 'LTurnSum', 'PrevHolder', 'Ovl', 'OvlShape', 'ToolBar', 'TDel', 'TRes', 'TClick', 'TBox', 'TDraw', 'TOut', 'MNone', 'ClearShp', 'ShpCount', 'LPos', 'CenterChk', 'NudgeL', 'NudgeR', 'NudgeU', 'NudgeD', 'PosReset')) { $ui[$n] = $win.FindName($n) }
$bc = New-Object System.Windows.Media.BrushConverter
function Get-Brush([string]$hex) { return $bc.ConvertFromString($hex) }
$script:Checks = $win.FindResource('Checks')
# (2026-12-05) a button's look: an icon (Segoe icon font, on every Windows 10 and 11) and a word
$script:IconFont = New-Object System.Windows.Media.FontFamily('Segoe Fluent Icons, Segoe MDL2 Assets')
function New-IconContent([int]$glyph, [string]$text) {
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
    $ic = New-Object System.Windows.Controls.TextBlock; $ic.Text = [string][char]$glyph; $ic.FontFamily = $script:IconFont; $ic.FontSize = 13
    $ic.Foreground = Get-Brush '#B9BCCB'; $ic.Margin = (New-Object System.Windows.Thickness(0, 0, 6, 0)); $ic.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($ic)
    $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = $text; $tb.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($tb)
    return $sp
}
$ui.Dropper.Content = New-IconContent 0xE790 'Pick from logo'
$ui.RotLevel.Content = New-IconContent 0xED5E 'Level it'
# (2026-12-05) zoom and the big editor, shared with Logo outlines
. (Join-Path $PSScriptRoot 'PreviewZoom.ps1')
$script:ZmRightPan = $true      # right button drags the picture here (left is the tool)
Enable-PreviewZoom $win $ui
function Update-ReachLabel { $v = [double]$ui.SReach.Value; $ui.LReach.Text = $(if ($v -ge 0.99) { 'all' } else { ([int]($v * 100)).ToString() + '%' }) }
# (2026-12-06) the section headers open and close their section
foreach ($hd in @('HdBg', 'HdClk', 'HdTurn', 'HdEdge')) {
    $win.FindName($hd).Add_Click({
        param($s, $e)
        $tag = [string]$s.Tag
        $body = $win.FindName($tag); $chev = $win.FindName('Ch' + $tag.Substring(2))
        $open = ($body.Visibility -ne 'Visible')
        $body.Visibility = $(if ($open) { 'Visible' } else { 'Collapsed' })
        if ($null -ne $chev) { $chev.Text = [string][char]$(if ($open) { 0xE70D } else { 0xE76C }) }
    })
}
$ui.SReach.Add_ValueChanged({ Update-ReachLabel })

$script:Logos = @(); $script:Shown = @(); $script:CardOf = @{}
$script:Cur = $null          # @{ Logo; Src; Rule; Opts }
$script:Loading = $false
$script:CodeOk = $false
try { $script:CodeOk = Initialize-LogoBgCode } catch { Write-LbLog ('LogoBackground.cs did not load: ' + $_.Exception.Message) }

# ---------- the editor ----------
function Get-EdOpts {
    $o = [LogoBgOpts]::Parse($script:Cur.Opts)
    $o.Fill = $(if ($ui.MAll.IsChecked) { 'all' } elseif ($ui.MNone.IsChecked) { 'none' } else { 'edges' })
    $o.Tol = [double]$ui.STol.Value; $o.CTol = [double]$ui.SCTol.Value; $o.Soft = [double]$ui.SSoft.Value; $o.Clean = [double]$ui.SClean.Value
    $o.Crop = [bool]$ui.Crop.IsChecked
    $o.Rot = 90 * $script:RotQ + [double]$ui.SRot.Value      # Parse/ToString keep it between -180 and 180
    $o.Center = [bool]$ui.CenterChk.IsChecked                # mx / my come along from $script:Cur.Opts (the arrows change them)
    $o = [LogoBgOpts]::Parse($o.ToString())
    $o.Line = [bool]$ui.LnOn.IsChecked; $o.Lw = [double]$ui.SLw.Value
    $hx = ([string]$ui.Hex.Text).Trim().TrimStart('#').ToUpperInvariant()
    if ($hx -match '^[0-9A-F]{6}$') { $o.Lc = $hx }
    return $o.ToString()
}
function Get-EdRule { if ($ui.ROn.IsChecked) { return 'on' } elseif ($ui.ROff.IsChecked) { return 'off' } else { return 'auto' } }
function Update-EdLabels {
    # (2026-12-06) short values beside each slider; the words are in front of it
    $ui.LTol.Text = ([int]([double]$ui.STol.Value * 100)).ToString()
    $ui.LCTol.Text = ([int]([double]$ui.SCTol.Value * 100)).ToString()
    $ui.LSoft.Text = ([int]([double]$ui.SSoft.Value * 100)).ToString() + '%'
    $ui.LClean.Text = ([int]([double]$ui.SClean.Value * 100)).ToString() + '%'
    $ui.LLw.Text = ([double]$ui.SLw.Value).ToString('0.#', $IC)
    $rt = 90 * $script:RotQ + [double]$ui.SRot.Value
    $rt = (($rt % 360) + 540) % 360 - 180
    $ui.LRot.Text = $(if ([Math]::Abs($rt) -lt 0.01) { '0' } else { $rt.ToString('0.#', $IC) })
    $bits = @()
    if ([Math]::Abs($rt) -ge 0.01) { $bits += ([Math]::Abs($rt)).ToString('0.#', $IC) + ' deg ' + $(if ($rt -gt 0) { 'right' } else { 'left' }) }
    $po = $(if ($null -ne $script:Cur) { [LogoBgOpts]::Parse($script:Cur.Opts) } else { $null })
    $pos = @()
    if ($null -ne $po) {
        if ([bool]$ui.CenterChk.IsChecked) { $pos += 'centered' }
        if ($po.Mx -ne 0) { $pos += ([Math]::Abs([Math]::Round($po.Mx * 100))).ToString() + '% ' + $(if ($po.Mx -gt 0) { 'right' } else { 'left' }) }
        if ($po.My -ne 0) { $pos += ([Math]::Abs([Math]::Round($po.My * 100))).ToString() + '% ' + $(if ($po.My -gt 0) { 'down' } else { 'up' }) }
    }
    $ui.LPos.Text = 'Position: ' + $(if ($pos.Count -gt 0) { $pos -join ', ' } else { 'as cut' })
    $ui.LTurnSum.Text = (@($bits) + @($pos)) -join ', '
    $hx = ([string]$ui.Hex.Text).Trim().TrimStart('#')
    if ($hx -match '^[0-9A-Fa-f]{6}$') { try { $ui.Swatch.Background = Get-Brush ('#' + $hx) } catch { } }
    $n = 0; $ns = 0
    if ($null -ne $script:Cur) {
        $po2 = [LogoBgOpts]::Parse($script:Cur.Opts)
        $nc = @($po2.Shp | Where-Object { [string]$_.Kind -eq 'c' }).Count
        $n = $po2.Pts.Count + $nc; $ns = $po2.Shp.Count - $nc
    }
    $ui.Clicks.Text = $(if ($n -gt 0) { $n.ToString() } else { '' })
    $ui.ShpCount.Text = 'Clear shapes' + $(if ($ns -gt 0) { ' (' + $ns + ')' } else { '' })
}
$script:PrevCut = $false
$script:PrevBytes = $null
$script:RotQ = 0             # quarter turns; the slider adds the fine turn
$script:Leveling = $false; $script:LevelP1 = $null

# ---------- undo: every change on this logo, newest last (2026-12-05) ----------
$script:Hist = New-Object System.Collections.Generic.List[string]
$script:LastSnap = $null; $script:Undoing = $false
function Push-EdUndo([string]$rule, [string]$opts) {
    $snap = $rule + '|' + $opts
    if ($null -ne $script:LastSnap -and $snap -ne $script:LastSnap -and -not $script:Undoing) {
        $script:Hist.Add($script:LastSnap)
        while ($script:Hist.Count -gt 30) { $script:Hist.RemoveAt(0) }
    }
    $script:LastSnap = $snap
    $ui.UndoBtn.IsEnabled = ($script:Hist.Count -gt 0)
}
function Set-EdControls([string]$rule, [string]$opts) {
    $o = [LogoBgOpts]::Parse($opts)
    $script:Loading = $true
    $ui.RAuto.IsChecked = ($rule -eq 'auto'); $ui.ROn.IsChecked = ($rule -eq 'on'); $ui.ROff.IsChecked = ($rule -eq 'off')
    $ui.MEdge.IsChecked = ($o.Fill -eq 'edges'); $ui.MAll.IsChecked = ($o.Fill -eq 'all'); $ui.MNone.IsChecked = ($o.Fill -eq 'none')
    $ui.STol.Value = $o.Tol; $ui.SCTol.Value = $(if ($o.CTol -ge 0) { $o.CTol } else { $o.Tol }); $ui.SSoft.Value = $o.Soft; $ui.SClean.Value = $o.Clean; $ui.Crop.IsChecked = $o.Crop
    $ui.LnOn.IsChecked = $o.Line; $ui.LnOff.IsChecked = (-not $o.Line); $ui.SLw.Value = $o.Lw; $ui.Hex.Text = $o.Lc
    $ui.CenterChk.IsChecked = $o.Center
    $q = [int][Math]::Round($o.Rot / 90); $script:RotQ = $q; $ui.SRot.Value = [Math]::Max(-45, [Math]::Min(45, $o.Rot - 90 * $q))
    $script:Loading = $false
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

function Update-Preview {
    if ($null -eq $script:Cur -or $script:Loading) { return }
    $script:Cur.Opts = Get-EdOpts
    $rule = Get-EdRule
    Update-EdLabels
    Push-EdUndo $rule $script:Cur.Opts
    $ui.PrevBox.Background = $(if ($ui.OnBlack.IsChecked) { Get-Brush '#000000' } else { $script:Checks })
    $src = $script:Cur.Src
    $show = ($rule -eq 'on')
    $note = ''
    try {
        if ($rule -eq 'auto') {
            $sc = [LogoBackground]::Score($src)
            $flash = Test-LogoBgAutoSystem $script:Cur.Logo.Rel
            $show = ($flash -and $sc -ge $script:LbAutoScore)
            $note = $(if ($sc -lt 0) { 'Auto: already see-through, nothing to take off.' } elseif (-not $flash) { 'Auto: only Flash logos are done by themselves. Pick On to do this one.' } elseif ($show) { 'Auto: one plain colour behind it, so it comes off.' } else { 'Auto: the background is not one plain colour, so it stays. Pick On to try anyway.' })
        }
        elseif ($rule -eq 'off') { $note = 'Off: the original logo.' }
        else { $note = 'On.' }
        if ($ui.Orig.IsChecked -or -not $show) {
            $script:PrevBytes = [System.IO.File]::ReadAllBytes($src)
            $ui.Prev.Source = Get-LbPictureBytes $script:PrevBytes; $script:PrevCut = $false
        } else {
            $script:PrevBytes = [LogoBackground]::RenderPng($src, $script:Cur.Opts)
            $ui.Prev.Source = Get-LbPictureBytes $script:PrevBytes; $script:PrevCut = $true
        }
    } catch { $note = 'Could not draw this logo: ' + $_.Exception.Message }
    $ui.EdInfo.Text = $script:Cur.Logo.Console + '   ' + $note
}
$script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(220)
$script:Timer.Add_Tick({ $script:Timer.Stop(); Update-Preview })
function Request-Preview { if ($script:Loading) { return }; $script:Timer.Stop(); $script:Timer.Start() }

function Open-Logo($lg) {
    if (-not $script:CodeOk) { $ui.Status.Text = 'LogoBackground.cs is missing, so the editor cannot draw.'; return }
    $state = Read-LogoBgState $Ws
    $where = Get-LogoBgSource $Ws $lg.Rel $lg.Live $state[$lg.Rel]
    $rules = Read-LogoBgRules $Ws
    $ch = Get-LogoBgChoice $rules $lg.Rel
    $script:Cur = @{ Logo = $lg; Src = $where.Src; Rule = $ch.Rule; Opts = $ch.Opts }
    Set-EdControls $ch.Rule $ch.Opts
    $script:Loading = $true; $ui.Orig.IsChecked = $false; $script:Loading = $false
    $script:Hist.Clear(); $script:LastSnap = $null; $script:Dropping = $false; $ui.Dropper.Content = (New-IconContent 0xE790 'Pick from logo')
    $script:Leveling = $false; $script:LevelP1 = $null; $ui.RotLevel.Content = (New-IconContent 0xED5E 'Level it')
    $ui.EdName.Text = $lg.Name
    $ui.SaveBtn.IsEnabled = $true; $ui.DefBtn.IsEnabled = $true; $ui.GlowBtn.IsEnabled = $true
    $ui.Status.Text = ''
    Update-Preview
}

# a click on the big picture: take away (left) or keep (right) the area under it
$script:Dropping = $false
function Add-EdClick($e, [bool]$keep) {
    if ($null -eq $script:Cur -or $null -eq $ui.Prev.Source) { return }
    $p = $e.GetPosition($ui.Prev)
    if ($ui.Prev.ActualWidth -le 0 -or $ui.Prev.ActualHeight -le 0) { return }
    $nx = $p.X / $ui.Prev.ActualWidth; $ny = $p.Y / $ui.Prev.ActualHeight
    # (2026-12-05) "Level it": two clicks along something that should be flat
    if ($script:Leveling) {
        if ($null -eq $script:LevelP1) { $script:LevelP1 = $p; $ui.Status.Text = 'Now click a second point along the same line, a good way from the first.'; return }
        $dx = $p.X - $script:LevelP1.X; $dy = $p.Y - $script:LevelP1.Y
        $script:Leveling = $false; $script:LevelP1 = $null; $ui.RotLevel.Content = (New-IconContent 0xED5E 'Level it'); $ui.Prev.Cursor = [System.Windows.Input.Cursors]::Cross
        if ([Math]::Abs($dx) + [Math]::Abs($dy) -lt 8) { $ui.Status.Text = 'Those two points were too close together. Press Level it and try again.'; return }
        $ang = [Math]::Atan2($dy, $dx) * 180 / [Math]::PI
        if ($ang -gt 90) { $ang -= 180 } elseif ($ang -lt -90) { $ang += 180 }
        if ([Math]::Abs($ang) -gt 45) { $ang = $(if ($ang -gt 0) { $ang - 90 } else { $ang + 90 }) }   # a line that should be upright
        $o = [LogoBgOpts]::Parse((Get-EdOpts))
        $base = $(if ($script:PrevCut) { $o.Rot } else { 0 })
        $o.Rot = [Math]::Round(($base - $ang) * 2) / 2
        $o = [LogoBgOpts]::Parse($o.ToString())
        $script:Cur.Opts = $o.ToString()
        Set-EdControls 'on' $script:Cur.Opts
        $ui.Orig.IsChecked = $false
        Update-Preview
        $ui.Status.Text = 'Turned to level. Nudge it with the Turn slider if it needs it, then save.'
        return
    }
    # the colour dropper takes the colour under the click instead
    if ($script:Dropping) {
        $script:Dropping = $false; $ui.Dropper.Content = (New-IconContent 0xE790 'Pick from logo'); $ui.Prev.Cursor = [System.Windows.Input.Cursors]::Cross
        try {
            $hx = [LogoBackground]::ColourAt($script:PrevBytes, $nx, $ny)
            $script:Loading = $true; $ui.Hex.Text = $hx; $ui.LnOn.IsChecked = $true; $script:Loading = $false
            Update-Preview
            $ui.Status.Text = 'Line colour set to ' + $hx + '.'
        } catch { $ui.Status.Text = 'Could not read that colour: ' + $_.Exception.Message }
        return
    }
    $opts = Get-EdOpts
    if ($script:PrevCut) { $xy = [LogoBackground]::ToOriginal($script:Cur.Src, $opts, $nx, $ny); $nx = $xy[0]; $ny = $xy[1] }
    $whole = ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift) -ne 0
    $reach = [double]$ui.SReach.Value; if ($reach -ge 0.99) { $reach = 0 }
    $script:Cur.Opts = [LogoBackground]::AddClick($opts, $nx, $ny, $keep, $whole, $reach)
    if (-not $ui.ROn.IsChecked) { $script:Loading = $true; $ui.ROn.IsChecked = $true; $script:Loading = $false }
    $ui.Orig.IsChecked = $false
    Update-Preview
    $ui.Status.Text = $(if ($keep) { 'Brought back' } else { 'Taken away' }) + $(if ($whole) { ' (that colour everywhere).' } else { ' (the area under the click; Shift+click for that colour everywhere).' }) + ' Save when it looks right.'
}
# ---------- box and drawn shapes (2026-12-06) ----------
# Steven: "draw a box or custom shape and just delete everything inside it"
$script:Tool = 'click'; $script:Act = 'del'; $script:Outside = $false
$script:Drawing = $false; $script:ShpPts = New-Object System.Collections.Generic.List[System.Windows.Point]; $script:ShpFrom = $null
# (2026-12-06 evening) Steven: "left click does whatever you're on, restore or delete ... right click
# holds the background so I can move it around". The tool bar sits in the corner of the picture.
function Update-EdToolBar {
    $on = Get-Brush '#4A5A86'; $off = Get-Brush '#2A2E3D'
    $ui.TDel.Background = $(if ($script:Act -eq 'del') { Get-Brush '#7A3A3A' } else { $off })
    $ui.TRes.Background = $(if ($script:Act -eq 'res') { Get-Brush '#3B5A3A' } else { $off })
    $ui.TClick.Background = $(if ($script:Tool -eq 'click') { $on } else { $off })
    $ui.TBox.Background = $(if ($script:Tool -eq 'box') { $on } else { $off })
    $ui.TDraw.Background = $(if ($script:Tool -eq 'lasso') { $on } else { $off })
    $ui.TOut.Background = $(if ($script:Outside) { Get-Brush '#7A3A3A' } else { $off })
    $ui.TOut.Opacity = $(if ($script:Act -eq 'del' -and $script:Tool -ne 'click') { 1.0 } else { 0.45 })
    $ui.OvlShape.Stroke = $(if ($script:Act -eq 'res') { Get-Brush '#FF8FE08A' } else { Get-Brush '#FFFF8A7A' })
    $ui.OvlShape.Fill = $(if ($script:Act -eq 'res') { Get-Brush '#408FE08A' } else { Get-Brush '#40FF5A5A' })
    $ui.Prev.Cursor = $(if ($script:Tool -eq 'click') { [System.Windows.Input.Cursors]::Cross } else { [System.Windows.Input.Cursors]::Pen })
    if ($null -ne $script:Cur) {
        $what = $(if ($script:Act -eq 'res') { 'brings back' } else { 'takes away' })
        $where = $(if ($script:Outside -and $script:Act -eq 'del') { 'OUTSIDE it.' } else { 'inside it.' })
        $ui.Status.Text = $(if ($script:Tool -eq 'click') { 'Left click ' + $what + ' the area under the mouse.' } elseif ($script:Tool -eq 'box') { 'Drag a box: it ' + $what + ' everything ' + $where } else { 'Hold the left button and draw around it: it ' + $what + ' everything ' + $where }) + ' Right-drag moves the picture.'
    }
}
function Set-EdTool([string]$t) { $script:Tool = $t; Update-EdToolBar }
$ui.TClick.Add_Click({ Set-EdTool 'click' })
$ui.TBox.Add_Click({ Set-EdTool 'box' })
$ui.TDraw.Add_Click({ Set-EdTool 'lasso' })
$ui.TDel.Add_Click({ $script:Act = 'del'; Update-EdToolBar })
$ui.TRes.Add_Click({ $script:Act = 'res'; Update-EdToolBar })
$ui.TOut.Add_Click({ $script:Outside = -not $script:Outside; Update-EdToolBar })
function Show-EdShape {
    $pc = New-Object System.Windows.Media.PointCollection
    foreach ($p in $script:ShpPts) { $pc.Add($p) }
    $ui.OvlShape.Points = $pc
}
$ui.Prev.Add_MouseLeftButtonDown({
    param($s, $e)
    if ($script:Tool -eq 'click' -or $null -eq $script:Cur -or $script:Dropping -or $script:Leveling) { return }
    $p = $e.GetPosition($ui.Prev)
    $script:Drawing = $true; $script:ShpFrom = $p; $script:ShpPts.Clear(); $script:ShpPts.Add($p)
    [void]$ui.Prev.CaptureMouse(); Show-EdShape; $e.Handled = $true
})
$ui.Prev.Add_MouseMove({
    param($s, $e)
    if (-not $script:Drawing) { return }
    $p = $e.GetPosition($ui.Prev)
    $p = New-Object System.Windows.Point([Math]::Max(-20, [Math]::Min($ui.Prev.ActualWidth + 20, $p.X)), [Math]::Max(-20, [Math]::Min($ui.Prev.ActualHeight + 20, $p.Y)))
    if ($script:Tool -eq 'box') {
        $a = $script:ShpFrom; $script:ShpPts.Clear()
        $script:ShpPts.Add($a); $script:ShpPts.Add((New-Object System.Windows.Point($p.X, $a.Y))); $script:ShpPts.Add($p); $script:ShpPts.Add((New-Object System.Windows.Point($a.X, $p.Y)))
    } else {
        $l = $script:ShpPts[$script:ShpPts.Count - 1]
        if ([Math]::Abs($p.X - $l.X) + [Math]::Abs($p.Y - $l.Y) -ge 4 -and $script:ShpPts.Count -lt 400) { $script:ShpPts.Add($p) }
    }
    Show-EdShape
})
function Complete-EdShape {
    $script:Drawing = $false; $ui.Prev.ReleaseMouseCapture()
    $pts = @($script:ShpPts); $script:ShpPts.Clear(); Show-EdShape
    if ($pts.Count -lt 3 -or $ui.Prev.ActualWidth -le 0) { return }
    $xs = @(); foreach ($p in $pts) { $xs += ($p.X / $ui.Prev.ActualWidth); $xs += ($p.Y / $ui.Prev.ActualHeight) }
    if ([Math]::Abs(($pts | Measure-Object -Property X -Maximum).Maximum - ($pts | Measure-Object -Property X -Minimum).Minimum) -lt 4 -or [Math]::Abs(($pts | Measure-Object -Property Y -Maximum).Maximum - ($pts | Measure-Object -Property Y -Minimum).Minimum) -lt 4) { return }
    try {
        $opts = Get-EdOpts
        $nxy = [double[]]$xs
        if ($script:PrevCut) { $nxy = [LogoBackground]::ToOriginalMany($script:Cur.Src, $opts, $nxy) }
        $kind = $(if ($script:Act -eq 'res') { 'r' } elseif ($script:Outside) { 'o' } else { 'i' })
        $script:Cur.Opts = [LogoBackground]::AddShape($opts, $nxy, $kind)
        if (-not $ui.ROn.IsChecked) { $script:Loading = $true; $ui.ROn.IsChecked = $true; $script:Loading = $false }
        $ui.Orig.IsChecked = $false
        Update-Preview
        $ui.Status.Text = $(if ($kind -eq 'r') { 'Everything inside it is back.' } elseif ($kind -eq 'o') { 'Everything outside it is gone.' } else { 'Everything inside it is gone.' }) + ' Undo with Ctrl+Z. Save when it looks right.'
    } catch { $ui.Status.Text = 'Could not use that shape: ' + $_.Exception.Message }
}
$ui.Prev.Add_LostMouseCapture({ if ($script:Drawing) { $script:Drawing = $false; $script:ShpPts.Clear(); Show-EdShape } })
$ui.Prev.Add_MouseLeftButtonUp({
    param($s, $e)
    if ($script:Drawing) { $e.Handled = $true; Complete-EdShape; return }
    if ($script:Tool -ne 'click' -and -not $script:Dropping -and -not $script:Leveling) { return }
    Add-EdClick $e ($script:Act -eq 'res')
})
$ui.ClearShp.Add_Click({
    if ($null -eq $script:Cur) { return }
    $o = [LogoBgOpts]::Parse((Get-EdOpts)); [void]$o.Shp.RemoveAll([Predicate[LogoOp]]{ param($x) [string]$x.Kind -ne 'c' }); $script:Cur.Opts = $o.ToString()
    Update-Preview; $ui.Status.Text = 'Shapes cleared.'
})
$ui.ClearBtn.Add_Click({
    if ($null -eq $script:Cur) { return }
    $o = [LogoBgOpts]::Parse((Get-EdOpts)); $o.Pts.Clear(); [void]$o.Shp.RemoveAll([Predicate[LogoOp]]{ param($x) [string]$x.Kind -eq 'c' }); $script:Cur.Opts = $o.ToString()
    Update-Preview; $ui.Status.Text = 'Clicks cleared.'
})
foreach ($c in @('RAuto', 'ROn', 'ROff', 'MEdge', 'MAll', 'MNone')) { $ui[$c].Add_Checked({ Request-Preview }) }
foreach ($c in @('Orig', 'OnBlack', 'Crop')) { $ui[$c].Add_Checked({ Request-Preview }); $ui[$c].Add_Unchecked({ Request-Preview }) }
foreach ($c in @('STol', 'SCTol', 'SSoft', 'SClean', 'SLw')) { $ui[$c].Add_ValueChanged({ if ($null -ne $script:Cur) { Update-EdLabels }; Request-Preview }) }
foreach ($c in @('LnOff', 'LnOn')) { $ui[$c].Add_Checked({ Request-Preview }) }
$ui.Hex.Add_TextChanged({ $h = ([string]$ui.Hex.Text).Trim().TrimStart('#'); if ($h -match '^[0-9A-Fa-f]{6}$') { Request-Preview } })
function Set-LineColour([string]$hx) {
    if ($null -eq $script:Cur) { return }
    $script:Loading = $true; $ui.Hex.Text = $hx; $ui.LnOn.IsChecked = $true; $script:Loading = $false
    Update-Preview
}
$ui.CWhite.Add_Click({ Set-LineColour 'FFFFFF' })
$ui.CBlack.Add_Click({ Set-LineColour '000000' })
$ui.Dropper.Add_Click({
    if ($null -eq $script:Cur) { return }
    $script:Dropping = -not $script:Dropping
    $script:Leveling = $false; $script:LevelP1 = $null; $ui.RotLevel.Content = (New-IconContent 0xED5E 'Level it')
    $ui.Dropper.Content = $(if ($script:Dropping) { New-IconContent 0xE790 'Click the picture...' } else { New-IconContent 0xE790 'Pick from logo' })
    $ui.Prev.Cursor = $(if ($script:Dropping) { [System.Windows.Input.Cursors]::Pen } else { [System.Windows.Input.Cursors]::Cross })
    if ($script:Dropping) { $ui.Status.Text = 'Click any colour on the big picture (tick "Show the original" first to pick from the untouched logo).' }
})
$ui.UndoBtn.Add_Click({ Invoke-EdUndo })
# ---------- turning (2026-12-05) ----------
function Set-EdTurnOn { if (-not $ui.ROn.IsChecked) { $script:Loading = $true; $ui.ROn.IsChecked = $true; $script:Loading = $false } }
$ui.SRot.Add_ValueChanged({ if ($null -ne $script:Cur -and -not $script:Loading) { Set-EdTurnOn; Update-EdLabels }; Request-Preview })
$ui.RotL.Add_Click({ if ($null -eq $script:Cur) { return }; $script:RotQ = $script:RotQ - 1; if ($script:RotQ -lt -1) { $script:RotQ = 2 }; Set-EdTurnOn; Update-Preview })
$ui.RotR.Add_Click({ if ($null -eq $script:Cur) { return }; $script:RotQ = $script:RotQ + 1; if ($script:RotQ -gt 2) { $script:RotQ = -1 }; Set-EdTurnOn; Update-Preview })
$ui.Rot0.Add_Click({ if ($null -eq $script:Cur) { return }; $script:Loading = $true; $script:RotQ = 0; $ui.SRot.Value = 0; $script:Loading = $false; Update-Preview; $ui.Status.Text = 'No turn.' })
# ---------- position (2026-12-05) ----------
$ui.CenterChk.Add_Checked({ if ($null -ne $script:Cur -and -not $script:Loading) { Set-EdTurnOn }; Request-Preview })
$ui.CenterChk.Add_Unchecked({ Request-Preview })
function Move-EdLogo([double]$dx, [double]$dy) {
    if ($null -eq $script:Cur) { return }
    $o = [LogoBgOpts]::Parse((Get-EdOpts))
    if ($dx -eq 0 -and $dy -eq 0) { $o.Mx = 0; $o.My = 0 } else { $o.Mx = $o.Mx + $dx; $o.My = $o.My + $dy }
    $script:Cur.Opts = ([LogoBgOpts]::Parse($o.ToString())).ToString()
    Set-EdTurnOn
    Update-Preview
}
$ui.NudgeL.Add_Click({ Move-EdLogo -0.01 0 })
$ui.NudgeR.Add_Click({ Move-EdLogo 0.01 0 })
$ui.NudgeU.Add_Click({ Move-EdLogo 0 -0.02 })
$ui.NudgeD.Add_Click({ Move-EdLogo 0 0.02 })
$ui.PosReset.Add_Click({ Move-EdLogo 0 0 })
$ui.RotLevel.Add_Click({
    if ($null -eq $script:Cur) { return }
    $script:Leveling = -not $script:Leveling; $script:LevelP1 = $null; $script:Dropping = $false; $ui.Dropper.Content = (New-IconContent 0xE790 'Pick from logo')
    $ui.RotLevel.Content = $(if ($script:Leveling) { New-IconContent 0xED5E 'Click two points...' } else { New-IconContent 0xED5E 'Level it' })
    $ui.Prev.Cursor = $(if ($script:Leveling) { [System.Windows.Input.Cursors]::Pen } else { [System.Windows.Input.Cursors]::Cross })
    if ($script:Leveling) { $ui.Status.Text = 'Click two points on the big picture along something that should be flat, like the bottom of the letters.' }
})
$win.Add_PreviewKeyDown({
    param($s, $e)
    if ($e.Key -eq 'Z' -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0 -and -not ($e.OriginalSource -is [System.Windows.Controls.TextBox])) { Invoke-EdUndo; $e.Handled = $true }
})

function Test-RetroBatOpen { return ($null -ne (Get-Process -Name 'emulationstation', 'retrobat' -ErrorAction SilentlyContinue)) }
# after a cut, the outline (if this logo has one) goes back on top, exactly as the outline window set it
function Sync-OneLogo([string]$rel) {
    $r = Sync-LogoBackground $Root $Ws $rel
    $g = $null
    try { if (Initialize-LogoGlowCode) { $g = Sync-LogoGlow $Root $Ws $rel } } catch { }
    return ($r.Message + $(if ($null -ne $g) { ' / outline: ' + $g.Message } else { '' }))
}

function Save-EdLogo {
    if ($null -eq $script:Cur) { return $false }
    $ok = $false
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    try {
        $opts = Get-EdOpts; $rule = Get-EdRule
        $rules = Read-LogoBgRules $Ws
        $k = $script:Cur.Logo.Rel.ToLowerInvariant()
        $plain = ([LogoBgOpts]::Parse($opts)).Pts.Count -eq 0 -and [LogoBackground]::Clean($opts) -eq [LogoBackground]::Clean($rules.Default)
        if ($rule -eq 'auto' -and $plain) { [void]$rules.Per.Remove($k) }
        else { $rules.Per[$k] = @{ Rel = $script:Cur.Logo.Rel; Rule = $rule; Opts = $(if ($plain) { '' } else { $opts }) } }
        Write-LogoBgRules $Ws $rules
        $msg = Sync-OneLogo $script:Cur.Logo.Rel
        # (2026-12-06) keep editing the ORIGINAL: the live file is now our cut, so point back at the
        # untouched copy (Steven: "it then reapplies the background removal AGAIN as I continue")
        try {
            $st2 = (Read-LogoBgState $Ws)[$script:Cur.Logo.Rel]
            $w2 = Get-LogoBgSource $Ws $script:Cur.Logo.Rel $script:Cur.Logo.Live $st2
            $script:Cur.Src = $w2.Src
        } catch { }
        Write-LbLog ('saved ' + $script:Cur.Logo.Rel + ' | ' + $rule + ' | ' + $opts + '  -> ' + $msg)
        Update-Card $script:Cur.Logo.Rel
        $ui.Status.Text = 'Saved.' + $(if (Test-RetroBatOpen) { ' RetroBat is open, so it shows the new logo the next time it starts.' } else { '' })
        $ok = $true
    } catch { $ui.Status.Text = 'Could not save: ' + $_.Exception.Message; Write-LbLog $ui.Status.Text }
    $win.Cursor = $null
    return $ok
}
$ui.SaveBtn.Add_Click({ [void](Save-EdLogo) })
# save, then the outline window on this same logo (Show-LogoGlow.ps1 -Open <logo>)
$ui.GlowBtn.Add_Click({
    if ($null -eq $script:Cur) { return }
    if (-not (Save-EdLogo)) { return }
    try {
        $gs = Join-Path $PSScriptRoot 'Show-LogoGlow.ps1'
        $script:GlowScript = $gs
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', ('"' + $gs + '"'), '-Open', ('"' + $script:Cur.Logo.Rel + '"'))
        $ui.Status.Text = 'Saved. Opening Logo outlines on this logo...'
        Write-LbLog ('opened Logo outlines on ' + $script:Cur.Logo.Rel)
    } catch { $ui.Status.Text = 'Saved, but Logo outlines could not open: ' + $_.Exception.Message }
})

# ---------- reset (asks first) ----------
function Show-LbAsk([string]$text, [string[]]$buttons) {
    $d = New-Object System.Windows.Window
    $d.Title = 'Logo backgrounds'; $d.SizeToContent = 'WidthAndHeight'; $d.WindowStartupLocation = 'CenterOwner'; $d.Owner = $win
    $d.ResizeMode = 'NoResize'; $d.Background = Get-Brush '#1C1F29'
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = '22'; $sp.MaxWidth = 460
    $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = $text; $tb.TextWrapping = 'Wrap'; $tb.FontSize = 14; $tb.Foreground = Get-Brush '#E8E9EE'; $tb.Margin = '0,0,0,16'
    [void]$sp.Children.Add($tb)
    $row = New-Object System.Windows.Controls.WrapPanel
    $script:AskPick = ''
    foreach ($b in $buttons) {
        $bt = New-Object System.Windows.Controls.Button; $bt.Content = $b; $bt.Margin = '0,0,8,0'; $bt.Tag = $b
        $bt.Add_Click({ param($s2, $e2) $script:AskPick = [string]$s2.Tag; [System.Windows.Window]::GetWindow($s2).Close() })
        [void]$row.Children.Add($bt)
    }
    [void]$sp.Children.Add($row)
    $d.Content = $sp
    [void]$d.ShowDialog()
    return $script:AskPick
}
$ui.ResetBtn.Add_Click({
    $nm = $(if ($null -ne $script:Cur) { $script:Cur.Logo.Name } else { '' })
    $opts = @()
    if ($nm -ne '') { $opts += 'Reset this logo' }
    $opts += 'Reset every logo'; $opts += 'Cancel'
    $pick = Show-LbAsk ('Reset what?' + "`n`n" + $(if ($nm -ne '') { 'This logo: forgets your settings and clicks for "' + $nm + '" and puts it back on Auto.' + "`n`n" } else { '' }) + 'Every logo: forgets ALL your picks and the default, puts every logo you changed back the way it came, and Flash logos on one plain colour go back to Auto. The old settings file is kept in Backups\Archive in case you want it back.') $opts
    if ($pick -eq 'Reset this logo') {
        $rules = Read-LogoBgRules $Ws
        [void]$rules.Per.Remove($script:Cur.Logo.Rel.ToLowerInvariant())
        Write-LogoBgRules $Ws $rules
        $msg = Sync-OneLogo $script:Cur.Logo.Rel
        Write-LbLog ('reset ' + $script:Cur.Logo.Rel + ' -> ' + $msg)
        Update-Card $script:Cur.Logo.Rel
        Open-Logo $script:Cur.Logo
        $ui.Status.Text = 'This logo is back on Auto.'
    }
    elseif ($pick -eq 'Reset every logo') {
        if ((Show-LbAsk 'Sure? Every logo background setting goes back to the start.' @('Yes, reset every logo', 'Cancel')) -ne 'Yes, reset every logo') { return }
        $win.Cursor = [System.Windows.Input.Cursors]::Wait
        try {
            $f = Join-Path $Ws 'Settings\logo-background.txt'
            if (Test-Path -LiteralPath $f) {
                $arc = Join-Path $Ws 'Backups\Archive'
                New-Item -ItemType Directory -Path $arc -Force | Out-Null
                Copy-Item -LiteralPath $f -Destination (Join-Path $arc ('logo-background_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss') + '.txt')) -Force
            }
            Write-LogoBgRules $Ws @{ Default = $script:LbDefault; Per = @{} }
            $r = Sync-LogoBackground $Root $Ws
            $g = $null; try { if (Initialize-LogoGlowCode) { $g = Sync-LogoGlow $Root $Ws } } catch { }
            Write-LbLog ('reset every logo -> ' + $r.Message)
            $ui.Status.Text = 'Every logo is reset. ' + $r.Message
        } catch { $ui.Status.Text = 'Could not reset: ' + $_.Exception.Message }
        $win.Cursor = $null
        $keep = $(if ($null -ne $ui.Views.SelectedItem) { [string]$ui.Views.SelectedItem.Tag } else { 'flash' })
        Fill-Views $keep
        if ($null -ne $script:Cur) { $lg = $script:Logos | Where-Object { $_.Rel -eq $script:Cur.Logo.Rel } | Select-Object -First 1; if ($null -ne $lg) { Open-Logo $lg } }
    }
})
$ui.DefBtn.Add_Click({
    if ($null -eq $script:Cur) { return }
    $o = [LogoBgOpts]::Parse((Get-EdOpts)); $o.Pts.Clear(); $o.Rot = 0; $o.Mx = 0; $o.My = 0; $o.CTol = -1
    $rules = Read-LogoBgRules $Ws
    $rules.Default = $o.ToString()
    Write-LogoBgRules $Ws $rules
    Write-LbLog ('default is now ' + $rules.Default)
    $ui.Status.Text = 'Default saved: Flash logos you have not set yourself use it from the next PLAY, or press "Apply to all logos now".'
})
$ui.AllNowBtn.Add_Click({
    $win.Cursor = [System.Windows.Input.Cursors]::Wait
    $ui.Status.Text = 'Updating every logo (this can take a minute)...'
    $win.Dispatcher.Invoke([action]{ }, [System.Windows.Threading.DispatcherPriority]::Background)
    try {
        $r = Sync-LogoBackground $Root $Ws
        $g = $null; try { if (Initialize-LogoGlowCode) { $g = Sync-LogoGlow $Root $Ws } } catch { }
        $ui.Status.Text = $r.Message; Write-LbLog ('update all: ' + $r.Message + $(if ($null -ne $g) { ' / outline: ' + $g.Message } else { '' }))
    } catch { $ui.Status.Text = 'Could not update: ' + $_.Exception.Message }
    $keep = $(if ($null -ne $ui.Views.SelectedItem) { [string]$ui.Views.SelectedItem.Tag } else { 'flash' })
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
    $card.Background = $script:Checks; $card.Cursor = [System.Windows.Input.Cursors]::Hand
    $card.Tag = $lg.Rel
    $sp = New-Object System.Windows.Controls.StackPanel
    $img = New-Object System.Windows.Controls.Image
    $img.Height = 92; $img.Stretch = [System.Windows.Media.Stretch]::Uniform
    try { $img.Source = Get-LbPicture $lg.Live 360 } catch { }
    [void]$sp.Children.Add($img)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $lg.Name; $tb.FontSize = 12; $tb.Foreground = (Get-Brush '#C9CBD6'); $tb.TextTrimming = 'CharacterEllipsis'; $tb.Margin = (New-Object System.Windows.Thickness(0, 6, 0, 0))
    [void]$sp.Children.Add($tb)
    $tw = New-Object System.Windows.Controls.TextBlock
    $what = $(if ($lg.On) { 'Background off' } else { 'As it came' })
    if ($lg.Mine) { $what += ' - your pick' }
    $tw.Text = $what + '   (' + $lg.Console + ')'; $tw.FontSize = 11
    $tw.Foreground = $(if ($lg.On) { Get-Brush '#9FB7FF' } else { Get-Brush '#8A8EA0' })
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
function Update-Card([string]$rel) {
    $fresh = @(Get-LbLogos)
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
        '^flash$'  { return @($script:Logos | Where-Object { Test-LogoBgAutoSystem $_.Rel }) }
        '^on$'     { return @($script:Logos | Where-Object { $_.On }) }
        '^mine$'   { return @($script:Logos | Where-Object { $_.Mine }) }
        '^find$'   {
            $q = ([string]$ui.Search.Text).Trim()
            if ($q.Length -lt 2) { return @() }
            return @($script:Logos | Where-Object { $_.Name.IndexOf($q, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 200)
        }
    }
    return @()
}
$script:Subs = @{
    'flash' = 'Every Flash logo. The ones on one plain colour lose it by themselves; click any to change it.'
    'on' = 'These have had their background taken off.'
    'mine' = 'Logos you have set yourself.'
    'find' = 'Every game whose name matches, on any shelf (up to 200).'
}
function Show-View {
    $it = $ui.Views.SelectedItem; if ($null -eq $it) { return }
    $key = [string]$it.Tag
    $script:Shown = @(Get-View $key | Sort-Object @{ Expression = { -not $_.On } }, Name)
    $ui.Head.Text = ([string]$it.Content).Trim() -replace '\s+\(\d+.*$', ''
    $ui.Sub.Text = $(if ($script:Subs.ContainsKey($key)) { $script:Subs[$key] } else { 'Click a logo to change it.' })
    if ($key -eq 'find' -and ([string]$ui.Search.Text).Trim().Length -lt 2) { $ui.Sub.Text = 'Type at least two letters in the search box.' }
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
    $script:Logos = @(Get-LbLogos)
    $ui.Views.Items.Clear()
    $add = {
        param($label, $tag)
        $li = New-Object System.Windows.Controls.ListBoxItem
        $li.Content = $label; $li.Tag = $tag; $li.Padding = (New-Object System.Windows.Thickness(8, 6, 8, 6))
        [void]$ui.Views.Items.Add($li)
    }
    $c = { param($k) @(Get-View $k).Count }
    & $add ('Flash logos  (' + (& $c 'flash') + ')') 'flash'
    & $add ('Background off  (' + (& $c 'on') + ')') 'on'
    & $add ('Your picks  (' + (& $c 'mine') + ')') 'mine'
    & $add 'Search results' 'find'
    $pick = 0
    for ($i = 0; $i -lt $ui.Views.Items.Count; $i++) { if ([string]$ui.Views.Items[$i].Tag -eq $keep) { $pick = $i } }
    $ui.Views.SelectedIndex = $pick
}
$ui.Views.Add_SelectionChanged({ Show-View })
# typing in the search box shows the matches (a short pause first, so it is not redrawn per letter)
$script:SearchTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:SearchTimer.Interval = [TimeSpan]::FromMilliseconds(350)
$script:SearchTimer.Add_Tick({
    $script:SearchTimer.Stop()
    if ($null -ne $ui.Views.SelectedItem -and [string]$ui.Views.SelectedItem.Tag -eq 'find') { Show-View } else { $ui.Views.SelectedIndex = 3 }
})
$ui.Search.Add_TextChanged({ $script:SearchTimer.Stop(); $script:SearchTimer.Start() })

$win.Add_ContentRendered({
    Fill-Views 'flash'
    if (-not $script:CodeOk) { $ui.Status.Text = 'LogoBackground.cs could not load, so pictures cannot be changed here.' }
})
$ui.STol.Value = 0.18; $ui.SCTol.Value = 0.18; $ui.SSoft.Value = 0.5; $ui.SClean.Value = 0.4; $ui.Crop.IsChecked = $true
$ui.LnOff.IsChecked = $true; $ui.SLw.Value = 3; $ui.Hex.Text = 'FFFFFF'
$ui.SReach.Value = 0.12; Update-ReachLabel
Update-EdToolBar
Write-LbLog 'opened'
[void]$win.ShowDialog()
}
catch {
    Write-LbLog ('crashed: ' + $_.Exception.Message + ' ' + $_.InvocationInfo.PositionMessage)
    try { [void][System.Windows.MessageBox]::Show('The Logo backgrounds window hit a problem: ' + $_.Exception.Message + "`n`nDetails are in _Wizard\Cache\logs\logo-background.log", 'Logo backgrounds') } catch { }
}
