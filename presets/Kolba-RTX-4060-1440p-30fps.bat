@echo off
setlocal EnableExtensions
title Kolba — RTX 4060 (RT ON · 1440p · DLSS E 0.42 · 30 FPS)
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
set "LARP_RESOLUTION=2560x1440"
set "LARP_FRAME_RATE=30"
set "LARP_RT=hardware"
set "LARP_UPSCALER=dlss"
set "LARP_DLSS_PRESET=E"
set "LARP_UPSCALER_SCALE=0.45"
set "LARP_SHARPENING=0"
set "LARP_TEXTURE_DETAIL=full"
set "LARP_FRAME_GENERATION=off"
set "LARP_REFLEX=off"

set "LARP_HEAP_DIRECT=1"
set "LARP_HEAP_SCATTER=0"
set "LARP_OBJECT_DIRECT=1"
set "LARP_COALESCE_LIST_BARRIERS=1"
set "LARP_BARRIER_MERGE=1"
set "LARP_COALESCE_SENDS=1"
set "LARP_COMPACT_SLABS=1"
set "LARP_ALLOCATOR_LOCAL=1"
set "LARP_GEOMETRY_CHUNK_KB=256"
set "LARP_OPT_RELEASE_HELD=1"
set "LARP_OPT_VIEW_MIRROR=1"
set "LARP_MMCSS_RELAY=1"
set "LARP_DSTORAGE_WORKERS=3"
set "LARP_EARLY_DEPTH_RECOVER=1"
set "LARP_ASYNC_COMPUTE=1"
set "LARP_PENDING_CLOSES=32"
set "LARP_SUBRENDER_WORKERS=5"
set "LARP_THIN_THREADS=6"
set "LARP_THIN_PRIORITY=above_normal"
set "LARP_THIN_CHUNK=512"
set "LARP_LAZY_PIPELINES=1"

"%EXE%" run "%GAME_DIR%\game_scarlett_master.exe" --execute --console series-s --stream-budget 4000
if errorlevel 1 pause
