<#
  Theme picker window (Windows), used by apply_theme.ps1.

  Opens when "Apply UpNote Theme.cmd" is started without --css. Lists every
  .css file in the themes folder and its subfolders, shows the screenshot saved
  next to the selected one (same name, .png or .jpg), and applies themes with
  the same code as the command line (Invoke-Patch in apply_theme.ps1).

  Built with Windows Forms, which comes with Windows. Nothing is downloaded.
#>

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

function Get-ThemeList {
    # Names of all themes, e.g. 'dark\nord.css', sorted.
    if (-not (Test-Path -LiteralPath $THEMES_DIR -PathType Container)) { return @() }
    return @(Get-ChildItem -LiteralPath $THEMES_DIR -Filter *.css -Recurse -File |
        ForEach-Object { Get-ThemeName $_.FullName } | Sort-Object)
}

function Find-Screenshot([string]$cssPath) {
    # The image next to a theme, with the same name, or ''.
    foreach ($ext in '.png', '.jpg', '.jpeg') {
        $path = [IO.Path]::ChangeExtension($cssPath, $ext)
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    return ''
}

function Get-ThemeMode([string]$cssPath) {
    # Which UpNote appearance a theme restyles: 'Light Mode' if its rules only
    # use .light-theme, 'Dark Mode' if only .dark-theme, 'Mixed' for both or none.
    $css = [regex]::Replace([IO.File]::ReadAllText($cssPath), '/\*.*?\*/', '', 'Singleline')   # ignore comments
    $light = $css -match '\.light-theme\b'
    $dark = $css -match '\.dark-theme\b'
    if ($light -eq $dark) { return 'Mixed' }
    if ($light) { return 'Light Mode' } else { return 'Dark Mode' }
}

function Read-Image([string]$path) {
    # Load an image without keeping the file locked.
    $stream = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($path))
    return [Drawing.Image]::FromStream($stream)
}

function Show-ThemePicker([string]$installDir, [bool]$restart) {
    # Sharp text on scaled (high-DPI) screens; otherwise Windows stretches the window and it looks blurry.
    if (-not ('UpNoteThemePatcher.Dpi' -as [type])) {
        Add-Type -Namespace UpNoteThemePatcher -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
    }
    [void][UpNoteThemePatcher.Dpi]::SetProcessDPIAware()
    [Windows.Forms.Application]::EnableVisualStyles()

    # Shared with the event handlers below, which may change it.
    $state = @{ Current = (Read-Settings).Theme }

    # ---- window layout ----------------------------------------------------
    $form = New-Object Windows.Forms.Form -Property @{
        Text          = 'UpNote Theme Patcher'
        StartPosition = 'CenterScreen'
        Font          = New-Object Drawing.Font('Segoe UI', 9)
    }
    $graphics = $form.CreateGraphics()
    $scale = $graphics.DpiX / 96   # sizes below are for a 100% scaled screen
    $graphics.Dispose()
    $form.Size = New-Object Drawing.Size([int](1100 * $scale), [int](700 * $scale))
    $form.MinimumSize = New-Object Drawing.Size([int](600 * $scale), [int](400 * $scale))

    # Left: theme list. Right: screenshot, or a note when there is none.
    $split = New-Object Windows.Forms.SplitContainer -Property @{ Dock = 'Fill' }
    $list = New-Object Windows.Forms.ListBox -Property @{ Dock = 'Fill'; IntegralHeight = $false }
    $picture = New-Object Windows.Forms.PictureBox -Property @{ Dock = 'Fill'; SizeMode = 'Zoom' }
    $noPicture = New-Object Windows.Forms.Label -Property @{
        Dock = 'Fill'; TextAlign = 'MiddleCenter'; ForeColor = [Drawing.SystemColors]::GrayText
    }
    $split.Panel1.Controls.Add($list)
    $split.Panel2.Controls.Add($picture)
    $split.Panel2.Controls.Add($noPicture)

    # Bottom bar. Under the list: the current theme. Under the screenshot: the
    # buttons for the current theme on the left, the selected theme's mode
    # and Apply on the right.
    $bar = New-Object Windows.Forms.TableLayoutPanel -Property @{
        Dock = 'Bottom'; AutoSize = $true; ColumnCount = 5; RowCount = 1
        Padding = New-Object Windows.Forms.Padding([int](6 * $scale))
    }
    $labelColumn = New-Object Windows.Forms.ColumnStyle('Absolute', 0)   # width follows the list, see $alignBar
    [void]$bar.ColumnStyles.Add($labelColumn)
    1..2 | ForEach-Object { [void]$bar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize'))) }
    [void]$bar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))   # the selected theme's mode
    [void]$bar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
    # Two lines: "Current theme:" and the theme's name, so longer names fit.
    $currentLabel = New-Object Windows.Forms.Label -Property @{
        Dock = 'Fill'; TextAlign = 'MiddleLeft'; AutoEllipsis = $true; Height = [int](40 * $scale)
    }
    # Left of Apply: which UpNote appearance (light or dark mode) the selected theme is for.
    $modeLabel = New-Object Windows.Forms.Label -Property @{ Dock = 'Fill'; TextAlign = 'MiddleRight'; AutoEllipsis = $true }
    $buttonSize = New-Object Drawing.Size([int](90 * $scale), [int](28 * $scale))
    $removeButton = New-Object Windows.Forms.Button -Property @{ Text = 'Remove'; Size = $buttonSize; Anchor = 'None' }
    $reapplyButton = New-Object Windows.Forms.Button -Property @{ Text = 'Reapply'; Size = $buttonSize; Anchor = 'None' }
    $applyButton = New-Object Windows.Forms.Button -Property @{ Text = 'Apply'; Size = $buttonSize; Anchor = 'None' }
    $bar.Controls.Add($currentLabel, 0, 0)
    $bar.Controls.Add($removeButton, 1, 0)
    $bar.Controls.Add($reapplyButton, 2, 0)
    $bar.Controls.Add($modeLabel, 3, 0)
    $bar.Controls.Add($applyButton, 4, 0)

    # Very bottom: what the last action did.
    $statusBar = New-Object Windows.Forms.StatusStrip -Property @{ SizingGrip = $false }
    $status = New-Object Windows.Forms.ToolStripStatusLabel -Property @{ Spring = $true; TextAlign = 'MiddleLeft' }
    [void]$statusBar.Items.Add($status)

    $form.Controls.Add($split)
    $form.Controls.Add($bar)
    $form.Controls.Add($statusBar)
    $split.BringToFront()   # the list and screenshot fill the space the bars leave
    $split.SplitterDistance = [int](320 * $scale)
    # Line the Remove button up with the screenshot's left edge, also when the divider is dragged.
    $alignBar = { $labelColumn.Width = $split.SplitterDistance + $split.SplitterWidth - $bar.Padding.Left - $removeButton.Margin.Left }
    & $alignBar
    $split.add_SplitterMoved($alignBar)
    $form.AcceptButton = $applyButton   # Enter
    $form.KeyPreview = $true            # Esc closes the window
    $form.add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq 'Escape') { $form.Close() } })

    # ---- behavior -----------------------------------------------------------
    $showCurrent = {
        $currentLabel.Text = "Current theme:`n" + $(if ($state.Current) { $state.Current } else { "(none - UpNote's original look)" })
        $reapplyButton.Enabled = [bool]$state.Current
        $removeButton.Enabled = [bool]$state.Current
        $applyButton.Enabled = $list.SelectedIndex -ge 0
    }

    $showScreenshot = {
        $old = $picture.Image
        $picture.Image = $null
        if ($old) { $old.Dispose() }
        $noPicture.Text = ''
        $modeLabel.Text = ''
        if ($list.SelectedIndex -ge 0) {
            $cssPath = Get-ThemePath $list.SelectedItem
            try { $modeLabel.Text = 'Theme based on: ' + (Get-ThemeMode $cssPath) } catch { }
            $image = Find-Screenshot $cssPath
            if ($image) {
                try { $picture.Image = Read-Image $image }
                catch { $noPicture.Text = "Can't show the screenshot: $($_.Exception.Message)" }
            } else {
                $noPicture.Text = 'No screenshot for this theme'
            }
        }
        $hasImage = [bool]$picture.Image
        $picture.Visible = $hasImage
        $noPicture.Visible = -not $hasImage
    }

    $applyTheme = {
        # Apply the named theme, or restore UpNote's original look if $name is ''.
        param([string]$name)
        $form.UseWaitCursor = $true
        $form.Enabled = $false   # no clicks while UpNote is being patched
        $status.Text = if ($name) { "Applying $name..." } else { 'Removing the custom theme...' }
        $form.Refresh()
        try {
            $cssPath = ''
            if ($name) {
                $cssPath = Get-ThemePath $name
                if (-not (Test-Path -LiteralPath $cssPath -PathType Leaf)) { Stop-WithError "Theme file not found: $cssPath" }
            }
            Write-Host ''
            $result = Invoke-Patch $cssPath $installDir $restart
            Update-Settings @{ Theme = $name }
            $state.Current = $name
            $status.Text = switch ($result) {
                'applied' { "Applied $name." }
                'removed' { "Custom theme removed - UpNote has its original look." }
                default { if ($name) { "$name is already applied - nothing changed." } else { 'No custom theme to remove - nothing changed.' } }
            }
        } catch {
            $title = if ($name) { 'Theme not applied' } else { 'Theme not removed' }
            $status.Text = "$($title): $($_.Exception.Message)"
            Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
            [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, $title, 'OK', 'Error')
        } finally {
            $form.Enabled = $true
            $form.UseWaitCursor = $false
            & $showCurrent
        }
    }

    $list.add_SelectedIndexChanged({ & $showScreenshot; & $showCurrent })
    $list.add_DoubleClick({ if ($list.SelectedIndex -ge 0) { & $applyTheme $list.SelectedItem } })
    $applyButton.add_Click({ if ($list.SelectedIndex -ge 0) { & $applyTheme $list.SelectedItem } })
    $reapplyButton.add_Click({ if ($state.Current) { & $applyTheme $state.Current } })
    $removeButton.add_Click({ & $applyTheme '' })
    $form.add_Shown({ $form.Activate() })   # in front of the console window

    # ---- fill in and show -------------------------------------------------
    $themes = Get-ThemeList
    foreach ($theme in $themes) { [void]$list.Items.Add($theme) }
    if ($themes) {
        $at = [Array]::IndexOf([string[]]$themes, $state.Current)   # select the current theme, if it's in the list
        $list.SelectedIndex = [Math]::Max($at, 0)
        $status.Text = "$($themes.Count) themes in $THEMES_DIR"
    } else {
        $status.Text = "No .css files found in $THEMES_DIR"
    }
    & $showScreenshot
    & $showCurrent

    Write-Host 'Pick a theme in the UpNote Theme Patcher window.'
    try { [void]$form.ShowDialog() }
    finally {
        if ($picture.Image) { $picture.Image.Dispose() }
        $form.Dispose()
    }
}
