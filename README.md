# UpNote Theme Patcher

Custom color themes for the [UpNote](https://getupnote.com) desktop app on Windows and macOS.

UpNote's light theme is plain white, which strains the eyes. The patcher comes with a soft, warm "paper" theme and a collection of other light and dark themes. A small window shows them with a screenshot of each, so you can pick one and apply it with a click.

Each theme is a CSS file in the `themes` folder. You can edit them or add your own.

The patcher is a small script that is easy to read and modify, and it needs nothing installed besides UpNote. On Windows it patches two files: `app.asar` and `UpNote.exe`. On macOS it patches `UpNote.app` and signs it again.

> **Unofficial.** This project isn't affiliated with or endorsed by UpNote. It modifies the installed app's files, so use it at your own risk. Backups are made automatically, and **Remove** restores the original exactly.

![UpNote Warm Paper Theme](UpNote-Theme-WarmPaper.png)

## Download
Go to the "[Releases](https://github.com/NibbleByte/UpNoteThemePatcher/releases)" section on the right, select a version and, under **Assets**, download `UpNoteThemePatcher-Windows-….zip` or `UpNoteThemePatcher-macOS-….zip`.

## Requirements

Just the UpNote desktop app. Nothing else to install. Works on Windows 10 or later and macOS.

## Usage

Double-click `Apply UpNote Theme` (`.cmd` on Windows, `.command` on macOS). A window opens:

- **On the left**, every theme in the `themes` folder and its subfolders, e.g. `Light/WJM_nord (light).css`.
- **On the right**, a screenshot of the selected theme.
- **At the bottom**, the current theme, with **Remove** and **Reapply** for it, and **Apply** for the selected theme.

| Button | Effect |
| --- | --- |
| **Apply** | Applies the selected theme and makes it the current one. Double-clicking a theme does the same. |
| **Reapply** | Applies the current theme again, e.g. after you edited its CSS or after an UpNote update. |
| **Remove** | Restores UpNote's original look. |

Each of them closes UpNote, patches it and starts it again. The window stays open, so you can try several themes in a row; close it when you're done.

**Match UpNote's appearance to the theme.** Light themes restyle UpNote's light mode and dark themes restyle its dark mode, so after applying a dark theme, switch UpNote to dark mode (and to light mode for a light theme). The other mode keeps UpNote's original look.

The first time, the patcher asks where UpNote is if it can't find it (see the platform notes below). The current theme and the UpNote location are saved in `upnote-settings.txt` next to the patcher.

### After an UpNote update

An update replaces the patched UpNote, so the white theme comes back. Open the patcher and click **Reapply**.

### Notes for Windows

The first time, a file browser asks you to locate `UpNote.exe`. A default per-user install is usually in `%LOCALAPPDATA%\Programs\UpNote`.

If UpNote was installed for all users (in `C:\Program Files\UpNote`), changing it needs administrator rights, so Windows asks "Do you want to allow this app to make changes to your device?" for Windows PowerShell each time you apply or remove a theme. Click **Yes**. Only the patching runs as administrator; UpNote itself is started normally.

### Notes for macOS

UpNote is found in `/Applications` (or `~/Applications`); if it's somewhere else, a file browser asks you to locate `UpNote.app`. After applying a theme, open UpNote the usual way: the theme is part of the app.

**The first time**, macOS shows two dialogs:

1. **Your password**, so the patcher can replace UpNote in Applications. The App Store copy of UpNote belongs to the system; the patched copy belongs to you, so later theme changes don't need the password.
2. **"UpNote" differs from previously opened versions** (on macOS 26, "UpNote was changed"). Click **Open Anyway**. This lets the patched UpNote keep using your notes, settings and login. macOS asks once, and may ask again after a macOS upgrade.

Applying another theme or re-applying after editing the CSS is quiet: no password and no dialog.

After an App Store update, the fresh copy belongs to the system again, so macOS asks for your password once more when you click **Reapply**. The patcher then keeps the new version as the original for **Remove**. If the App Store doesn't offer an update for the patched UpNote, click **Remove** first, update, then apply the theme again.

#### If macOS blocks `Apply UpNote Theme.command`

Downloaded files are checked by Gatekeeper, and the patcher isn't signed by an Apple-registered developer, so the first double-click may be blocked. You only need to get past this once:

- **macOS 15 (Sequoia) and later:** the message says Apple "could not verify" the file. Click **Done**, open **System Settings → Privacy & Security**, scroll down to the message about `Apply UpNote Theme.command`, click **Open Anyway** and confirm.
- **macOS 14 (Sonoma) and earlier:** right-click the file, choose **Open**, then **Open** again.

Or skip this by running the patcher from Terminal, which Gatekeeper doesn't check:

```bash
cd ~/Downloads/UpNoteThemePatcher   # wherever you unzipped it
zsh "Apply UpNote Theme.command"
```

The same applies to `Dump UpNote CSS.command`. If macOS says a file isn't executable, run `chmod +x *.command` in the patcher folder.

#### Good to know on macOS

- **Sign in with Apple doesn't work in the patched UpNote.** That feature needs Apple's signature for UpNote, which a patched app can't have. If you sign in with Apple, stay signed in, or click **Remove** to sign in and then apply the theme again. Other sign-in methods and syncing are unaffected.
- **What's stored where:** the patcher keeps the original App Store UpNote (for **Remove**) and its signing certificate in `~/Library/Application Support/UpNoteThemePatcher`. The certificate is created on this Mac, used only to sign the patched UpNote, and kept in its own keychain file there, not in your login keychain. To clean up completely, click **Remove** and then delete that folder.

## Command-line options

The patcher can also run without the window:

```text
"Apply UpNote Theme.cmd" [--css PATH] [--remove] [--browse] [--no-restart] [UpNoteInstallDir]    (Windows)
./"Apply UpNote Theme.command" [--css PATH] [--remove] [--browse] [--no-restart] [UpNote.app]    (macOS)
```

| Option | Effect |
| --- | --- |
| `--css PATH` | Apply this theme file right away, without the window, and make it the current theme. The path can be absolute or relative. |
| `--remove` | Restore UpNote's original look, without the window. |
| `--browse` | Ask for the `UpNote.exe` (Windows) or `UpNote.app` (macOS) location even if one is already known. |
| `--no-restart` | Don't close or start UpNote. UpNote must already be closed. |
| `UpNoteInstallDir` | Use this folder (on macOS, the path of `UpNote.app`) and skip the lookup. Not saved. |

Without `--css` or `--remove`, the window opens.

UpNote is looked for in this order: the `UpNoteInstallDir` argument, the script's own folder (Windows), the location saved in `upnote-settings.txt`, `/Applications` and `~/Applications` (macOS), and finally the file browser. Only the UpNote copy at that location is closed and restarted.

To get a double-clickable file that applies one theme without the window, on Windows create `Apply UpNote Theme - Custom.cmd` next to the original (it's ignored by git) with:

```bat
@echo off
call "%~dp0Apply UpNote Theme.cmd" --css "themes\warm_paper (light).css" %*
```

On macOS, create `Apply UpNote Theme - Custom.command` next to the original (it's ignored by git) with:

```bash
#!/bin/zsh
exec "${0:A:h}/Apply UpNote Theme.command" --css "themes/warm_paper (light).css"
```

and make it executable with `chmod +x "Apply UpNote Theme - Custom.command"`.

## Adding and customizing themes

To add a theme, put its CSS file in the `themes` folder or any subfolder, e.g. `themes/Light/my-theme.css`. To show a screenshot for it, save the image next to it with the same name: `my-theme.png` (or `.jpg`). It appears in the list the next time you open the patcher.

To change a theme, edit its CSS file, then open the patcher and click **Apply** (or **Reapply** if it's the current theme). The colors you'll most likely want to change:

| Area | Where in `themes/warm_paper (light).css` |
| --- | --- |
| Note editor background | `.light-theme .note-detail` → `--app-background-color` |
| Note list background | `.light-theme .notes-list, …` → `--app-background-color` |
| Sidebar background | `.light-theme .side-bar-wrapper, …` → both `--app-background-color` and `background-color` |
| Top bar | `--windows-bar-background-color` |
| Selected note | `--note-selected-color` |
| Menus and dropdowns | `--menu-background-color` |
| Main text | `--primary-text-color` |

UpNote builds its whole UI from CSS variables, so other parts of the app can be restyled the same way. The comments in the theme files group the variables by area.

A theme for UpNote's dark mode uses the same rules with `.dark-theme` in place of `.light-theme` (see the themes in `themes/Dark`).

### See all available styles

To see everything you can change, extract UpNote's own stylesheets from your installed version:

Double-click `Dump UpNote CSS.cmd` (Windows) or `Dump UpNote CSS.command` (macOS). It writes readable files to the `upnote-css` folder:

- `theme-variables.css`: every theme color variable, with its light and dark value and the selectors that use it. Start here.
- `styles.css`, `renderer.css` and the rest: UpNote's full stylesheets, formatted one rule per line, for targeting specific elements.

The folder opens when it's done.

## How it works

UpNote is an Electron app with no built-in support for custom CSS, so the patcher modifies it directly. The window lists the themes and runs the same patching code as the command line.

### Windows

`Apply UpNote Theme.cmd` runs `apply_theme.ps1`, which opens the window from `theme_picker.ps1` (built with Windows Forms, which comes with Windows). Applying a theme:

1. **Injects the CSS.** It appends the theme's CSS to the app's stylesheet (`dist/electron/renderer.css`) inside `resources\app.asar`, between `/*UPNOTE-THEME-START*/` and `/*UPNOTE-THEME-END*/` markers. Re-running replaces that block, so it never duplicates.
2. **Rebuilds the archive.** It rewrites `app.asar` with corrected file offsets and an updated SHA-256 integrity entry for the modified stylesheet.
3. **Updates the integrity hash in `UpNote.exe`.** UpNote turns on Electron's asar integrity check, which compares `app.asar` against a hash embedded in `UpNote.exe`. The script replaces that 64-character hash in place, so the file size doesn't change.

On the first run against an unmodified install, it saves `app.asar.bak` and `UpNote.exe.bak` next to the originals.

If it can't write to the UpNote folder (an install for all users), it closes UpNote, runs itself again with administrator rights only for the patching, shows that run's output, and then starts UpNote normally.

Patching `UpNote.exe` invalidates its digital signature. Windows still runs it, and the next UpNote update installs a newly signed exe.

### macOS

`Apply UpNote Theme.command` opens the window from `theme_picker.js`, built with AppKit (the macOS window toolkit) through JavaScript for Automation, which comes with macOS. The window doesn't change UpNote itself: each button runs `Apply UpNote Theme.command` again with `--css` or `--remove`, as you could from Terminal, and shows its progress in the status bar. The full output also appears in the Terminal window behind it.

The CSS injection is the same as on Windows, but the integrity hash lives in `UpNote.app/Contents/Info.plist`, which is covered by the app's code signature. So applying a theme:

1. **Builds a patched copy** of `UpNote.app` in `~/Library/Application Support/UpNoteThemePatcher/staging`: new `app.asar`, new hash in `Info.plist`. The `.command` edits `app.asar` with JavaScript for Automation, which is built into macOS.
2. **Signs it again** with a local certificate. The certificate is created on first use and stays the same afterwards, which is why macOS asks "Open Anyway" once instead of after every re-apply. Entitlements that need Apple's provisioning for UpNote (Sign in with Apple, keychain sharing, associated domains) are dropped; the rest, including the App Sandbox, are kept, so UpNote keeps using the same data folder.
3. **Swaps it into place.** The first time (and after each App Store update), the App Store copy is moved to `UpNote.app.original` in the same folder, which needs your password. Later re-applies just replace your own patched copy.

**Remove** puts `UpNote.app.original` back, unchanged and still signed by UpNote's developer.
