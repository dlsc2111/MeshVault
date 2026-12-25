# Contributing to MeshVault

Thanks for helping improve MeshVault! Contributions are welcome under the terms of the **GNU General Public License v3.0 (GPLv3)** — see [LICENSE](LICENSE). By submitting a pull request, you agree that your contribution will be licensed under GPLv3.

## Guidelines

- **Keep PRs focused:** One bug fix or small improvement per pull request makes review and testing much easier.
- **Preserve portability & privacy:** Keep settings, links, and history inside the portable `Data/` folder, avoid hardcoding absolute user paths, and never commit personal `Data/`, `Downloads/`, `bin/`, JSON records, or local media.
- **Never bypass Windows security:** Do not add instructions or code telling users to disable Smart App Control or antivirus protections.
- **License clarity:** Do not commit third-party binaries (`ffmpeg.exe`, `ffprobe.exe`, DLLs) directly into the repository.

## Before Opening a Pull Request

1. Run a Python syntax check on all modified scripts:
   ```bash
   python -m py_compile app.py core.py migration.py yt_dlp_entry.py
   ```
2. Test your change on **Windows 11** (both `START_SOURCE_WINDOWS.bat` and, if relevant, a portable build via `BUILD_WINDOWS.bat`):
   - Confirm no unexpected Command Prompt windows pop up during download, conversion, or cancel.
   - Confirm Downloads progress updates cleanly without flicker or broken buttons.
   - Confirm `Data/settings.json`, `Data/library.json`, and `Data/history.json` stay portable and clean.
3. Describe what changed, why, and what you tested in your PR description.

## Reporting Issues

Use the GitHub issue templates for bugs and feature requests, and strip any private links or personal Windows paths (`C:\Users\...`) before posting.
