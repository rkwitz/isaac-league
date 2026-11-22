@echo off
rem Copies the mod into Isaac's mods folder and launches Isaac through Steam.
rem Start a new run as anyone: the mod restarts it as Aatrox.
rem Set ISAAC_DIR if Isaac isn't in the default Steam folder.

setlocal
if "%ISAAC_DIR%"=="" set "ISAAC_DIR=C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth"

if not exist "%ISAAC_DIR%\isaac-ng.exe" (
    echo Isaac not found at "%ISAAC_DIR%". Set ISAAC_DIR and try again.
    pause
    exit /b 1
)

robocopy "%~dp0mod" "%ISAAC_DIR%\mods\isaac-league" /MIR /NFL /NDL /NJH /NJS /NP >nul
if errorlevel 8 (
    echo Copying the mod failed.
    pause
    exit /b 1
)

start "" "steam://rungameid/250900"
