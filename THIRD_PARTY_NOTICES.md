# Third-Party Notices

MeshVault 1.3.1 source code is licensed under the GNU General Public License v3.0 (GPLv3). See `LICENSE` for details.

This project uses or builds with the following third-party software:

| Component | License | Notes |
| --- | --- | --- |
| **Python & Tkinter / ttk** | Python Software Foundation License (PSF) | Runtime and desktop GUI toolkit. |
| **yt-dlp** | The Unlicense (Public Domain) | Media downloading engine bundled via `yt_dlp_entry.py` during build. |
| **FFmpeg & FFprobe** | LGPLv2.1+ or GPLv2+/GPLv3+ (depends on build) | Users supply their own trusted `ffmpeg.exe` and `ffprobe.exe` binaries in `bin/`. Check the specific build's `--version` / license terms before redistributing binaries. |
| **PyInstaller** | GPLv2+ with bootloader exception | Packages Python source into the portable Windows distribution. |

No third-party DLLs or media binaries are included in this source build kit.
