@echo off
rem Extracts UpNote's own stylesheets into the upnote-css folder, as a reference
rem for writing upnote-theme.css, and opens that folder.
rem Option: --browse  pick the UpNote.exe location again
rem The work is done by dump_css.ps1, using the PowerShell built into Windows.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0dump_css.ps1" %*
if errorlevel 1 ( pause & exit /b 1 )
start "" "%~dp0upnote-css"
