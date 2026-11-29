# UpNote Theme Patcher

A custom light theme for the [UpNote](https://getupnote.com) desktop app on Windows.

UpNote's light theme is plain white, which strains the eyes. This replaces it with soft, warm "paper" tones. The dark theme is left alone.

All colors are in the `upnote-theme.css` file, which you can edit.

The patcher is a small Python script with no dependencies, easy to read and modify. It patches two files: `app.asar` and `UpNote.exe`.

> **Unofficial.** This project isn't affiliated with or endorsed by UpNote. It modifies the installed app's files, so use it at your own risk. Backups are made automatically, and `--remove` restores the original exactly.

![UpNote Warm Paper Theme](UpNote-Theme-WarmPaper.png)

## Download
Just go to the "[Releases](https://github.com/NibbleByte/UpNoteThemePatcher/releases)" section on the right, select a version and download the source code (zip).

## Requirements

- Windows with the UpNote desktop app installed
- Python 3 (standard library only, no packages to install)

To install Python, use [python.org](https://www.python.org/downloads/) or:

```powershell
winget install Python.Python.3.13
```

## Usage

Double-click `Apply UpNote Theme.cmd`.

The first time, a file browser asks you to locate `UpNote.exe`. A default per-user install is usually in `%LOCALAPPDATA%\Programs\UpNote`. Your choice is saved in `upnote-path.txt`.

The script then closes UpNote, applies the theme and starts UpNote again.

### Re-apply after an UpNote update

UpNote's auto-updater replaces the patched files, so the white theme comes back after each update. Double-click `Apply UpNote Theme.cmd` again to restore your colors.

### Command-line options

```text
python apply_theme.py [--css PATH] [--remove] [--browse] [--no-restart] [UpNoteInstallDir]
```

| Option | Effect |
| --- | --- |
| `--css PATH` | Apply this theme file instead of the default `upnote-theme.css`. The path can be absolute or relative. |
| `--remove` | Restore UpNote's original look. |
| `--browse` | Ask for the `UpNote.exe` location even if one is already known. |
| `--no-restart` | Don't close or start UpNote. UpNote must already be closed. |
| `UpNoteInstallDir` | Use this folder and skip the lookup. Not saved. |

UpNote is looked for in this order: the `UpNoteInstallDir` argument, the script's own folder, the location saved in `upnote-path.txt`, and finally the file browser. Only the UpNote copy at that location is closed and restarted.

To switch between several themes, keep each in its own CSS file and apply the one you want, for example `python apply_theme.py --css themes\blue.css`. Applying a theme replaces the previous one.

## Customizing colors

Edit `upnote-theme.css`, then run `Apply UpNote Theme.cmd` again. The colors you'll most likely want to change:

| Area | Where in `upnote-theme.css` |
| --- | --- |
| Note editor background | `.light-theme .note-detail` → `--app-background-color` |
| Note list background | `.light-theme .notes-list, …` → `--app-background-color` |
| Sidebar background | `.light-theme .side-bar-wrapper, …` → both `--app-background-color` and `background-color` |
| Top bar | `--windows-bar-background-color` |
| Selected note | `--note-selected-color` |
| Menus and dropdowns | `--menu-background-color` |
| Main text | `--primary-text-color` |

UpNote builds its whole UI from CSS variables, so other parts of the app can be restyled the same way. The comments in `upnote-theme.css` group the variables by area.

### See all available styles

To see everything you can change, extract UpNote's own stylesheets from your installed version:

```text
python dump_css.py
```

This writes readable files to the `upnote-css` folder:

- `theme-variables.css`: every theme color variable, with its light and dark value and the selectors that use it. Start here.
- `styles.css`, `renderer.css` and the rest: UpNote's full stylesheets, formatted one rule per line, for targeting specific elements.

## How it works

UpNote is an Electron app with no built-in support for custom CSS, so `apply_theme.py` patches it directly:

1. **Injects the CSS.** It appends `upnote-theme.css` to the app's stylesheet (`dist/electron/renderer.css`) inside `resources\app.asar`, between `/*UPNOTE-THEME-START*/` and `/*UPNOTE-THEME-END*/` markers. Re-running replaces that block, so it never duplicates.
2. **Rebuilds the archive.** It rewrites `app.asar` with corrected file offsets and an updated SHA-256 integrity entry for the modified stylesheet.
3. **Updates the integrity hash in `UpNote.exe`.** UpNote turns on Electron's asar integrity check, which compares `app.asar` against a hash embedded in `UpNote.exe`. The script replaces that 64-character hash in place, so the file size doesn't change.

On the first run against an unmodified install, it saves `app.asar.bak` and `UpNote.exe.bak` next to the originals.

Patching `UpNote.exe` invalidates its digital signature. Windows still runs it, and the next UpNote update installs a newly signed exe.
