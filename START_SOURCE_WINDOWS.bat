@echo off
cd /d "%~dp0"
where pythonw >nul 2>nul
if not errorlevel 1 (
 start "" pythonw app.py
 exit /b 0
)
where pyw >nul 2>nul
if not errorlevel 1 (
 start "" pyw app.py
 exit /b 0
)
where py >nul 2>nul
if not errorlevel 1 (
 py app.py
 if errorlevel 1 pause
 exit /b %errorlevel%
)
python app.py
if errorlevel 1 pause
