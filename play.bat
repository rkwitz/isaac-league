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

robocopy "%~dp0mod" "%ISAAC_MODS_DIR%\isaac-league" /MIR /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 (
    echo Copying the mod failed.
    pause
    exit /b 1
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
echo Saved log to logs\isaac_%STAMP%.log
