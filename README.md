# MeshVault 1.3.1 (Portable Beta)

A portable Windows 11 desktop media workspace built with Python, Tkinter/ttk, yt-dlp, FFmpeg, FFprobe, and PyInstaller. Save, convert, and organize media you are authorized to use—without installers or registry changes.

## License

Copyright (C) 2026 Chris / MeshVault contributors.

MeshVault is free software: you can redistribute it and/or modify it under the terms of the **GNU General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version (GPLv3)**. See [LICENSE](LICENSE) for the full text.

Third-party components and licenses are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Requirements

- Windows 11 (or Windows 10)
- Python 3.10+ (with the `py` launcher and Tkinter included, installed from [python.org](https://www.python.org/))
- `yt-dlp` (installed/updated automatically by `BUILD_WINDOWS.bat`)
- Trusted `ffmpeg.exe` and `ffprobe.exe` binaries placed in the `bin/` folder (or available on your `PATH`)
- Original `meshvault.ico` icon file placed in the project root before running `BUILD_WINDOWS.bat`

## Running from Source

1. Place trusted `ffmpeg.exe` and `ffprobe.exe` into `bin/` (or ensure both are on `PATH`) and make sure `yt-dlp` is installed (`py -m pip install yt-dlp`).
2. Double-click **`START_SOURCE_WINDOWS.bat`**.

## Building the Portable Windows App

1. Copy your original **`meshvault.ico`** into the root of this folder.
2. Ensure trusted `ffmpeg.exe` and `ffprobe.exe` are in `bin/` (or available on `PATH`).
3. Double-click **`BUILD_WINDOWS.bat`**.
4. The portable build will be created at `dist\MeshVault\MeshVault.exe`. Copy the **entire** `dist\MeshVault` folder to run it elsewhere.

## Portable Data & Privacy

- All settings, saved links, and job history live inside the portable `Data/` folder (`settings.json`, `library.json`, `history.json`).
- Custom download folders inside the MeshVault root are saved as **relative paths** in `settings.json`. If a saved folder no longer exists when MeshVault starts, it falls back gracefully to `Downloads/`.
- Local file conversion records store a relative path or filename instead of full Windows user directory paths (e.g., `C:\Users\...`), while still passing the real path to FFmpeg and Windows Shell.
- HTTP(S) URLs are normalized (stripping common tracking parameters like `feature`, `si`, `pp`, fragments, and trailing slashes) before saving and deduplicating.
- **Import old version** performs a non-destructive copy-only import—originals remain untouched, and existing filenames are never overwritten.
- **Export / Restore backup** handles JSON records only (`library.json`, `history.json`, `settings.json`). Media files are not included in ZIP backups.

## Code Signing & Smart App Control

This source build kit produces **unsigned** local test binaries. Windows 11 systems with **Smart App Control (SAC)** enabled may block unsigned executables (CodeIntegrity Event ID 3077) until official release binaries are code-signed through a trusted program such as SignPath Foundation or Azure Artifact Signing.

**Do not disable Smart App Control** or bypass Windows security warnings to run unsigned builds. On PCs where SAC is enforcing, run MeshVault from source via `START_SOURCE_WINDOWS.bat` or wait for a signed release binary.

## What Changed in 1.3.1

- **MV-013 fix:** Added `_no_window_kwargs()` in `core.py` using `subprocess.CREATE_NO_WINDOW` on Windows across all 5 subprocess calls (`Control.stop` / `taskkill`, `run`, `probe`, `duration`, and `convert`) to prevent Command Prompt windows from popping up while preserving stdout/stderr piping, progress parsing, cancellation, and error reporting.
- **Readable import dialog:** Replaced the raw Python dict popup in `app.py` with a clean summary showing media copied, skipped, library entries, and history entries.
- **Path portability & privacy:** Relative download folder storage with graceful fallback, relative/filename-only storage for local file conversions, and URL normalization/deduplication in `app.py` and `migration.py`.
- **Open-source release prep:** Added `LICENSE` (GPLv3), `README.md`, `THIRD_PARTY_NOTICES.md`, and `.gitignore`.
