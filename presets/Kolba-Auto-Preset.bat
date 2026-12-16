@echo off
setlocal EnableExtensions
title Kolba — Auto GPU Preset
cd /d "%~dp0"
if exist "%~dp0..\kolba.exe" cd /d "%~dp0.."

for /f "usebackq delims=" %%G in (`powershell -NoProfile -Command "(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -notmatch 'Microsoft Basic|Intel.*UHD|Radeon\(TM\) Graphics' } | Select-Object -First 1 -ExpandProperty Name)"`) do set "GPU=%%G"
if "%GPU%"=="" set "GPU=Unknown GPU"

echo.
echo  KOLBA — GPU Preset Launcher
echo  Detected GPU: %GPU%
echo  --------------------------------------------------
echo  [1] GTX 1660 Super / 6 GB (No RT, 1080p, FSR 0.45, 30 FPS)
echo  [2] GTX 1080 / 1080 Ti    (No RT, 1080p, FSR 0.50, 30 FPS)
echo  [3] RTX 3070 8 GB         (RT ON, 1080p, DLSS Quality)
echo  [4] RTX 4060 8 GB         (RT ON, 1440p, DLSS E 0.42, 30 FPS)
echo  [5] RTX 4060 8 GB         (RT ON, 1080p, DLSS Balanced + 2x FG)
echo  [6] RTX 5060 / 4070+      (RT ON, 1440p, DLSS Perf + 2x FG)
echo  [L] Open Kolba GUI Launcher
echo  [A] Auto-pick for detected GPU
echo.
set /p "CH=Choose [A/1-6/L] (default A): "
if "%CH%"=="" set "CH=A"

if /i "%CH%"=="L" (
  if exist "kolba-launcher.exe" (start "" "kolba-launcher.exe" & exit /b 0)
  echo kolba-launcher.exe not found in %CD%
  pause & exit /b 1
)
if "%CH%"=="1" call "%~dp0Kolba-GTX-1660Super-1080p-30fps.bat" & exit /b %errorlevel%
if "%CH%"=="2" call "%~dp0Kolba-GTX-1080-1080p-30fps.bat" & exit /b %errorlevel%
if "%CH%"=="3" call "%~dp0Kolba-RTX-3070-1080p-RT.bat" & exit /b %errorlevel%
if "%CH%"=="4" call "%~dp0Kolba-RTX-4060-1440p-30fps.bat" & exit /b %errorlevel%
if "%CH%"=="5" call "%~dp0Kolba-RTX-4060-1080p-60fps-FG.bat" & exit /b %errorlevel%
if "%CH%"=="6" call "%~dp0Kolba-RTX-5060-1440p-60fps-FG.bat" & exit /b %errorlevel%

echo %GPU% | findstr /i "1660 1650 1060 1070" >nul && (call "%~dp0Kolba-GTX-1660Super-1080p-30fps.bat" & exit /b %errorlevel%)
echo %GPU% | findstr /i "1080" >nul && (call "%~dp0Kolba-GTX-1080-1080p-30fps.bat" & exit /b %errorlevel%)
echo %GPU% | findstr /i "3070 3060 2070 2080" >nul && (call "%~dp0Kolba-RTX-3070-1080p-RT.bat" & exit /b %errorlevel%)
echo %GPU% | findstr /i "5060 5070 5080 5090 4070 4080 4090" >nul && (call "%~dp0Kolba-RTX-5060-1440p-60fps-FG.bat" & exit /b %errorlevel%)
echo %GPU% | findstr /i "4060" >nul && (call "%~dp0Kolba-RTX-4060-1440p-30fps.bat" & exit /b %errorlevel%)

echo No exact match for "%GPU%" — defaulting to GTX 1660 Super safe 1080p preset.
call "%~dp0Kolba-GTX-1660Super-1080p-30fps.bat"
exit /b %errorlevel%
