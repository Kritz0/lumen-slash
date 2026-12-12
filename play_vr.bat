@echo off
rem VR mode (OpenXR). SteamVR must be the active OpenXR runtime (SteamVR > Settings > Developer).
rem Start SteamVR first and wait until the headset shows up, then run this file.
set GODOT=C:\Tools\Godot4.8\Godot_v4.8-stable_win64_console.exe
"%GODOT%" --path "%~dp0" --xr-mode on --verbose > "%~dp0vr_log.txt" 2>&1
echo.
echo --- OpenXR lines from the log (full log: vr_log.txt) ---
findstr /i "openxr xr_ error" "%~dp0vr_log.txt"
pause
