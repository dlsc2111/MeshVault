@echo off
setlocal
cd /d "%~dp0"
echo ============================================
echo MeshVault 1.3.1 Portable Windows Build
echo ============================================
where py >nul 2>nul
if errorlevel 1 (
 echo Python launcher not found. Install Python from python.org first.
 pause
 exit /b 1
)
if not exist "meshvault.ico" (
 echo ERROR: Copy your original meshvault.ico into this folder before building.
 goto failed
)
py -m pip install --upgrade pyinstaller yt-dlp
if errorlevel 1 goto failed
if not exist bin mkdir bin
where ffmpeg >nul 2>nul
if not errorlevel 1 for /f "delims=" %%A in ('where ffmpeg') do if not exist "bin\ffmpeg.exe" copy /y "%%A" "bin\ffmpeg.exe" >nul
where ffprobe >nul 2>nul
if not errorlevel 1 for /f "delims=" %%A in ('where ffprobe') do if not exist "bin\ffprobe.exe" copy /y "%%A" "bin\ffprobe.exe" >nul
if not exist "bin\ffmpeg.exe" (
 echo ERROR: Put trusted ffmpeg.exe into the bin folder.
 goto failed
)
if not exist "bin\ffprobe.exe" (
 echo ERROR: Put trusted ffprobe.exe into the bin folder.
 goto failed
)
py -m PyInstaller --noconfirm --clean --onefile --console --name yt-dlp yt_dlp_entry.py
if errorlevel 1 goto failed
copy /y "dist\yt-dlp.exe" "bin\yt-dlp.exe" >nul
py -m PyInstaller --noconfirm --clean --onedir --windowed --name MeshVault --icon meshvault.ico --hidden-import migration app.py
if errorlevel 1 goto failed
if not exist "dist\MeshVault\bin" mkdir "dist\MeshVault\bin"
copy /y "bin\yt-dlp.exe" "dist\MeshVault\bin\yt-dlp.exe" >nul
copy /y "bin\ffmpeg.exe" "dist\MeshVault\bin\ffmpeg.exe" >nul
copy /y "bin\ffprobe.exe" "dist\MeshVault\bin\ffprobe.exe" >nul
if not exist "dist\MeshVault\Data" mkdir "dist\MeshVault\Data"
if not exist "dist\MeshVault\Downloads" mkdir "dist\MeshVault\Downloads"
echo.
echo BUILD COMPLETE: dist\MeshVault\MeshVault.exe
echo Copy the WHOLE dist\MeshVault folder to test on another Windows PC.
echo Unsigned test build. Do not bypass Windows security warnings or disable Smart App Control.
pause
exit /b 0
:failed
echo Build incomplete. See error above.
pause
exit /b 1
