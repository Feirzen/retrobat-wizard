<#
    SeriesPicker.ps1 - "which one?" when a game series is started.
    ---------------------------------------------------------------------------
    Steven, 2026-12-05: one Browser Games entry per series, then pick the
    version when it starts. See GameSeries.ps1 for the list and how the
    collection is kept to one entry per series.

    HOW IT IS REACHED
    system\scripts\game-launch.vbs (Flash and PC games) reads
    Settings\game-series.ini itself; only when the game being started is a
    series' "show" game does it run this, and WAIT. Then it starts the version
    picked instead, through the same launch line (so the "how to play" screen,
    the couch mouse and save backups all still happen).

    WHAT IT RETURNS (exit code, read by game-launch.vbs)
       0  a version was picked: its full path is in Cache\series-pick.txt
      30  something went wrong, start the game as it is (never blocks a launch)
      40  backed out (B / Esc): nothing starts

    (2026-12-06) Each tile has its game's logo floating above it, just
    overlapping the top of the tile, and there is a Back button under the
    tiles (or B / Esc) that goes back to RetroBat without starting anything.
    The screen: the versions as tiles (their screenshot and name), in the
    order game-series.ini lists them; the one played last time is picked
    first (Cache\series-last.txt). D-pad / stick, A, B on any controller
    (RetroBat's own SDL2, scripts\PadInput.ps1), arrows + Enter + Esc, or the
    mouse. Same look as the "how to play" screen (ControllerChooser.ps1).

    No drive letters - everything comes from -Root. Windows PowerShell 5.1. ASCII only.
#>
param(
    [string]$Root = '',
    [string]$Series = '',
    [string]$Rom = ''
)
Set-StrictMode -Off
$ErrorActionPreference = 'Continue'
$CODE_PICK = 0; $CODE_ASIS = 30; $CODE_BACK = 40
$script:LogF = ''
function Log([string]$m) { try { if ($script:LogF -ne '') { [System.IO.File]::AppendAllText($script:LogF, ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  ' + $m + "`r`n")) } } catch { } }

try {
    if ($Root -eq '' -or -not (Test-Path -LiteralPath $Root)) { exit $CODE_ASIS }
    $Ws = Join-Path $Root '_Wizard'
    $script:LogF = Join-Path $Ws 'Cache\logs\series-picker.log'
    . (Join-Path $Ws 'Program\scripts\GameSeries.ps1')
    $s = @(Read-GameSeries $Ws) | Where-Object { $_.Name -eq $Series } | Select-Object -First 1
    if ($null -eq $s) { Log ('no series called ' + $Series); exit $CODE_ASIS }
    $shelf = $s.Show.Split('/')[0]
    $roms = Join-Path $Root 'roms'

    # the versions that are really there, with their name and picture
    $names = @{}; $marq = @{}
    try {
        $xml = New-Object System.Xml.XmlDocument
        $xml.Load((Join-Path $roms ($shelf + '\gamelist.xml')))
        foreach ($e in @($xml.SelectNodes('/gameList/game'))) {
            $pk = ([string]$e.SelectSingleNode('path').InnerText -replace '^\./', '').ToLowerInvariant()
            $names[$pk] = [string]$e.SelectSingleNode('name').InnerText
            $mn = $e.SelectSingleNode('marquee')
            if ($null -ne $mn -and [string]$mn.InnerText -ne '' -and [string]$mn.InnerText -notmatch '/series/') { $marq[$pk] = (Join-Path (Join-Path $roms $shelf) (([string]$mn.InnerText -replace '^\./', '').Replace('/', '\'))) }
        }
    } catch { }
    $items = New-Object System.Collections.ArrayList
    foreach ($g in $s.Games) {
        if ($g.Split('/')[0] -ine $shelf) { continue }
        $file = $g.Substring($g.IndexOf('/') + 1)
        $full = Join-Path $roms ($shelf + '\' + $file.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $full)) { continue }
        $stem = [System.IO.Path]::GetFileNameWithoutExtension($file)
        $nm = $names[$file.ToLowerInvariant()]
        if ($g -ieq $s.Show) {
            # the show game carries the series name now; its own name is in the state file
            $nm = ''
            try { $st = [System.IO.File]::ReadAllText((Join-Path $Ws 'Settings\game-series-state.json')) | ConvertFrom-Json; $nm = [string]$st.($g.ToLowerInvariant()).Name } catch { }
        }
        if ([string]::IsNullOrWhiteSpace($nm)) { $nm = $stem }
        $pic = ''
        foreach ($suf in @('-image', '-thumb', '-marquee')) {
            foreach ($ext in @('.png', '.jpg', '.gif')) {
                $p = Join-Path $roms ($shelf + '\images\' + $stem + $suf + $ext)
                if ($pic -eq '' -and (Test-Path -LiteralPath $p)) { $pic = $p }
            }
        }
        $logo = ''
        $lk = $file.ToLowerInvariant()
        if ($marq.ContainsKey($lk) -and (Test-Path -LiteralPath $marq[$lk])) { $logo = $marq[$lk] }
        else { $p = Join-Path $roms ($shelf + '\images\' + $stem + '-marquee.png'); if (Test-Path -LiteralPath $p) { $logo = $p } }
        [void]$items.Add([pscustomobject]@{ Rel = $g; Full = $full; Name = $nm; Pic = $pic; Img = $null; Logo = $logo; LogoImg = $null })
    }
    if ($items.Count -lt 2) { Log ($Series + ': fewer than two versions on the drive, starting as it is'); exit $CODE_ASIS }

    # first pick: the one played last time, else the show game
    $lastF = Join-Path $Ws 'Cache\series-last.txt'
    $sel = 0
    for ($i = 0; $i -lt $items.Count; $i++) { if ($items[$i].Rel -ieq $s.Show) { $sel = $i } }
    try {
        if (Test-Path -LiteralPath $lastF) {
            foreach ($l in [System.IO.File]::ReadAllLines($lastF)) {
                $p = $l.Split('|'); if ($p.Count -ne 2 -or $p[0] -ne $Series) { continue }
                for ($i = 0; $i -lt $items.Count; $i++) { if ($items[$i].Rel -ieq $p[1]) { $sel = $i } }
            }
        }
    } catch { }

    # --- the window (the same look as the "how to play" screen) ---------------------
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $cTile   = [System.Drawing.Color]::FromArgb(255, 40, 42, 52)
    $cTileOn = [System.Drawing.Color]::FromArgb(255, 58, 61, 76)
    $cEdgeOn = [System.Drawing.Color]::FromArgb(255, 235, 235, 240)
    $cText   = [System.Drawing.Color]::FromArgb(255, 240, 240, 244)
    $cDim    = [System.Drawing.Color]::FromArgb(255, 140, 142, 152)
    foreach ($it in $items) {
        if ($it.Pic -eq '') { continue }
        try { $it.Img = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream(, [System.IO.File]::ReadAllBytes($it.Pic)))) } catch { }
    }
    foreach ($it in $items) {
        if ($it.Logo -eq '') { continue }
        try { $it.LogoImg = [System.Drawing.Image]::FromStream((New-Object System.IO.MemoryStream(, [System.IO.File]::ReadAllBytes($it.Logo)))) } catch { }
    }
    $form = New-Object System.Windows.Forms.Form
    $form.FormBorderStyle = 'None'; $form.WindowState = 'Maximized'; $form.TopMost = $true
    $form.BackColor = [System.Drawing.Color]::FromArgb(255, 12, 12, 16)
    $form.KeyPreview = $true; $form.ShowInTaskbar = $false; $form.Text = 'Pick a game'
    $prop = $form.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'Instance,NonPublic')
    $prop.SetValue($form, $true, $null)
    $fTitle = New-Object System.Drawing.Font('Segoe UI', 26, [System.Drawing.FontStyle]::Bold)
    $fSub   = New-Object System.Drawing.Font('Segoe UI', 13)
    $fLabel = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
    $fHint  = New-Object System.Drawing.Font('Segoe UI', 12)
    $script:items = $items; $script:sel = $sel; $script:result = $CODE_ASIS; $script:rects = @(); $script:backRect = $null; $script:lastTile = $sel
    $script:cols = [Math]::Min(4, $items.Count)
    $script:t0 = Get-Date

    function New-RoundPath([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
        $gp = New-Object System.Drawing.Drawing2D.GraphicsPath
        $d = $r * 2
        $gp.AddArc($x, $y, $d, $d, 180, 90); $gp.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
        $gp.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $gp.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
        $gp.CloseFigure(); return $gp
    }
    $form.Add_Paint({
        param($sender, $e)
        $g = $e.Graphics
        $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.TextRenderingHint = 'ClearTypeGridFit'
        $W = [float]$form.ClientSize.Width; $H = [float]$form.ClientSize.Height
        $n = $script:items.Count; $cols = $script:cols; $rows = [Math]::Ceiling($n / $cols)
        $tb = New-Object System.Drawing.SolidBrush($cText); $db = New-Object System.Drawing.SolidBrush($cDim)
        $title = $Series
        $ts = $g.MeasureString($title, $fTitle)
        $g.DrawString($title, $fTitle, $tb, ($W - $ts.Width) / 2, [float]($H * 0.08))
        $sub = 'Which one?'
        $ss = $g.MeasureString($sub, $fSub)
        $g.DrawString($sub, $fSub, $db, ($W - $ss.Width) / 2, [float]($H * 0.08 + $ts.Height + 4))
        # tiles fill the middle of the screen
        $gap = [float]24
        # (2026-12-06) each tile has its logo floating above it, so every row needs room on top
        $lr = [float]0.42      # logo box height, as a share of the tile height
        $areaW = $W * 0.86; $areaH = $H * 0.58
        $tw = [float][Math]::Min(380, ($areaW - $gap * ($cols - 1)) / $cols)
        $th = [float][Math]::Min($tw * 0.92, ($areaH - $gap * ($rows - 1)) / ($rows * (1 + $lr * 0.8)))
        $tw = [float][Math]::Min($tw, $th / 0.92)
        $lh = [float]($th * $lr); $rowH = [float]($th + $lh * 0.8 + $gap)
        $x0 = ($W - ($tw * $cols + $gap * ($cols - 1))) / 2
        $y0 = $H * 0.2 + $lh * 0.8 + ($areaH - ($rowH * $rows - $gap)) / 2
        $script:rects = @()
        for ($i = 0; $i -lt $n; $i++) {
            $r = [Math]::Floor($i / $cols); $c = $i % $cols
            # a short last row is centred
            $inRow = [Math]::Min($cols, $n - $r * $cols)
            $rx0 = ($W - ($tw * $inRow + $gap * ($inRow - 1))) / 2
            $x = [float]($rx0 + $c * ($tw + $gap)); $y = [float]($y0 + $r * $rowH)
            $on = ($i -eq $script:sel)
            $script:rects += (New-Object System.Drawing.RectangleF($x, $y, $tw, $th))
            $path = New-RoundPath $x $y $tw $th 16
            $g.FillPath((New-Object System.Drawing.SolidBrush($(if ($on) { $cTileOn } else { $cTile }))), $path)
            if ($on) { $g.DrawPath((New-Object System.Drawing.Pen($cEdgeOn, 3)), $path) }
            $it = $script:items[$i]
            $pad = [float]12; $picH = $th - 58
            if ($null -ne $it.Img) {
                $iw = [float]$it.Img.Width; $ih = [float]$it.Img.Height
                $sc = [Math]::Min(($tw - 2 * $pad) / $iw, ($picH - $pad) / $ih)
                $dw = [float]($iw * $sc); $dh = [float]($ih * $sc)
                $g.DrawImage($it.Img, [float]($x + ($tw - $dw) / 2), [float]($y + $pad + ($picH - $pad - $dh) / 2), $dw, $dh)
            }
            # the logo floats above the tile, its bottom just over the tile's top edge
            if ($null -ne $it.LogoImg) {
                $lw = [float]$it.LogoImg.Width; $lhh = [float]$it.LogoImg.Height
                $ls = [Math]::Min(($tw * 0.92) / $lw, $lh / $lhh)
                $ldw = [float]($lw * $ls); $ldh = [float]($lhh * $ls)
                $g.DrawImage($it.LogoImg, [float]($x + ($tw - $ldw) / 2), [float]($y + $lh * 0.22 - $ldh), $ldw, $ldh)
            }
            $lr = New-Object System.Drawing.RectangleF(($x + 8), ($y + $th - 52), ($tw - 16), 46)
            $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'; $sf.Trimming = 'EllipsisCharacter'
            $g.DrawString($it.Name, $fLabel, $(if ($on) { $tb } else { $db }), $lr, $sf)
        }
        # the Back button, under the tiles: back to RetroBat, nothing starts
        $bw = [float]220; $bh = [float]52
        $by = [float][Math]::Min($H * 0.86, $y0 + $rowH * $rows - $gap + 34)
        $bx = [float](($W - $bw) / 2)
        $script:backRect = New-Object System.Drawing.RectangleF($bx, $by, $bw, $bh)
        $bon = ($script:sel -eq $n)
        $bp = New-RoundPath $bx $by $bw $bh 26
        $g.FillPath((New-Object System.Drawing.SolidBrush($(if ($bon) { $cTileOn } else { $cTile }))), $bp)
        if ($bon) { $g.DrawPath((New-Object System.Drawing.Pen($cEdgeOn, 3)), $bp) }
        $bsf = New-Object System.Drawing.StringFormat; $bsf.Alignment = 'Center'; $bsf.LineAlignment = 'Center'
        $g.DrawString([string][char]0x2190 + '  Back to RetroBat', $fLabel, $(if ($bon) { $tb } else { $db }), $script:backRect, $bsf)
        $hint = 'A  play        B  back'
        $hs = $g.MeasureString($hint, $fHint)
        $g.DrawString($hint, $fHint, $db, ($W - $hs.Width) / 2, [float]($H * 0.94))
    })
    function Move-Sel([int]$dx, [int]$dy) {
        $n = $script:items.Count; $cols = $script:cols
        if ($script:sel -eq $n) { if ($dy -lt 0) { $script:sel = [Math]::Min($n - 1, $script:lastTile); $form.Invalidate() }; return }
        if ($dy -gt 0 -and [Math]::Floor($script:sel / $cols) -eq [Math]::Floor(($n - 1) / $cols)) { $script:lastTile = $script:sel; $script:sel = $n; $form.Invalidate(); return }
        $to = $script:sel + $dx + $dy * $cols
        if ($dx -ne 0) { $to = [Math]::Max(0, [Math]::Min($n - 1, $to)) }
        if ($dy -ne 0 -and ($to -lt 0 -or $to -ge $n)) { if ($dy -gt 0 -and [Math]::Floor($script:sel / $cols) -lt [Math]::Floor(($n - 1) / $cols)) { $to = $n - 1 } else { return } }
        if ($to -ne $script:sel) { $script:sel = $to; $form.Invalidate() }
    }
    function Finish([int]$code) { $script:result = $code; $form.Close() }
    function Pick {
        if ($script:sel -ge $script:items.Count) { Finish $CODE_BACK; return }
        $it = $script:items[$script:sel]
        try {
            [System.IO.File]::WriteAllText((Join-Path $Ws 'Cache\series-pick.txt'), $it.Full, (New-Object System.Text.UTF8Encoding($false)))
            $keep = @()
            if (Test-Path -LiteralPath $lastF) { $keep = @([System.IO.File]::ReadAllLines($lastF) | Where-Object { -not $_.StartsWith($Series + '|') }) }
            [System.IO.File]::WriteAllLines($lastF, [string[]]($keep + @($Series + '|' + $it.Rel)))
            Finish $CODE_PICK
        } catch { Log ('could not write the pick: ' + $_.Exception.Message); Finish $CODE_ASIS }
    }
    $form.Add_KeyDown({
        param($sd, $e)
        switch ($e.KeyCode) {
            'Left' { Move-Sel -1 0 }  'Right' { Move-Sel 1 0 }
            'Up' { Move-Sel 0 -1 }    'Down' { Move-Sel 0 1 }
            'Enter' { Pick }  'Space' { Pick }
            'Escape' { Finish $CODE_BACK }  'Back' { Finish $CODE_BACK }
        }
    })
    $form.Add_MouseMove({
        param($sd, $e)
        for ($i = 0; $i -lt $script:rects.Count; $i++) { if ($script:rects[$i].Contains([float]$e.X, [float]$e.Y) -and $script:sel -ne $i) { $script:sel = $i; $form.Invalidate() } }
        if ($null -ne $script:backRect -and $script:backRect.Contains([float]$e.X, [float]$e.Y) -and $script:sel -ne $script:items.Count) { $script:lastTile = [Math]::Min($script:sel, $script:items.Count - 1); $script:sel = $script:items.Count; $form.Invalidate() }
    })
    $form.Add_MouseClick({
        param($sd, $e)
        if ($e.Button -eq 'Right') { Finish $CODE_BACK; return }
        if ($null -ne $script:backRect -and $script:backRect.Contains([float]$e.X, [float]$e.Y)) { Finish $CODE_BACK; return }
        for ($i = 0; $i -lt $script:rects.Count; $i++) { if ($script:rects[$i].Contains([float]$e.X, [float]$e.Y)) { $script:sel = $i; Pick; return } }
    })

    $script:padOk = $false
    try {
        . (Join-Path $Ws 'Program\scripts\PadInput.ps1')
        $script:padOk = [RBPad]::Init((Join-Path $Root 'emulationstation\SDL2.dll'))
    } catch { Log ('pads: ' + $_.Exception.Message) }
    # the A that started the game has to be let go before it counts
    $script:prev = -1
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 40
    $timer.Add_Tick({
        if (-not $script:padOk) { return }
        $now = [RBPad]::Poll()
        if ($script:prev -eq -1) { $script:prev = $now; return }
        $down = $now -band (-bnot $script:prev)
        $script:prev = $now
        if ($down -eq 0) { return }
        if ($down -band ((1 -shl 13) -bor (1 -shl 16))) { Move-Sel -1 0 }
        if ($down -band ((1 -shl 14) -bor (1 -shl 17))) { Move-Sel 1 0 }
        if ($down -band ((1 -shl 11) -bor (1 -shl 18))) { Move-Sel 0 -1 }
        if ($down -band ((1 -shl 12) -bor (1 -shl 19))) { Move-Sel 0 1 }
        if ($down -band ((1 -shl 0) -bor (1 -shl 6))) { Pick; return }
        if ($down -band (1 -shl 1)) { Finish $CODE_BACK }
    })
    $form.Add_Shown({ $form.Activate(); $form.Focus(); $timer.Start() })
    [void]$form.ShowDialog()
    $timer.Stop()
    if ($script:padOk) { try { [RBPad]::Quit() } catch { } }
    Log ('{0}: {1}' -f $Series, $(if ($script:result -eq $CODE_PICK) { 'picked ' + $script:items[$script:sel].Rel } elseif ($script:result -eq $CODE_BACK) { 'backed out' } else { 'started as it is' }))
    exit $script:result
}
catch {
    Log ('error, starting as it is: ' + $_.Exception.Message)
    exit $CODE_ASIS
}
