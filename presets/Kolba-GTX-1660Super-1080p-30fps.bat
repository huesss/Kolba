@echo off
setlocal EnableExtensions
title Kolba — GTX 1660 Super (No RT · 1080p · FSR 0.45 · 30 FPS)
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

set "LARP_FSR_PATH=%ROOT%fsr"
set "LARP_RESOLUTION=1920x1080"
set "LARP_FRAME_RATE=30"
set "LARP_RT=off"
set "LARP_UPSCALER=fsr"
set "LARP_UPSCALER_SCALE=0.45"
set "LARP_SHARPENING=0.3"
set "LARP_TEXTURE_DETAIL=1 level down"
set "LARP_FRAME_GENERATION=off"
set "LARP_REFLEX=on"

set "LARP_HEAP_DIRECT=0"
set "LARP_HEAP_SCATTER=1"
set "LARP_OBJECT_DIRECT=1"
set "LARP_COALESCE_LIST_BARRIERS=1"
set "LARP_BARRIER_MERGE=1"
set "LARP_EARLY_DEPTH_RECOVER=1"
set "LARP_ASYNC_COMPUTE=0"
set "LARP_PENDING_CLOSES=64"
set "LARP_LAZY_PIPELINES=1"

"%EXE%" run "%GAME_DIR%\game_scarlett_master.exe" --execute --console series-s
if errorlevel 1 pause
