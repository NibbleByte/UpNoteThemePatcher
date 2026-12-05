@echo off
rem Opens a window for picking a theme from the themes folder and applies it to
rem UpNote (closes and restarts UpNote as needed).
rem Re-run after editing the CSS or after UpNote updates itself.
rem Options (can be combined):
rem   --css PATH  apply this theme file right away, without the window
rem   --remove    restore the original look
rem   --browse    pick the UpNote.exe location again
rem The work is done by apply_theme.ps1, using the PowerShell built into Windows.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0apply_theme.ps1" %*
rem Exit code 2: the theme window was closed, nothing more to show.
if errorlevel 2 exit /b 0
if errorlevel 1 ( pause & exit /b 1 )
rem Keep the result message on screen for a moment before the window closes.
ping -n 4 127.0.0.1 >nul
