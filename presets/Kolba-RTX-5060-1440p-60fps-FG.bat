@echo off
setlocal EnableExtensions
title Kolba — RTX 5060 / 4070+ (RT ON · 1440p · DLSS Perf + 2x FG)
set "ROOT=%~dp0"
if exist "%~dp0..\kolba.exe" set "ROOT=%~dp0..\"
cd /d "%ROOT%"

set "EXE=%ROOT%kolba.exe"
if not exist "%EXE%" set "EXE=%ROOT%larp.exe"
if not exist "%EXE%" (echo [ERROR] kolba.exe not found in %ROOT% & pause & exit /b 1)

set "GAME_DIR="
if exist "%ROOT%game-dir.txt" set /p "GAME_DIR="<"%ROOT%game-dir.txt"
if "%GAME_DIR%"=="" (
  set /p "GAME_DIR=Path to game folder (containing game_scarlett_master.exe): "
  >"%ROOT%game-dir.txt" echo %GAME_DIR%
)

set "LARP_DLSS_PATH=%ROOT%dlss"
set "LARP_STREAMLINE_DIR=%ROOT%streamline"
if exist "%ROOT%mfg\MFGUnlocker.dll" set "LARP_MFG_UNLOCKER=%ROOT%mfg\MFGUnlocker.dll"
set "LARP_RESOLUTION=2560x1440"
set "LARP_FRAME_RATE=60"
set "LARP_RT=hardware"
set "LARP_UPSCALER=dlss"
set "LARP_DLSS_PRESET=K"
set "LARP_UPSCALER_SCALE=0.50"
set "LARP_SHARPENING=0.2"
set "LARP_TEXTURE_DETAIL=full"
set "LARP_FRAME_GENERATION=2x"
set "LARP_FRAME_GENERATOR=dlss"
set "LARP_REFLEX=on"

set "LARP_HEAP_DIRECT=0"
set "LARP_HEAP_SCATTER=1"
set "LARP_OBJECT_DIRECT=1"
set "LARP_BARRIER_MERGE=1"
set "LARP_EARLY_DEPTH_RECOVER=1"
set "LARP_ASYNC_COMPUTE=1"
set "LARP_PENDING_CLOSES=64"
set "LARP_LAZY_PIPELINES=1"

"%EXE%" run "%GAME_DIR%\game_scarlett_master.exe" --execute --console series-s
if errorlevel 1 pause
