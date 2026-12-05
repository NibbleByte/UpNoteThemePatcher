<#
  Dump UpNote CSS (Windows)

  Extracts UpNote's own stylesheets into readable files, as a reference for
  writing themes ("Dump UpNote CSS.cmd" then opens the folder).

  Usually started by double-clicking "Dump UpNote CSS.cmd". Needs nothing
  besides Windows (Windows PowerShell 5.1).

  Usage: dump_css.ps1 [--browse] [UpNoteInstallDir]

  Writes to the upnote-css folder next to this script:
    theme-variables.css   every theme color variable, with its light and dark
                          value and the CSS selectors that use it
    *.css                 UpNote's full stylesheets, formatted one rule per line

  The output comes from your installed UpNote version, with any theme added by
  apply_theme.ps1 stripped out. It is UpNote's code, so it is git-ignored and
  not part of this repository.
#>

# Shared helpers and settings (Find-InstallDir, $START/$END markers, ...).
. (Join-Path $PSScriptRoot 'apply_theme.ps1')

$OUT_DIR = Join-Path $HERE 'upnote-css'
$CSS_DIR = @('dist', 'electron')

function Read-AsarCss([string]$asarPath) {
    # Return @{ Sheets = ordered {filename: css text} for dist/electron/*.css; Version = UpNote version }
    $asar = [IO.File]::ReadAllBytes($asarPath)
    $headerPickleSize = [BitConverter]::ToUInt32($asar, 4)
    $headerLen = [int][BitConverter]::ToUInt32($asar, 12)
    $header = $UTF8.GetString($asar, 16, $headerLen) | ConvertFrom-Json
    $base = 8 + $headerPickleSize
    $read = { param($entry) $UTF8.GetString($asar, $base + [long]$entry.offset, [int]$entry.size) }

    $folder = $header
    foreach ($part in $CSS_DIR) { $folder = $folder.files.$part }
    $sheets = [ordered]@{}
    foreach ($p in $folder.files.PSObject.Properties) {
        $entry = $p.Value
        if ($p.Name.EndsWith('.css') -and $entry.PSObject.Properties['offset'] -and
            -not ($entry.PSObject.Properties['unpacked'] -and $entry.unpacked)) {
            $sheets[$p.Name] = & $read $entry
        }
    }
    $version = '?'
    try {
        $pkg = (& $read $header.files.'package.json') | ConvertFrom-Json
        if ($pkg.version) { $version = $pkg.version }
    } catch { }
    return @{ Sheets = $sheets; Version = $version }
}

function Remove-InjectedTheme([string]$css) {
    $si = $css.IndexOf($START, [StringComparison]::Ordinal)
    if ($si -lt 0) { return $css }
    $ei = $css.IndexOf($END, $si, [StringComparison]::Ordinal)
    return $css.Substring(0, $si) + $(if ($ei -ge 0) { $css.Substring($ei + $END.Length) } else { '' })
}

function Split-TopLevel([string]$text, [char]$sep) {
    # Split on sep, ignoring separators inside quotes or parentheses.
    $parts = New-Object System.Collections.Generic.List[string]
    $cur = New-Object System.Text.StringBuilder
    $depth = 0; $quote = [char]0
    foreach ($ch in $text.ToCharArray()) {
        if ($quote -ne [char]0) {
            if ($ch -eq $quote) { $quote = [char]0 }
        } elseif ($ch -eq '"' -or $ch -eq "'") {
            $quote = $ch
        } elseif ($ch -eq '(') {
            $depth++
        } elseif ($ch -eq ')') {
            $depth--
        } elseif ($ch -eq $sep -and $depth -eq 0) {
            $parts.Add($cur.ToString()); [void]$cur.Clear()
            continue
        }
        [void]$cur.Append($ch)
    }
    $parts.Add($cur.ToString())
    return , $parts
}

function Format-Css([string]$css) {
    # Pretty-print minified CSS: one declaration per line, nested blocks indented.
    $out = New-Object System.Collections.Generic.List[string]
    $buf = New-Object System.Text.StringBuilder
    $depth = 0; $paren = 0; $quote = [char]0
    $css = [regex]::Replace($css, '/\*.*?\*/', '', 'Singleline')

    $flushDecls = {
        param([string]$text)
        foreach ($decl in (Split-TopLevel $text ';')) {
            $decl = $decl.Trim()
            if ($decl) { $out.Add(('  ' * $depth) + $decl + ';') }
        }
    }

    foreach ($ch in $css.ToCharArray()) {
        if ($quote -ne [char]0) {
            [void]$buf.Append($ch)
            if ($ch -eq $quote) { $quote = [char]0 }
            continue
        }
        if ($ch -eq '"' -or $ch -eq "'") { $quote = $ch }
        elseif ($ch -eq '(') { $paren++ }
        elseif ($ch -eq ')') { $paren-- }

        if ($paren -eq 0 -and $ch -eq '{') {
            # anything before the last ';' is a declaration (e.g. @import, @charset)
            $pieces = Split-TopLevel $buf.ToString() ';'
            $selector = $pieces[$pieces.Count - 1]
            $pieces.RemoveAt($pieces.Count - 1)
            . $flushDecls ($pieces -join ';')
            $selector = ((Split-TopLevel $selector ',') | ForEach-Object { $_.Trim() }) -join ', '
            $out.Add(('  ' * $depth) + $selector.Trim() + ' {')
            $depth++
            [void]$buf.Clear()
        } elseif ($paren -eq 0 -and $ch -eq '}') {
            . $flushDecls $buf.ToString()
            $depth = [Math]::Max($depth - 1, 0)
            $out.Add(('  ' * $depth) + '}')
            if ($depth -eq 0) { $out.Add('') }
            [void]$buf.Clear()
        } else {
            [void]$buf.Append($ch)
        }
    }
    . $flushDecls $buf.ToString()
    return ($out -join "`n") + "`n"
}

function Get-ThemeBlock([string]$css, [string]$selector) {
    # Return ordered {variable: value} declared in the first `selector{...}` rule.
    $result = [ordered]@{}
    $m = [regex]::Match($css, '(?:^|[}\s,])' + [regex]::Escape($selector) + '\{([^}]*)\}')
    if (-not $m.Success) { return $result }
    foreach ($decl in (Split-TopLevel $m.Groups[1].Value ';')) {
        $colon = $decl.IndexOf(':')
        $name = if ($colon -ge 0) { $decl.Substring(0, $colon).Trim() } else { $decl.Trim() }
        $value = if ($colon -ge 0) { $decl.Substring($colon + 1).Trim() } else { '' }
        if ($name.StartsWith('--')) { $result[$name] = $value }
    }
    return $result
}

function Get-VariableUsage([string]$allCss) {
    # Return {variable: [selectors that use var(variable)]}.
    $usage = @{}
    $flat = [regex]::Replace($allCss, '/\*.*?\*/', '', 'Singleline')
    foreach ($m in [regex]::Matches($flat, '([^{}]+)\{([^{}]*)\}')) {
        $parts = @((Split-TopLevel $m.Groups[1].Value ',') | ForEach-Object { [regex]::Replace($_.Trim(), '\s+', ' ') })
        if ($parts[0].StartsWith('@')) { continue }
        $vars = @([regex]::Matches($m.Groups[2].Value, 'var\((--[\w-]+)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
        foreach ($var in $vars) {
            if (-not $usage.ContainsKey($var)) { $usage[$var] = New-Object System.Collections.Generic.List[string] }
            $selectors = $usage[$var]
            foreach ($p in $parts) { if ($p -and -not $selectors.Contains($p)) { $selectors.Add($p) } }
        }
    }
    return $usage
}

function Build-VariablesReference($sheets, [string]$version) {
    $combined = @($sheets.Values) -join "`n"
    $light = Get-ThemeBlock $combined '.light-theme'
    $dark = Get-ThemeBlock $combined '.dark-theme'
    $usage = Get-VariableUsage $combined
    $names = @($light.Keys) + @($dark.Keys | Where-Object { -not $light.Contains($_) })
    $width = ($names | Measure-Object -Property Length -Maximum).Maximum + 1

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.AddRange([string[]]@(
            '/* ==========================================================================',
            "   UpNote theme variables (UpNote $version)",
            '   Generated by "Dump UpNote CSS" from your installed UpNote. Reference only.',
            '',
            '   Copy any variable into the .light-theme.light-theme block of your',
            '   theme CSS (.dark-theme.dark-theme for a dark theme) and add',
            '   !important to change it.',
            '   Each line: light value; then the dark value and the selectors using it.',
            '   ========================================================================== */',
            '',
            '.light-theme {'))
    foreach ($name in $names) {
        $value = if ($light.Contains($name)) { $light[$name] } else { '(dark theme only)' }
        $used = @()
        if ($usage.ContainsKey($name)) { $used = @($usage[$name]) }
        $shown = ($used | Select-Object -First 3) -join ', '
        if ($used.Count -gt 3) { $shown += ", +$($used.Count - 3) more" }
        if (-not $shown) { $shown = '-' }
        $darkValue = if ($dark.Contains($name)) { $dark[$name] } else { '-' }
        $lines.Add("  $(($name + ':').PadRight($width)) $value;")
        $lines.Add("  /* dark: $darkValue | used by: $shown */")
    }
    $lines.Add('}')
    return ($lines -join "`n") + "`n"
}

function Invoke-Dump([string[]]$argv) {
    $browse = $argv -contains '--browse'
    $positional = @($argv | Where-Object { -not $_.StartsWith('--') })
    $installDir = Find-InstallDir $(if ($positional) { $positional[0] } else { '' }) $browse
    $asarPath = Join-Path $installDir 'resources\app.asar'

    $raw = Read-AsarCss $asarPath
    $sheets = [ordered]@{}
    foreach ($name in $raw.Sheets.Keys) { $sheets[$name] = Remove-InjectedTheme $raw.Sheets[$name] }

    [void](New-Item -ItemType Directory -Force -Path $OUT_DIR)
    foreach ($name in $sheets.Keys) {
        $text = "/* UpNote stylesheet dist/electron/$name - reference only, generated by `"Dump UpNote CSS`" */`n`n" + (Format-Css $sheets[$name])
        [IO.File]::WriteAllText((Join-Path $OUT_DIR $name), $text, $UTF8)
    }
    [IO.File]::WriteAllText((Join-Path $OUT_DIR 'theme-variables.css'), (Build-VariablesReference $sheets $raw.Version), $UTF8)

    Write-Host "Wrote $($sheets.Count + 1) files to $OUT_DIR"
    Write-Host 'Start with theme-variables.css - it lists every color you can change.'
}

try { Invoke-Dump $args }
catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
