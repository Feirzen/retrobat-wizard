<#
    PreviewZoom.ps1 - "Big editor" and zoom for the big picture in the Logo
    outlines window (Show-LogoGlow.ps1) and the Logo backgrounds window
    (Show-LogoBackground.ps1). Written 2026-12-05.

    Steven: "I would love to be able to fullscreen the right side thing so it's
    big, and even inside that I'd love to be able to zoom in. Same goes for
    the glow editor, add it to both."

    FUNCTIONS ONLY. Dot-source it in the window's script, then
    Enable-PreviewZoom $win $ui once the window is loaded. The window needs:
        MainGrid   the window's main Grid (5 columns: list, gap, logos, gap, editor)
        PrevBox    the Border around the big picture
        PrevScroll a ScrollViewer inside it, holding
        Prev       the Image (Stretch="Fill"; its size is set here)
        ZoomOut, ZoomIn, ZoomFit (Buttons), ZoomLbl (TextBlock), BigBtn (Button)
        ZoomRow    (optional) the panel holding the zoom buttons; moves with the picture
    Clicks on the picture keep working at any zoom: the windows work out where
    a click landed from the picture's own size, which is what is set here.

    Set $script:ZmRightPan = $true before Enable-PreviewZoom to make the RIGHT
    button drag the picture too (Logo backgrounds, 2026-12-06; the outline
    window keeps right-click for its own job).
    Mouse wheel over the picture zooms (towards the pointer); middle-drag pans;
    + / - / Fit buttons; "Big editor" hides the lists so the editor fills the
    window, and again to go back. ASCII only, Windows PowerShell 5.1.
#>

$script:Zm = 1.0
$script:BigOn = $false
$script:BigSaved = $null
$script:PanFrom = $null

function Set-PreviewSize {
    $img = $script:ZmUi.Prev; $sv = $script:ZmUi.PrevScroll
    $src = $img.Source
    if ($null -eq $src) { return }
    $sw = [double]$src.Width; $sh = [double]$src.Height
    if ($sw -le 0 -or $sh -le 0) { return }
    $vw = [double]$sv.ActualWidth - 4; $vh = [double]$sv.ActualHeight - 4
    if ($vw -le 10 -or $vh -le 10) { return }
    $fit = [Math]::Min($vw / $sw, $vh / $sh)
    $img.Width = [Math]::Max(1, $sw * $fit * $script:Zm)
    $img.Height = [Math]::Max(1, $sh * $fit * $script:Zm)
    $script:ZmUi.ZoomLbl.Text = ([int]($script:Zm * 100)).ToString() + '%'
    $sv.HorizontalScrollBarVisibility = $(if ($script:Zm -gt 1.001) { 'Auto' } else { 'Disabled' })
    $sv.VerticalScrollBarVisibility = $(if ($script:Zm -gt 1.001) { 'Auto' } else { 'Disabled' })
}

# zoom to z, keeping the point under (px, py) of the viewer where it is
function Set-PreviewZoom([double]$z, $px = $null, $py = $null) {
    $z = [Math]::Max(1.0, [Math]::Min(12.0, $z))
    $sv = $script:ZmUi.PrevScroll
    if ($null -eq $px) { $px = $sv.ViewportWidth / 2; $py = $sv.ViewportHeight / 2 }
    $old = $script:Zm
    $fx = ($sv.HorizontalOffset + $px); $fy = ($sv.VerticalOffset + $py)
    $script:Zm = $z
    Set-PreviewSize
    $sv.UpdateLayout()
    $k = $z / $old
    $sv.ScrollToHorizontalOffset([Math]::Max(0, $fx * $k - $px))
    $sv.ScrollToVerticalOffset([Math]::Max(0, $fy * $k - $py))
}

# (2026-12-05, second pass) Steven: "when its big would you make it so the logo takes the left 2/3
# and the right 1/3 becomes the panel for tools". Big editor now moves the picture (PrevBox) and its
# zoom row (ZoomRow, if the window names it) out of the tools into the left two thirds of the
# window; the tools keep the right third. Going back puts both exactly where they were.
$script:ZmIconFont = New-Object System.Windows.Media.FontFamily('Segoe Fluent Icons, Segoe MDL2 Assets')
function Set-BigBtnLook([bool]$big) {
    $b = $script:ZmUi.BigBtn; if ($null -eq $b) { return }
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
    $ic = New-Object System.Windows.Controls.TextBlock; $ic.FontFamily = $script:ZmIconFont; $ic.FontSize = 13; $ic.VerticalAlignment = 'Center'
    $ic.Text = [string][char]$(if ($big) { 0xE73F } else { 0xE740 }); $ic.Margin = (New-Object System.Windows.Thickness(0, 0, 6, 0))
    $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = $(if ($big) { 'Back to the lists' } else { 'Big editor' }); $tb.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($ic); [void]$sp.Children.Add($tb)
    $b.Content = $sp
}
function Switch-BigEditor {
    $g = $script:ZmUi.MainGrid; $win = $script:ZmWin
    if ($null -eq $g) { return }
    $box = $script:ZmUi.PrevBox; $row = $win.FindName('ZoomRow')
    if (-not $script:BigOn) {
        $script:BigSaved = @{
            Cols = @($g.ColumnDefinitions | ForEach-Object { $_.Width })
            Box = $box.Height
            Row = $(if ($null -ne $row) { $row.Margin } else { $null })
            State = $win.WindowState
        }
        # where the picture and the zoom row live now, to put them back the same way
        $script:BigBack = @()
        foreach ($el in @($box, $row)) {
            if ($null -eq $el) { continue }
            $par = $el.Parent
            if ($par -is [System.Windows.Controls.Panel]) { $script:BigBack += , @($el, $par, $par.Children.IndexOf($el)) }
        }
        foreach ($b in $script:BigBack) { $b[1].Children.Remove($b[0]) }
        $h = New-Object System.Windows.Controls.DockPanel
        if ($null -ne $row -and $null -eq $row.Parent) { [System.Windows.Controls.DockPanel]::SetDock($row, 'Bottom'); $row.Margin = (New-Object System.Windows.Thickness(0, 8, 0, 0)); [void]$h.Children.Add($row) }
        $box.Height = [double]::NaN
        [void]$h.Children.Add($box)
        foreach ($c in @($g.Children)) { if ([System.Windows.Controls.Grid]::GetColumn($c) -lt 4) { $c.Visibility = 'Collapsed' } }
        [System.Windows.Controls.Grid]::SetColumn($h, 0)
        [void]$g.Children.Add($h)
        $script:BigHost = $h
        $g.ColumnDefinitions[0].Width = New-Object System.Windows.GridLength(2, [System.Windows.GridUnitType]::Star)
        $g.ColumnDefinitions[1].Width = New-Object System.Windows.GridLength(0)
        $g.ColumnDefinitions[2].Width = New-Object System.Windows.GridLength(0)
        $g.ColumnDefinitions[3].Width = New-Object System.Windows.GridLength(16)
        $g.ColumnDefinitions[4].Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
        $win.WindowState = 'Maximized'
        Set-BigBtnLook $true
        $script:BigOn = $true
    }
    else {
        $s = $script:BigSaved
        if ($null -ne $script:BigHost) { $script:BigHost.Children.Clear(); $g.Children.Remove($script:BigHost); $script:BigHost = $null }
        foreach ($b in @($script:BigBack | Sort-Object { $_[2] })) {
            $i = [Math]::Min($b[2], $b[1].Children.Count)
            $b[1].Children.Insert($i, $b[0])
        }
        if ($null -ne $row) { $row.ClearValue([System.Windows.Controls.DockPanel]::DockProperty); if ($null -ne $s.Row) { $row.Margin = $s.Row } }
        for ($i = 0; $i -lt 5; $i++) { $g.ColumnDefinitions[$i].Width = $s.Cols[$i] }
        foreach ($c in @($g.Children)) { $c.Visibility = 'Visible' }
        $box.Height = $s.Box
        $win.WindowState = $s.State
        Set-BigBtnLook $false
        $script:BigOn = $false
    }
    $win.Dispatcher.BeginInvoke([action]{ Set-PreviewSize }, [System.Windows.Threading.DispatcherPriority]::Loaded) | Out-Null
}

function Enable-PreviewZoom($Win, $Ui) {
    $script:ZmUi = $Ui; $script:ZmWin = $Win
    $Ui.ZoomIn.Add_Click({ Set-PreviewZoom ($script:Zm * 1.5) })
    $Ui.ZoomOut.Add_Click({ Set-PreviewZoom ($script:Zm / 1.5) })
    $Ui.ZoomFit.Add_Click({ Set-PreviewZoom 1.0 })
    $Ui.BigBtn.Add_Click({ Switch-BigEditor })
    Set-BigBtnLook $false
    $Ui.PrevScroll.Add_SizeChanged({ Set-PreviewSize })
    # a new picture (every preview redraw) keeps the zoom, re-fitted to its size
    $dpd = [System.ComponentModel.DependencyPropertyDescriptor]::FromProperty([System.Windows.Controls.Image]::SourceProperty, [System.Windows.Controls.Image])
    $dpd.AddValueChanged($Ui.Prev, [System.EventHandler]{ Set-PreviewSize })
    $Ui.PrevScroll.Add_PreviewMouseWheel({
        param($s, $e)
        $p = $e.GetPosition($script:ZmUi.PrevScroll)
        Set-PreviewZoom $(if ($e.Delta -gt 0) { $script:Zm * 1.25 } else { $script:Zm / 1.25 }) $p.X $p.Y
        $e.Handled = $true
    })
    # middle button drags the picture around when zoomed in
    $Ui.PrevScroll.Add_PreviewMouseDown({
        param($s, $e)
        if ($e.ChangedButton -eq 'Middle' -or ($script:ZmRightPan -and $e.ChangedButton -eq 'Right')) { $script:PanFrom = @{ P = $e.GetPosition($script:ZmUi.PrevScroll); H = $script:ZmUi.PrevScroll.HorizontalOffset; V = $script:ZmUi.PrevScroll.VerticalOffset }; [void]$script:ZmUi.PrevScroll.CaptureMouse(); $e.Handled = $true }
    })
    $Ui.PrevScroll.Add_PreviewMouseMove({
        param($s, $e)
        if ($null -eq $script:PanFrom) { return }
        $p = $e.GetPosition($script:ZmUi.PrevScroll)
        $script:ZmUi.PrevScroll.ScrollToHorizontalOffset($script:PanFrom.H - ($p.X - $script:PanFrom.P.X))
        $script:ZmUi.PrevScroll.ScrollToVerticalOffset($script:PanFrom.V - ($p.Y - $script:PanFrom.P.Y))
    })
    $Ui.PrevScroll.Add_PreviewMouseUp({
        param($s, $e)
        if (($e.ChangedButton -eq 'Middle' -or ($script:ZmRightPan -and $e.ChangedButton -eq 'Right')) -and $null -ne $script:PanFrom) { $script:PanFrom = $null; $script:ZmUi.PrevScroll.ReleaseMouseCapture(); $e.Handled = $true }
    })
    $Win.Add_KeyDown({
        param($s, $e)
        if ($e.OriginalSource -is [System.Windows.Controls.TextBox]) { return }
        if ($e.Key -eq 'Escape' -and $script:BigOn) { Switch-BigEditor; $e.Handled = $true }
        elseif ($e.Key -eq 'OemPlus' -or $e.Key -eq 'Add') { Set-PreviewZoom ($script:Zm * 1.5); $e.Handled = $true }
        elseif ($e.Key -eq 'OemMinus' -or $e.Key -eq 'Subtract') { Set-PreviewZoom ($script:Zm / 1.5); $e.Handled = $true }
    })
}
