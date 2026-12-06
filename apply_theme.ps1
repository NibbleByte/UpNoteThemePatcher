<#
  Apply UpNote Theme (Windows)

  Injects a theme CSS into UpNote's app.asar (appended to renderer.css) and
  updates the asar integrity hash embedded in UpNote.exe. Safe to re-run: the
  previously injected block is replaced, never duplicated.

  Usually started by double-clicking "Apply UpNote Theme.cmd", which opens a
  window for picking one of the themes in the themes folder (theme_picker.ps1).
  Needs nothing besides Windows: it runs on the Windows PowerShell 5.1 that
  comes with Windows 10 and 11.

  Usage: apply_theme.ps1 [--css PATH] [--remove] [--browse] [--no-restart] [UpNoteInstallDir]

    --css PATH    apply this theme CSS right away, without the window;
                  relative paths are tried against the current folder, then this script's folder
    --remove      restore UpNote's original look
    --browse      ask for the UpNote.exe location even if one is already known
    --no-restart  don't close/start UpNote (it must not be running)

  Where UpNote is looked for, in order:
    1. the UpNoteInstallDir argument
    2. this script's own folder (if UpNote.exe is right next to it)
    3. the location chosen last time (saved in upnote-settings.txt)
    4. the default installs: %LOCALAPPDATA%\Programs\UpNote (for the current
       user), then %ProgramFiles%\UpNote (for all users)
    5. otherwise a file browser opens so you can pick UpNote.exe

  upnote-settings.txt has two lines: the current theme (its path inside the
  themes folder) and the full path of UpNote.exe.
#>

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

$HERE = $PSScriptRoot
$SETTINGS_FILE = Join-Path $HERE 'upnote-settings.txt'
$THEMES_DIR = Join-Path $HERE 'themes'
$EXE_NAME = 'UpNote.exe'
$TARGET = @('dist', 'electron', 'renderer.css')
$START = "`n/*UPNOTE-THEME-START*/`n"
$END = "`n/*UPNOTE-THEME-END*/`n"
$UTF8 = New-Object System.Text.UTF8Encoding($false)

# UpNote (an Electron app) attaches to the console window it was started from,
# which keeps that window open until UpNote quits, and closing the window
# kills UpNote. This Electron setting stops that for the UpNote started here.
$env:ELECTRON_NO_ATTACH_CONSOLE = '1'

function Stop-WithError([string]$msg) {
    # Abort the current action. On the command line the message is printed and
    # the script exits (see the end of this file); the theme picker shows it
    # and stays open.
    throw $msg
}

function Get-Sha256Hex([byte[]]$data, [int]$offset = 0, [int]$count = -1) {
    if ($count -lt 0) { $count = $data.Length - $offset }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = $sha.ComputeHash($data, $offset, $count) } finally { $sha.Dispose() }
    return -join ($hash | ForEach-Object { $_.ToString('x2') })
}

function Read-TextFile([string]$path) {
    # Read a text file saved by any editor: UTF-8 with or without BOM, UTF-16
    # (detected by its BOM), or the legacy ANSI encoding older Notepad used.
    try {
        return [IO.File]::ReadAllText($path, (New-Object System.Text.UTF8Encoding($false, $true)))
    } catch [System.Text.DecoderFallbackException] {
        return [IO.File]::ReadAllText($path, [Text.Encoding]::Default)
    }
}

# ---------------------------------------------------------------------------
# Settings (upnote-settings.txt) and theme names
# ---------------------------------------------------------------------------

function Read-Settings {
    # Line 1: the current theme, line 2: the full path of UpNote.exe. Either may be empty.
    $settings = @{ Theme = ''; UpNoteExe = '' }
    if (Test-Path -LiteralPath $SETTINGS_FILE -PathType Leaf) {
        $lines = @((Read-TextFile $SETTINGS_FILE) -split "`r?`n")
        $settings.Theme = $lines[0].Trim()
        if ($lines.Count -gt 1) { $settings.UpNoteExe = $lines[1].Trim() }
    }
    return $settings
}

function Update-Settings([hashtable]$changes) {
    # Change some settings, e.g. @{ Theme = 'light\nord.css' }, and keep the rest.
    $settings = Read-Settings
    foreach ($key in $changes.Keys) { $settings[$key] = $changes[$key] }
    [IO.File]::WriteAllText($SETTINGS_FILE, "$($settings.Theme)`n$($settings.UpNoteExe)`n", $UTF8)
}

function Get-ThemeName([string]$cssPath) {
    # How a theme is shown and saved: its path inside the themes folder
    # (e.g. light\nord.css), or its full path if it is somewhere else.
    $full = [IO.Path]::GetFullPath($cssPath)
    $root = $THEMES_DIR.TrimEnd('\') + '\'
    if ($full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { return $full.Substring($root.Length) }
    return $full
}

function Get-ThemePath([string]$name) {
    # The reverse of Get-ThemeName.
    if ([IO.Path]::IsPathRooted($name)) { return $name }
    return Join-Path $THEMES_DIR $name
}

# ---------------------------------------------------------------------------
# Finding the UpNote install
# ---------------------------------------------------------------------------

function Test-InstallDir([string]$path) {
    return [bool]$path -and (Test-Path -LiteralPath (Join-Path $path $EXE_NAME) -PathType Leaf) `
        -and (Test-Path -LiteralPath (Join-Path $path 'resources\app.asar') -PathType Leaf)
}

function Select-UpNoteExe {
    # Show a Windows 'Open' dialog for UpNote.exe; return its folder or ''.
    $startDir = @("$env:LOCALAPPDATA\Programs", $env:ProgramFiles, $HERE) |
        Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -First 1
    Write-Host 'Where is UpNote installed? Please select UpNote.exe in the window that opens.'
    Write-Host "(Usually in $env:LOCALAPPDATA\Programs\UpNote,"
    Write-Host " or in $env:ProgramFiles\UpNote if it was installed for all users)"
    Add-Type -AssemblyName System.Windows.Forms
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }  # keep the dialog above the console
    $dialog = New-Object System.Windows.Forms.OpenFileDialog -Property @{
        Title            = 'Locate UpNote.exe'
        InitialDirectory = $startDir
        Filter           = "UpNote|$EXE_NAME|Programs|*.exe"
    }
    try {
        if ($dialog.ShowDialog($owner) -ne [System.Windows.Forms.DialogResult]::OK) { return '' }
        return Split-Path -Parent $dialog.FileName
    } finally {
        $dialog.Dispose(); $owner.Dispose()
    }
}

function Find-InstallDir([string]$cliDir, [bool]$forceBrowse) {
    if ($cliDir) {
        if (-not (Test-InstallDir $cliDir)) { Stop-WithError "No UpNote install found in: $cliDir" }
        return (Resolve-Path -LiteralPath $cliDir).ProviderPath
    }
    if (Test-InstallDir $HERE) { return $HERE }
    $savedExe = (Read-Settings).UpNoteExe
    if (-not $forceBrowse -and $savedExe) {
        $saved = Split-Path -Parent $savedExe
        if (Test-InstallDir $saved) { return $saved }
        Write-Host "Saved UpNote location no longer valid: $savedExe"
    }
    if (-not $forceBrowse) {
        # The default installs: for the current user, then for all users.
        foreach ($dir in (Join-Path $env:LOCALAPPDATA 'Programs\UpNote'), (Join-Path $env:ProgramFiles 'UpNote')) {
            if (Test-InstallDir $dir) {
                Update-Settings @{ UpNoteExe = (Join-Path $dir $EXE_NAME) }
                Write-Host "Using UpNote at: $dir (remembered in $(Split-Path -Leaf $SETTINGS_FILE))"
                return $dir
            }
        }
    }
    while ($true) {
        $picked = Select-UpNoteExe
        if (-not $picked) { Stop-WithError 'No UpNote.exe selected - nothing changed.' }
        if (Test-InstallDir $picked) {
            Update-Settings @{ UpNoteExe = (Join-Path $picked $EXE_NAME) }
            Write-Host "Using UpNote at: $picked (remembered in $(Split-Path -Leaf $SETTINGS_FILE))"
            return $picked
        }
        Write-Host "That folder doesn't look like an UpNote install (needs $EXE_NAME and resources\app.asar): $picked"
    }
}

# ---------------------------------------------------------------------------
# Closing / starting UpNote (only the copy in the install folder)
# ---------------------------------------------------------------------------

function Get-UpNoteProcessIds([string]$exePath) {
    # All running processes of the UpNote at $exePath. A process that was left
    # suspended (UpNote sometimes leaves a helper behind when it closes) reports
    # no path, so its command line, which starts with the exe path, is checked too.
    $want = [IO.Path]::GetFullPath($exePath)
    return @(Get-CimInstance Win32_Process -Filter "Name='$EXE_NAME'" | Where-Object {
            $path = $_.ExecutablePath
            if (-not $path -and $_.CommandLine -match '^\s*"([^"]+)"') { $path = $Matches[1] }
            $path -and ([IO.Path]::GetFullPath($path) -eq $want)
        } | ForEach-Object { [int]$_.ProcessId })
}

function Close-UpNote([string]$exePath) {
    # Close UpNote politely, then forcibly if needed.
    $ids = Get-UpNoteProcessIds $exePath
    if (-not $ids) { return }
    Write-Host 'Closing UpNote...'
    # Ask UpNote's windows to close. Run hidden: taskkill always complains about
    # UpNote's background processes (they have no window), which is harmless.
    Start-Process -FilePath taskkill.exe -ArgumentList ($ids | ForEach-Object { '/pid', $_ }) -WindowStyle Hidden -Wait
    for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep -Milliseconds 500
        if (-not (Get-UpNoteProcessIds $exePath)) { return }
    }
    Get-UpNoteProcessIds $exePath | ForEach-Object { Stop-Process -Id $_ -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1
    if (Get-UpNoteProcessIds $exePath) { Stop-WithError 'Could not close UpNote - close it manually and try again.' }
}

# ---------------------------------------------------------------------------
# Administrator rights (UpNote installed for all users, in Program Files)
# ---------------------------------------------------------------------------

function Test-CanWrite([string]$folder) {
    # True if this process may create files in the folder.
    try {
        $probe = [IO.File]::Create((Join-Path $folder '.upnote-theme-write-test'), 1, [IO.FileOptions]::DeleteOnClose)
        $probe.Dispose()
        return $true
    } catch [UnauthorizedAccessException] {
        return $false
    } catch {
        return $true   # some other problem: not a permission one, so let the real write decide
    }
}

function Test-IsAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-Elevated([string[]]$scriptArgs) {
    # Run this script again with administrator rights (Windows asks the user)
    # and show its output here. Returns its exit code.
    $quote = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $log = Join-Path $env:TEMP "upnote-theme-$PID.log"
    $command = '& ' + (& $quote $PSCommandPath) + ' ' + (($scriptArgs | ForEach-Object { & $quote $_ }) -join ' ') +
        ' *> ' + (& $quote $log) + '; exit $LASTEXITCODE'
    try {
        $child = Start-Process -FilePath powershell.exe -Verb RunAs -WindowStyle Hidden -Wait -PassThru `
            -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command $command"
    } catch {
        Write-Host 'Administrator rights were not granted - nothing changed.'
        return 1
    }
    if (Test-Path -LiteralPath $log) {
        # the first run already showed which theme is applied
        Get-Content -LiteralPath $log | Where-Object { -not $_.StartsWith('Theme: ') } | ForEach-Object { Write-Host $_ }
        Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    }
    return $child.ExitCode
}

# ---------------------------------------------------------------------------
# Patching
# ---------------------------------------------------------------------------

function Resolve-CssPath([string]$cssArg) {
    # Absolute path of the theme CSS. Relative paths are tried against the
    # current folder first, then this script's folder.
    if ([IO.Path]::IsPathRooted($cssArg)) { $candidates = @($cssArg) }
    else { $candidates = @((Join-Path (Get-Location).ProviderPath $cssArg), (Join-Path $HERE $cssArg)) }
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path -PathType Leaf) { return [IO.Path]::GetFullPath($path) }
    }
    Stop-WithError "Theme CSS not found: $cssArg"
}

function Open-ForWriting([string]$path) {
    # Open a file for writing. Right after UpNote closes, another program
    # (e.g. a virus scanner) may still have UpNote.exe open for a moment, so
    # keep trying for up to 10 seconds.
    for ($try = 1; ; $try++) {
        try { return [IO.File]::Open($path, 'Open', 'ReadWrite', 'Read') }
        catch [IO.IOException] {
            if ($try -ge 20) {
                Stop-WithError "$(Split-Path -Leaf $path) is in use by another program - nothing changed. Try again in a moment."
            }
            if ($try -eq 1) { Write-Host "Waiting for $(Split-Path -Leaf $path) to be released..." }
            Start-Sleep -Milliseconds 500
        }
    }
}

function Find-AsciiInFile([string]$path, [string]$text) {
    # Byte position of an ASCII string in a (large) file, or -1. Reads in chunks.
    $chunkSize = 16MB
    $overlap = $text.Length - 1
    $latin1 = [Text.Encoding]::GetEncoding(28591)  # one char per byte
    $buffer = New-Object byte[] ($chunkSize + $overlap)
    $stream = [IO.File]::OpenRead($path)
    try {
        $filled = 0; $base = 0L
        while ($true) {
            $read = $stream.Read($buffer, $filled, $buffer.Length - $filled)
            $total = $filled + $read
            if ($total -lt $text.Length) { return -1 }
            $pos = $latin1.GetString($buffer, 0, $total).IndexOf($text, [StringComparison]::Ordinal)
            if ($pos -ge 0) { return $base + $pos }
            if ($read -eq 0) { return -1 }
            # keep the last few bytes, in case the text spans two chunks
            [Array]::Copy($buffer, $total - $overlap, $buffer, 0, $overlap)
            $base += $total - $overlap
            $filled = $overlap
        }
    } finally { $stream.Dispose() }
}

function Invoke-Main([string[]]$argv) {
    $cssArg = ''; $installArg = ''; $remove = $false; $browse = $false; $restart = $true; $saveTheme = $true
    for ($i = 0; $i -lt $argv.Count; $i++) {
        switch ($argv[$i]) {
            '--css' {
                if ($i + 1 -ge $argv.Count) { Stop-WithError '--css needs a file path' }
                $cssArg = $argv[++$i]
            }
            '--remove' { $remove = $true }
            '--browse' { $browse = $true }
            '--no-restart' { $restart = $false }
            '--elevated' { $saveTheme = $false }   # internal: the administrator run; the normal run saves the theme
            { $_ -in '-h', '--help', '-?', '/?' } {
                $lines = @(Get-Content -LiteralPath $PSCommandPath)
                $lines[1..([Array]::IndexOf($lines, '#>') - 1)] | ForEach-Object { $_ -replace '^  ', '' }
                exit 0
            }
            default {
                if ($argv[$i].StartsWith('-')) { Stop-WithError "Unknown option: $($argv[$i])" }
                $installArg = $argv[$i]
            }
        }
    }

    $cssPath = if ($cssArg -and -not $remove) { Resolve-CssPath $cssArg } else { '' }
    $installDir = Find-InstallDir $installArg $browse

    if ($remove -or $cssPath) {
        [void](Invoke-Patch $cssPath $installDir $restart)
        if ($saveTheme) { Update-Settings @{ Theme = $(if ($cssPath) { Get-ThemeName $cssPath } else { '' }) } }
        return
    }

    # No theme given: open the window for picking one.
    . (Join-Path $HERE 'theme_picker.ps1')
    Show-ThemePicker $installDir $restart
    exit 2   # tells "Apply UpNote Theme.cmd" to close right away: the window already showed the results
}

function Invoke-Patch([string]$cssPath, [string]$installDir, [bool]$restart) {
    # Apply the theme CSS at $cssPath, or restore the original look if it is ''.
    # Returns 'applied', 'removed' or 'unchanged'; stops with an error otherwise.
    $remove = -not $cssPath
    $asarPath = Join-Path $installDir 'resources\app.asar'
    $exePath = Join-Path $installDir $EXE_NAME
    if ($cssPath) { Write-Host "Theme: $cssPath" }

    # ---- read asar: [uint32 4][uint32 pickleSize][uint32 payload][uint32 strLen][header JSON]... data
    $asar = [IO.File]::ReadAllBytes($asarPath)
    $headerPickleSize = [BitConverter]::ToUInt32($asar, 4)
    $headerLen = [int][BitConverter]::ToUInt32($asar, 12)
    $dataBase = 8 + $headerPickleSize
    $oldHeader = $UTF8.GetString($asar, 16, $headerLen)

    $node = $oldHeader | ConvertFrom-Json
    foreach ($part in $TARGET) {
        $files = $node.PSObject.Properties['files']
        $child = if ($files) { $files.Value.PSObject.Properties[$part] } else { $null }
        if (-not $child) { Stop-WithError 'renderer.css not found in app.asar' }
        $node = $child.Value
    }
    $cssOffset = [long]$node.offset
    $cssSize = [long]$node.size
    $cssStart = $dataBase + $cssOffset

    $originalCss = $UTF8.GetString($asar, $cssStart, $cssSize)
    $css = $originalCss
    $wasPatched = $css.Contains($START)
    $si = $css.IndexOf($START, [StringComparison]::Ordinal)
    if ($si -ge 0) {
        $ei = $css.IndexOf($END, $si, [StringComparison]::Ordinal)
        $css = $css.Substring(0, $si) + $(if ($ei -ge 0) { $css.Substring($ei + $END.Length) } else { '' })
    }
    if (-not $remove) {
        $css += $START + (Read-TextFile $cssPath) + $END
    }
    if ($remove -and -not $wasPatched) {
        Write-Host 'No custom theme to remove - UpNote already has its original look.'
        if ($restart -and -not (Get-UpNoteProcessIds $exePath)) { Start-Process -FilePath $exePath }
        return 'unchanged'
    }
    if ($css -ceq $originalCss) {
        Write-Host 'Theme already up to date - nothing to do.'
        if ($restart -and -not (Get-UpNoteProcessIds $exePath)) { Start-Process -FilePath $exePath }  # make sure UpNote is open
        return 'unchanged'
    }
    $newCss = $UTF8.GetBytes($css)
    $delta = $newCss.Length - $cssSize

    # ---- new header: renderer.css gets its new size and integrity, and every
    #      file stored after it in the archive moves by the size difference
    $blockSize = 4MB
    if ($node.PSObject.Properties['integrity'] -and $node.integrity.blockSize) { $blockSize = [int]$node.integrity.blockSize }
    $blocks = @()
    for ($b = 0; $b -lt $newCss.Length; $b += $blockSize) {
        $blocks += Get-Sha256Hex $newCss $b ([Math]::Min($blockSize, $newCss.Length - $b))
    }
    if (-not $blocks) { $blocks = @(Get-Sha256Hex $newCss) }
    $entry = '"renderer.css":{"size":' + $newCss.Length + ',"offset":"' + $cssOffset + '","integrity":{"algorithm":"SHA256","hash":"' +
        (Get-Sha256Hex $newCss) + '","blockSize":' + $blockSize + ',"blocks":[' + (($blocks | ForEach-Object { '"' + $_ + '"' }) -join ',') + ']}}'

    $entryPattern = '"renderer\.css":\{[^{}]*"offset":"' + $cssOffset + '"[^{}]*(\{[^{}]*\}[^{}]*)?\}'
    $found = [regex]::Matches($oldHeader, $entryPattern)
    if ($found.Count -ne 1) { Stop-WithError 'Could not locate renderer.css in the app.asar header - unknown UpNote build, nothing changed.' }
    $newHeader = $oldHeader.Substring(0, $found[0].Index) + $entry + $oldHeader.Substring($found[0].Index + $found[0].Length)
    $newHeader = [regex]::Replace($newHeader, '"offset":"(\d+)"', {
            param($m)
            $off = [long]$m.Groups[1].Value
            if ($off -gt $cssOffset) { '"offset":"' + ($off + $delta) + '"' } else { $m.Value }
        })
    $newHeaderBytes = $UTF8.GetBytes($newHeader)

    $padded = [int]([Math]::Floor((4 + $newHeaderBytes.Length + 3) / 4) * 4)
    $headerPickle = New-Object byte[] (4 + $padded)   # zero-filled padding
    [BitConverter]::GetBytes([uint32]$padded).CopyTo($headerPickle, 0)
    [BitConverter]::GetBytes([uint32]$newHeaderBytes.Length).CopyTo($headerPickle, 4)
    $newHeaderBytes.CopyTo($headerPickle, 8)
    $sizePickle = New-Object byte[] 8
    [BitConverter]::GetBytes([uint32]4).CopyTo($sizePickle, 0)
    [BitConverter]::GetBytes([uint32]$headerPickle.Length).CopyTo($sizePickle, 4)

    # ---- locate integrity hash inside UpNote.exe
    $oldHash = Get-Sha256Hex ($UTF8.GetBytes($oldHeader))
    $newHash = Get-Sha256Hex $newHeaderBytes
    $prefix = '"value":"'
    $hashPos = Find-AsciiInFile $exePath ($prefix + $oldHash + '"')
    if ($hashPos -lt 0) { Stop-WithError 'asar integrity hash not found in UpNote.exe - unknown UpNote build, nothing changed.' }

    # ---- close UpNote before writing (its files are locked while it runs)
    if ($restart) { Close-UpNote $exePath }
    elseif (Get-UpNoteProcessIds $exePath) { Stop-WithError 'UpNote is running - close it first (or run without --no-restart).' }

    # ---- an install for all users (in Program Files) can only be changed with
    #      administrator rights: let an elevated copy of this script do the
    #      writing, while UpNote is closed and restarted normally from here
    if (-not (Test-CanWrite (Split-Path -Parent $asarPath)) -and -not (Test-IsAdmin)) {
        Write-Host 'UpNote is installed for all users, so changing it needs administrator rights.'
        Write-Host 'Please click "Yes" if Windows asks whether to allow changes.'
        $childArgs = @('--no-restart', '--elevated')
        if ($remove) { $childArgs += '--remove' } else { $childArgs += '--css', $cssPath }
        $childArgs += $installDir
        $code = Invoke-Elevated $childArgs
        if ($restart) { Start-Process -FilePath $exePath }   # restarted with normal rights, also if nothing changed
        if ($code -ne 0) { Stop-WithError $(if ($remove) { 'The theme was not removed.' } else { 'The theme was not applied.' }) }
        return $(if ($remove) { 'removed' } else { 'applied' })
    }

    # ---- backups of the pristine install (refreshed after each UpNote update)
    if (-not $wasPatched) {
        Copy-Item -LiteralPath $asarPath -Destination "$asarPath.bak" -Force
        Copy-Item -LiteralPath $exePath -Destination "$exePath.bak" -Force
        Write-Host 'Backed up original app.asar and UpNote.exe (*.bak).'
    }

    # ---- app.asar and the hash in UpNote.exe must always match, or UpNote
    #      won't start. So open UpNote.exe first: if it can't be written,
    #      nothing has been changed yet.
    $exe = Open-ForWriting $exePath
    try {
        $tmp = "$asarPath.tmp"
        $cssEnd = $cssStart + $cssSize
        $out = [IO.File]::Create($tmp)
        try {
            $out.Write($sizePickle, 0, $sizePickle.Length)
            $out.Write($headerPickle, 0, $headerPickle.Length)
            $out.Write($asar, $dataBase, $cssStart - $dataBase)   # files before renderer.css
            $out.Write($newCss, 0, $newCss.Length)
            $out.Write($asar, $cssEnd, $asar.Length - $cssEnd)    # files after it
        } finally { $out.Dispose() }
        Move-Item -LiteralPath $tmp -Destination $asarPath -Force

        $exe.Position = $hashPos + $prefix.Length
        $hashBytes = [Text.Encoding]::ASCII.GetBytes($newHash)
        $exe.Write($hashBytes, 0, $hashBytes.Length)
    } finally { $exe.Dispose() }

    Write-Host $(if ($remove) { 'Custom theme removed.' } else { 'Custom theme applied.' })
    if ($restart) { Start-Process -FilePath $exePath }
    return $(if ($remove) { 'removed' } else { 'applied' })
}

# Run only when started directly, not when dump_css.ps1 dot-sources this file for its helpers.
if ($MyInvocation.InvocationName -ne '.') {
    try { Invoke-Main $args }
    catch {
        Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red   # Write-Host also reaches the log of an elevated run
        exit 1
    }
}
