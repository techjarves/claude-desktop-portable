@echo off
rem Windows launcher for the Claude Code portable kit. Double-click it.
rem First run on Windows sets up runtime\windows-x64 (one time); later runs start at once.
setlocal
set "KIT=%~dp0"
if "%KIT:~-1%"=="\" set "KIT=%KIT:~0,-1%"
title Claude Code portable kit
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%KIT%\scripts\lib\kit-windows.ps1" -Kit "%KIT%"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" pause
exit /b %RC%
