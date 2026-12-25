@echo off
rem Copies the mod into Isaac's mods folder, launches Isaac through Steam, and saves Isaac's log.txt into
rem logs\ when the game closes. Start a new run as anyone: the mod restarts it as Aatrox.
rem Afterbirth+ loads mods from Documents\My Games\Binding of Isaac Afterbirth+ Mods (see savedatapath.txt in the game folder).
rem Set ISAAC_DIR / ISAAC_SAVE_DIR / ISAAC_MODS_DIR if yours differ.

setlocal
if "%ISAAC_DIR%"=="" set "ISAAC_DIR=C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth"
if "%ISAAC_SAVE_DIR%"=="" set "ISAAC_SAVE_DIR=%USERPROFILE%\Documents\My Games\Binding of Isaac Afterbirth+"
if "%ISAAC_MODS_DIR%"=="" set "ISAAC_MODS_DIR=%USERPROFILE%\Documents\My Games\Binding of Isaac Afterbirth+ Mods"
set "LOGS=%~dp0logs"

if not exist "%ISAAC_DIR%\isaac-ng.exe" (
    echo Isaac not found at "%ISAAC_DIR%". Set ISAAC_DIR and try again.
    pause
    exit /b 1
)
if not exist "%LOGS%" mkdir "%LOGS%"
for /f %%t in ('powershell -NoProfile -Command "Get-Date -Format yyyy-MM-dd_HH-mm-ss"') do set "STAMP=%%t"

rem Keep the log from the previous session before the game overwrites it.
if exist "%ISAAC_SAVE_DIR%\log.txt" copy /y "%ISAAC_SAVE_DIR%\log.txt" "%LOGS%\previous.log" >nul

rem Isaac's boss bar picture from your own install, for the copy main.lua draws at the top of the screen
rem (mod\resources\gfx\league_bossbar.anm2). Taken from reference\isaac (scripts\extract_isaac.py) if it's there.
set "BOSSBAR_SRC=%~dp0..\reference\isaac\resources\gfx\ui\ui_bosshealthbar.png"
if not exist "%~dp0mod\resources\gfx\generated" mkdir "%~dp0mod\resources\gfx\generated"
if exist "%BOSSBAR_SRC%" copy /y "%BOSSBAR_SRC%" "%~dp0mod\resources\gfx\generated\isaac_bosshealthbar.png" >nul

rem /XF: Isaac keeps the run's League progress (level, ranks, gold, items) in save1.dat..save3.dat in that folder. /MIR
rem alone deletes them on every launch, and Continue then started over at level 1.
robocopy "%~dp0mod" "%ISAAC_MODS_DIR%\isaac-league" /MIR /XF save*.dat /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 (
    echo Copying the mod failed.
    pause
    exit /b 1
)

rem Native 3D layer (native\build.sh): our Lua5.3.3r.dll proxy. The game's original is kept as Lua5.3.3r.dll.orig.
rem To uninstall, copy Lua5.3.3f.dll over Lua5.3.3r.dll (they are identical in the stock game).
set "NATIVE_DLL=%~dp0build\native\Lua5.3.3r.dll"
if exist "%NATIVE_DLL%" (
    if not exist "%ISAAC_DIR%\Lua5.3.3r.dll.orig" copy /y "%ISAAC_DIR%\Lua5.3.3r.dll" "%ISAAC_DIR%\Lua5.3.3r.dll.orig" >nul
    copy /y "%NATIVE_DLL%" "%ISAAC_DIR%\Lua5.3.3r.dll" >nul || echo Could not install the native layer into "%ISAAC_DIR%". Sprites will be used.
) else (
    echo No native layer built ^(build\native\Lua5.3.3r.dll^). Sprites will be used.
)

rem Diagnostics: what the game will see in its mods folder.
(echo Mods folder: "%ISAAC_MODS_DIR%" & dir /s /b "%ISAAC_MODS_DIR%") > "%LOGS%\mods_folder.txt" 2>&1

echo Launching Isaac. Leave this window open: it saves the log when the game closes.
start "" "steam://rungameid/250900"

rem Wait for the game to start (up to 60 s), then for it to close.
set /a WAITED=0
:wait_start
tasklist /FI "IMAGENAME eq isaac-ng.exe" 2>nul | find /I "isaac-ng.exe" >nul
if not errorlevel 1 goto wait_exit
timeout /t 2 /nobreak >nul
set /a WAITED+=2
if %WAITED% lss 60 goto wait_start
echo Isaac didn't start within 60 seconds.
pause
exit /b 1

:wait_exit
timeout /t 3 /nobreak >nul
tasklist /FI "IMAGENAME eq isaac-ng.exe" 2>nul | find /I "isaac-ng.exe" >nul
if not errorlevel 1 goto wait_exit

copy /y "%ISAAC_SAVE_DIR%\log.txt" "%LOGS%\isaac_%STAMP%.log" >nul
copy /y "%ISAAC_SAVE_DIR%\log.txt" "%LOGS%\latest.log" >nul
if exist "%ISAAC_DIR%\isaac-league-native.log" copy /y "%ISAAC_DIR%\isaac-league-native.log" "%LOGS%\native_latest.log" >nul
echo Saved log to logs\isaac_%STAMP%.log
