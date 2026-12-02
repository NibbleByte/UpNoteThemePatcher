# UpNote Theme Patcher

A custom light theme for the [UpNote](https://getupnote.com) desktop app on Windows and macOS.

UpNote's light theme is plain white, which strains the eyes. This replaces it with soft, warm "paper" tones. The dark theme is left alone.

All colors are in the `upnote-theme.css` file, which you can edit.

The patcher is a small script that is easy to read and modify, and it needs nothing installed besides UpNote. On Windows it patches two files: `app.asar` and `UpNote.exe`. On macOS it patches `UpNote.app` and signs it again.

> **Unofficial.** This project isn't affiliated with or endorsed by UpNote. It modifies the installed app's files, so use it at your own risk. Backups are made automatically, and `--remove` restores the original exactly.

![UpNote Warm Paper Theme](UpNote-Theme-WarmPaper.png)

## Download
Go to the "[Releases](https://github.com/NibbleByte/UpNoteThemePatcher/releases)" section on the right, select a version and, under **Assets**, download `UpNoteThemePatcher-Windows-….zip` or `UpNoteThemePatcher-macOS-….zip`.

## Requirements

Just the UpNote desktop app. Nothing else to install:

- **Windows 10 and 11:** the `.cmd` files run PowerShell scripts (`apply_theme.ps1`, `dump_css.ps1`) with the PowerShell that comes with Windows.
- **macOS:** the `.command` files use only tools that come with macOS.

## Usage on Windows

Double-click `Apply UpNote Theme.cmd`.

The first time, a file browser asks you to locate `UpNote.exe`. A default per-user install is usually in `%LOCALAPPDATA%\Programs\UpNote`. Your choice is saved in `upnote-path.txt`.

The script then closes UpNote, applies the theme and starts UpNote again.

If UpNote was installed for all users (in `C:\Program Files\UpNote`), changing it needs administrator rights, so Windows asks "Do you want to allow this app to make changes to your device?" for Windows PowerShell. Click **Yes**. Only the patching runs as administrator; UpNote itself is started normally.

### Re-apply after an UpNote update

UpNote's auto-updater replaces the patched files, so the white theme comes back after each update. Double-click `Apply UpNote Theme.cmd` again to restore your colors.

### If Windows warns about `Apply UpNote Theme.cmd`

Files from a downloaded zip are marked as coming from the internet, so Windows may show "Windows protected your PC" on the first double-click. Click **More info**, then **Run anyway**. To avoid the warning, right-click the downloaded zip before extracting it, choose **Properties**, tick **Unblock** and click **OK**.

## Usage on macOS

Double-click `Apply UpNote Theme.command`. UpNote is found in `/Applications` (or `~/Applications`); if it's somewhere else, a file browser asks you to locate `UpNote.app`, and your choice is saved in `upnote-path.txt`. The script closes UpNote, applies the theme and starts UpNote again. After that, open UpNote the usual way: the theme is part of the app.

**The first time**, macOS shows two dialogs:

1. **Your password**, so the patcher can replace UpNote in Applications. The App Store copy of UpNote belongs to the system; the patched copy belongs to you, so later theme changes don't need the password.
2. **"UpNote" differs from previously opened versions** (on macOS 26, "UpNote was changed"). Click **Open Anyway**. This lets the patched UpNote keep using your notes, settings and login. macOS asks once, and may ask again after a macOS upgrade.

Applying another theme or re-applying after editing the CSS is quiet: no password and no dialog.

### After an UpNote update

An App Store update installs a fresh, unpatched UpNote, so the white theme comes back. Double-click `Apply UpNote Theme.command` again. The fresh copy belongs to the system, so macOS asks for your password once more. The patcher then keeps the new version as the original for `--remove`.

If the App Store doesn't offer an update for the patched UpNote, run `--remove` first, update, then apply the theme again.

### If macOS blocks `Apply UpNote Theme.command`

Downloaded files are checked by Gatekeeper, and the patcher isn't signed by an Apple-registered developer, so the first double-click may be blocked. You only need to get past this once:

- **macOS 15 (Sequoia) and later:** the message says Apple "could not verify" the file. Click **Done**, open **System Settings → Privacy & Security**, scroll down to the message about `Apply UpNote Theme.command`, click **Open Anyway** and confirm.
- **macOS 14 (Sonoma) and earlier:** right-click the file, choose **Open**, then **Open** again.

Or skip this by running the patcher from Terminal, which Gatekeeper doesn't check:

```bash
cd ~/Downloads/UpNoteThemePatcher   # wherever you unzipped it
zsh "Apply UpNote Theme.command"
```

The same applies to `Dump UpNote CSS.command`. If macOS says a file isn't executable, run `chmod +x *.command` in the patcher folder.

### Good to know on macOS

- **Sign in with Apple doesn't work in the patched UpNote.** That feature needs Apple's signature for UpNote, which a patched app can't have. If you sign in with Apple, stay signed in, or use `--remove` to sign in and then apply the theme again. Other sign-in methods and syncing are unaffected.
- **What's stored where:** the patcher keeps the original App Store UpNote (for `--remove`) and its signing certificate in `~/Library/Application Support/UpNoteThemePatcher`. The certificate is created on this Mac, used only to sign the patched UpNote, and kept in its own keychain file there, not in your login keychain. To clean up completely, run `--remove` and then delete that folder.
- **Security note:** macOS lets the patched UpNote use UpNote's data because it's signed with that local certificate. Anyone who can read that folder in your account could, in theory, sign another app the same way. If that matters to you, delete the folder after patching; the next re-apply then creates a new certificate, and macOS asks "Open Anyway" once more.

## Command-line options

```text
"Apply UpNote Theme.cmd" [--css PATH] [--remove] [--browse] [--no-restart] [UpNoteInstallDir]      (Windows)
./"Apply UpNote Theme.command" [--css PATH] [--remove] [--browse] [--no-restart] [UpNote.app]    (macOS)
```

| Option | Effect |
| --- | --- |
| `--css PATH` | Apply this theme file instead of the default `upnote-theme.css`. The path can be absolute or relative. |
| `--remove` | Restore UpNote's original look. |
| `--browse` | Ask for the `UpNote.exe` (Windows) or `UpNote.app` (macOS) location even if one is already known. |
| `--no-restart` | Don't close or start UpNote. UpNote must already be closed. |
| `UpNoteInstallDir` | Use this folder (on macOS, the path of `UpNote.app`) and skip the lookup. Not saved. |

UpNote is looked for in this order: the `UpNoteInstallDir` argument, the script's own folder (Windows), the location saved in `upnote-path.txt`, `/Applications` and `~/Applications` (macOS), and finally the file browser. Only the UpNote copy at that location is closed and restarted.

To switch between several themes, keep each in its own CSS file and apply the one you want, for example `"Apply UpNote Theme.cmd" --css themes\blue.css`. Applying a theme replaces the previous one.

To get a double-clickable file for a theme on Windows, create `Apply UpNote Theme - Custom.cmd` next to the original (it's ignored by git) with:

```bat
@echo off
call "%~dp0Apply UpNote Theme.cmd" --css themes\warm-paper-light.css %*
```

On macOS, create `Apply UpNote Theme - Custom.command` next to the original (it's ignored by git) with:

```bash
#!/bin/zsh
exec "${0:A:h}/Apply UpNote Theme.command" --css themes/warm-paper-light.css
```

and make it executable with `chmod +x "Apply UpNote Theme - Custom.command"`.

## Customizing colors

Edit `upnote-theme.css`, then run `Apply UpNote Theme` (`.cmd` on Windows, `.command` on macOS) again. The colors you'll most likely want to change:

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

Double-click `Dump UpNote CSS.cmd` (Windows) or `Dump UpNote CSS.command` (macOS). It writes readable files to the `upnote-css` folder:

- `theme-variables.css`: every theme color variable, with its light and dark value and the selectors that use it. Start here.
- `styles.css`, `renderer.css` and the rest: UpNote's full stylesheets, formatted one rule per line, for targeting specific elements.

The folder opens when it's done.

## How it works

UpNote is an Electron app with no built-in support for custom CSS, so the patcher modifies it directly.

### Windows

`Apply UpNote Theme.cmd` runs `apply_theme.ps1`, which:

1. **Injects the CSS.** It appends `upnote-theme.css` to the app's stylesheet (`dist/electron/renderer.css`) inside `resources\app.asar`, between `/*UPNOTE-THEME-START*/` and `/*UPNOTE-THEME-END*/` markers. Re-running replaces that block, so it never duplicates.
2. **Rebuilds the archive.** It rewrites `app.asar` with corrected file offsets and an updated SHA-256 integrity entry for the modified stylesheet.
3. **Updates the integrity hash in `UpNote.exe`.** UpNote turns on Electron's asar integrity check, which compares `app.asar` against a hash embedded in `UpNote.exe`. The script replaces that 64-character hash in place, so the file size doesn't change.

On the first run against an unmodified install, it saves `app.asar.bak` and `UpNote.exe.bak` next to the originals.

If it can't write to the UpNote folder (an install for all users), it closes UpNote, runs itself again with administrator rights only for the patching, shows that run's output, and then starts UpNote normally.

Patching `UpNote.exe` invalidates its digital signature. Windows still runs it, and the next UpNote update installs a newly signed exe.

### macOS

The same CSS injection as on Windows, but the integrity hash lives in `UpNote.app/Contents/Info.plist`, which is covered by the app's code signature. So `Apply UpNote Theme.command`:

1. **Builds a patched copy** of `UpNote.app` in `~/Library/Application Support/UpNoteThemePatcher/staging`: new `app.asar`, new hash in `Info.plist`. The `.command` edits `app.asar` with JavaScript for Automation, which is built into macOS.
2. **Signs it again** with a local certificate. The certificate is created on first use and stays the same afterwards, which is why macOS asks "Open Anyway" once instead of after every re-apply. Entitlements that need Apple's provisioning for UpNote (Sign in with Apple, keychain sharing, associated domains) are dropped; the rest, including the App Sandbox, are kept, so UpNote keeps using the same data folder.
3. **Swaps it into place.** The first time (and after each App Store update), the App Store copy is moved to `UpNote.app.original` in the same folder, which needs your password. Later re-applies just replace your own patched copy.

`--remove` puts `UpNote.app.original` back, unchanged and still signed by UpNote's developer.
