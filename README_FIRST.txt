MeshVault 1.3.1 | Portable Beta - Source Build Kit
===================================================

Copyright (C) 2026 Chris / MeshVault contributors
License: GNU General Public License v3.0 (GPLv3) - see LICENSE

OVERVIEW
--------
MeshVault is a portable Windows 11 desktop media workspace built with Python,
Tkinter/ttk, yt-dlp, FFmpeg, FFprobe, and PyInstaller.

BEFORE BUILDING
---------------
1. Copy your original meshvault.ico into this folder.
   (The original icon file was not attached to the 1.3.1 packaging session.)
2. Put trusted ffmpeg.exe and ffprobe.exe binaries into the bin\ folder
   (or make sure both are already available on your Windows PATH).
3. Make sure Python 3.10+ (with the py launcher and Tkinter) is installed
   from python.org.

RUNNING FROM SOURCE
-------------------
Double-click START_SOURCE_WINDOWS.bat to launch app.py directly using Python.

BUILDING THE PORTABLE APP
-------------------------
Double-click BUILD_WINDOWS.bat to install/upgrade PyInstaller and yt-dlp,
build yt-dlp.exe and dist\MeshVault\MeshVault.exe, and copy bin\, Data\,
and Downloads\ into dist\MeshVault\.

Copy the ENTIRE dist\MeshVault folder when moving to another PC.

PORTABLE DATA & PRIVACY
-----------------------
- Settings, library links, and history stay in Data\ (JSON files).
- Download folders inside the MeshVault folder are saved as relative paths.
- Local file conversions record a relative path or filename instead of full
  Windows user directory paths (e.g., C:\Users\...).
- Common tracking query parameters (such as feature, si, pp) are stripped
  before saving and deduplicating URLs.

SMART APP CONTROL / CODE SIGNING
--------------------------------
Builds created with BUILD_WINDOWS.bat are UNSIGNED until official releases
are signed via SignPath Foundation or Azure Artifact Signing. Windows 11 PCs
with Smart App Control enabled may block unsigned builds.

NEVER disable Smart App Control or bypass Windows security warnings.

THIRD-PARTY NOTICES
-------------------
See THIRD_PARTY_NOTICES.md for Python/Tkinter, yt-dlp, FFmpeg/FFprobe, and
PyInstaller license information.
