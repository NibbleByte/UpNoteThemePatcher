@echo off
rem Applies upnote-theme.css to UpNote (closes and restarts UpNote as needed).
rem Re-run after editing the CSS or after UpNote updates itself.
rem Options (can be combined):
rem   --remove   restore the original look
rem   --browse   pick the UpNote.exe location again
rem Prefer the "py" launcher (python.org installs), fall back to "python".
set "PY=python"
where py >nul 2>&1 && set "PY=py -3"
%PY% "%~dp0apply_theme.py" %*
if errorlevel 1 ( pause & exit /b 1 )
rem Keep the result message on screen for a moment before the window closes.
ping -n 4 127.0.0.1 >nul
