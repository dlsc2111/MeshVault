# MeshVault 1.3.1 — GitHub & SignPath Foundation Checklist

Goal: Publish a clean, public **GPLv3** GitHub repository for MeshVault and apply for free open-source code signing through **SignPath Foundation** to resolve **MV-014** (Windows 11 Smart App Control blocking unsigned `MeshVault.exe` on enforcing PCs).

---

## 1. Create the Public GitHub Repository

1. Go to GitHub and create a new **Public** repository (e.g., `MeshVault`).
2. Leave **"Add a README file"**, **".gitignore"**, and **"Choose a license"** unchecked (this kit already includes `README.md`, `.gitignore`, and full GPLv3 `LICENSE`).
3. Confirm the repository is **Public** (SignPath Foundation requires a public open-source repo).

## 2. Prepare & Push the Source Kit

1. Extract `MeshVault_1_3_1_GitHub_Ready_Kit.zip` into a clean local folder (do **not** copy directly from your live portable test folder).
2. Copy your original **`meshvault.ico`** into the root of that folder.
   - *Attribution note:* If you keep a Copilot-generated icon, note that briefly in `README.md` or confirm you have rights to redistribute it under the repo.
3. Double-check that **none** of these are present before committing:
   - `Data/`, `Downloads/`, `bin/`
   - `history.json`, `library.json`, `settings.json`, `bookmarks.json`
   - `build/`, `dist/`, `*.spec`, `*.zip`, `*.log`, `.env`
   - Any personal paths (`C:\Users\...`) or private links
4. Initialize Git and push to `main`:
   ```bash
   git init
   git branch -M main
   git add .
   git status          # verify no Data/, bin/, JSONs, or personal files are staged
   git commit -m "Initial open-source release: MeshVault 1.3.1 (GPLv3)"
   git remote add origin https://github.com/<your-username>/MeshVault.git
   git push -u origin main
   ```

## 3. Run Your First GitHub Actions Build

1. Open the **Actions** tab on your GitHub repository.
2. Select **Build Windows Portable** (`.github/workflows/build-windows.yml`).
3. It should run automatically on push (or click **Run workflow**).
4. Wait for the `windows-latest` job to turn green.
5. Download the **`MeshVault-Windows-Portable`** ZIP artifact from the run summary and test it on your home Windows 11 PC.
   - Check the logged SHA-256 hashes for `ffmpeg.exe`, `ffprobe.exe`, and the final ZIP.

> **Important:** GitHub Actions artifacts created here are still **unsigned** until SignPath signing is configured. Do not disable Smart App Control to test them.

## 4. Apply to SignPath Foundation

1. Review SignPath Foundation eligibility at [signpath.org](https://signpath.org/):
   - Open-source OSI-approved license: **GPLv3** ✅ (`LICENSE`)
   - Public GitHub repository with active source code ✅
   - Reproducible CI build on GitHub Actions ✅ (`.github/workflows/build-windows.yml`)
   - Written code-signing policy (who can approve builds, what gets signed, and what third-party code is excluded) — add a short **Code Signing Policy** section to `README.md` or link a `CODE_SIGNING_POLICY.md` once SignPath reviews your repo.
   - **Important note on third-party binaries:** Only sign binaries built directly from **your** repository source (`MeshVault.exe`, and optionally `yt-dlp.exe` built from `yt_dlp_entry.py`). Do **not** ask SignPath to re-sign third-party upstream binaries like `ffmpeg.exe` or `ffprobe.exe` downloaded during CI.
2. Submit the application on [signpath.org](https://signpath.org/) with:
   - Your GitHub repository URL
   - Project description (free, open-source portable Windows media workspace)
   - Link to the passing **Build Windows Portable** workflow run
   - Short note explaining that MeshVault uses GPLv3 and builds with PyInstaller on `windows-latest`
3. Once approved, configure the SignPath GitHub Action (`signpath/github-action-submit-signing-request`) at the marked comment inside `.github/workflows/build-windows.yml` to sign `MeshVault.exe` before packaging the release ZIP.

## 5. Fallback Option: Azure Artifact Signing

If SignPath Foundation declines or takes longer than needed, consider **Azure Artifact Signing** (formerly Trusted Signing) as a low-cost fallback for individual/small developers:

- Provides Microsoft-trusted Authenticode code signing certificates stored in Azure Key Vault / managed HSM.
- Integrates directly with GitHub Actions on `windows-latest`.
- Check current regional eligibility, identity verification requirements, and monthly pricing on Microsoft's official Azure Artifact Signing documentation before setting it up.

## 6. Post-Signing Retest (MV-014)

Once a signed `MeshVault.exe` is produced by CI:
- Download the signed portable release ZIP on your **work Windows 11 PC**.
- Verify the file signature in **Properties → Digital Signatures**.
- Launch `MeshVault.exe` with Smart App Control still **On** and confirm whether MV-014 (CodeIntegrity Event ID 3077) is resolved.
