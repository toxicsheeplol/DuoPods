@echo off
setlocal
cd /d "%~dp0"
where zig >nul 2>nul || (echo Bitte Zig 0.14.1 in PATH bereitstellen. & exit /b 1)
zig rc /fo DuoPods.res DuoPods.rc
if errorlevel 1 exit /b 1
zig c++ -target x86_64-windows-gnu -std=c++17 -Os -fno-exceptions -fno-rtti -DUNICODE -D_UNICODE -DNOMINMAX -Wl,--subsystem,windows DuoPods.cpp DuoPods.res -lole32 -luuid -lgdi32 -luser32 -lshell32 -lgdiplus -lmmdevapi -lwinmm -ladvapi32 -lbthprops -lapi-ms-win-core-winrt-l1-1-0 -lapi-ms-win-core-winrt-string-l1-1-0 -o DuoPods.exe
if errorlevel 1 exit /b 1
echo DuoPods.exe wurde erstellt.
