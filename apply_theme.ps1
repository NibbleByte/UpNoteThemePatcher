<#
  Apply UpNote Theme (Windows)

  Injects a theme CSS into UpNote's app.asar (appended to renderer.css) and
  updates the asar integrity hash embedded in UpNote.exe. Safe to re-run: the
  previously injected block is replaced, never duplicated.

  Usually started by double-clicking "Apply UpNote Theme.cmd". Needs nothing
  besides Windows: it runs on the Windows PowerShell 5.1 that comes with
  Windows 10 and 11.

  Usage: apply_theme.ps1 [--css PATH] [--remove] [--browse] [--no-restart] [UpNoteInstallDir]

    --css PATH    theme CSS to apply (default: upnote-theme.css next to this script);
                  relative paths are tried against the current folder, then this script's folder
    --remove      restore UpNote's original look
    --browse      ask for the UpNote.exe location even if one is already known
    --no-restart  don't close/start UpNote (it must not be running)

  Where UpNote is looked for, in order:
    1. the UpNoteInstallDir argument
    2. this script's own folder (if UpNote.exe is right next to it)
    3. the location chosen last time (saved in upnote-path.txt)
    4. otherwise a file browser opens so you can pick UpNote.exe
#>

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

$HERE = $PSScriptRoot
$SAVED_PATH_FILE = Join-Path $HERE 'upnote-path.txt'
$DEFAULT_CSS = 'upnote-theme.css'
$EXE_NAME = 'UpNote.exe'
$TARGET = @('dist', 'electron', 'renderer.css')
$START = "`n/*UPNOTE-THEME-START*/`n"
$END = "`n/*UPNOTE-THEME-END*/`n"
$UTF8 = New-Object System.Text.UTF8Encoding($false)

function Stop-WithError([string]$msg) {
    Write-Host "ERROR: $msg" -ForegroundColor Red   # Write-Host also reaches the log of an elevated run
    exit 1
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
    if (-not $forceBrowse -and (Test-Path -LiteralPath $SAVED_PATH_FILE -PathType Leaf)) {
        $saved = (Read-TextFile $SAVED_PATH_FILE).Trim()
        if (Test-InstallDir $saved) { return $saved }
        Write-Host "Saved UpNote location no longer valid: $saved"
    }
    while ($true) {
        $picked = Select-UpNoteExe
        if (-not $picked) { Stop-WithError 'No UpNote.exe selected - nothing changed.' }
        if (Test-InstallDir $picked) {
            [IO.File]::WriteAllText($SAVED_PATH_FILE, "$picked`n", $UTF8)
            Write-Host "Using UpNote at: $picked (remembered in $(Split-Path -Leaf $SAVED_PATH_FILE))"
            return $picked
        }
        Write-Host "That folder doesn't look like an UpNote install (needs $EXE_NAME and resources\app.asar): $picked"
    }
}

# ---------------------------------------------------------------------------
# Closing / starting UpNote (only the copy in the install folder)
# ---------------------------------------------------------------------------

function Get-UpNoteProcessIds([string]$exePath) {
    $want = [IO.Path]::GetFullPath($exePath)
    return @(Get-Process -Name UpNote -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -and ([IO.Path]::GetFullPath($_.Path) -eq $want) } |
        ForEach-Object { $_.Id })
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
    if (-not $cssArg) {
        $path = Join-Path $HERE $DEFAULT_CSS
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            Stop-WithError "$DEFAULT_CSS not found next to the script - use --css to pick a theme file."
        }
        return $path
    }
    if ([IO.Path]::IsPathRooted($cssArg)) { $candidates = @($cssArg) }
    else { $candidates = @((Join-Path (Get-Location).ProviderPath $cssArg), (Join-Path $HERE $cssArg)) }
    foreach ($path in $candidates) {
        if (Test-Path -LiteralPath $path -PathType Leaf) { return [IO.Path]::GetFullPath($path) }
    }
    Stop-WithError "Theme CSS not found: $cssArg"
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
    $cssArg = ''; $installArg = ''; $remove = $false; $browse = $false; $restart = $true
    for ($i = 0; $i -lt $argv.Count; $i++) {
        switch ($argv[$i]) {
            '--css' {
                if ($i + 1 -ge $argv.Count) { Stop-WithError '--css needs a file path' }
                $cssArg = $argv[++$i]
            }
            '--remove' { $remove = $true }
            '--browse' { $browse = $true }
            '--no-restart' { $restart = $false }
            { $_ -in '-h', '--help', '-?', '/?' } {
                Get-Content -LiteralPath $PSCommandPath -TotalCount 25 | Select-Object -Skip 1 | ForEach-Object { $_ -replace '^  ', '' }
                exit 0
            }
            default {
                if ($argv[$i].StartsWith('-')) { Stop-WithError "Unknown option: $($argv[$i])" }
                $installArg = $argv[$i]
            }
        }
    }

    $cssPath = if ($remove) { '' } else { Resolve-CssPath $cssArg }
    $installDir = Find-InstallDir $installArg $browse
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
        return
    }
    if ($css -ceq $originalCss) {
        Write-Host 'Theme already up to date - nothing to do.'
        if ($restart -and -not (Get-UpNoteProcessIds $exePath)) { Start-Process -FilePath $exePath }  # make sure UpNote is open
        return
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
        $childArgs = @('--no-restart')
        if ($remove) { $childArgs += '--remove' } else { $childArgs += '--css', $cssPath }
        $childArgs += $installDir
        $code = Invoke-Elevated $childArgs
        if ($restart) { Start-Process -FilePath $exePath }   # restarted with normal rights, also if nothing changed
        exit $code
    }

    # ---- backups of the pristine install (refreshed after each UpNote update)
    if (-not $wasPatched) {
        Copy-Item -LiteralPath $asarPath -Destination "$asarPath.bak" -Force
        Copy-Item -LiteralPath $exePath -Destination "$exePath.bak" -Force
        Write-Host 'Backed up original app.asar and UpNote.exe (*.bak).'
    }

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

    $exe = [IO.File]::Open($exePath, 'Open', 'ReadWrite')
    try {
        $exe.Position = $hashPos + $prefix.Length
        $hashBytes = [Text.Encoding]::ASCII.GetBytes($newHash)
        $exe.Write($hashBytes, 0, $hashBytes.Length)
    } finally { $exe.Dispose() }

    Write-Host $(if ($remove) { 'Custom theme removed.' } else { 'Custom theme applied.' })
    if ($restart) { Start-Process -FilePath $exePath }
}

# Run only when started directly, not when dump_css.ps1 dot-sources this file for its helpers.
if ($MyInvocation.InvocationName -ne '.') { Invoke-Main $args }
