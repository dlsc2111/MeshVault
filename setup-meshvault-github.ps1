$ErrorActionPreference = "Stop"
$RepoName = "MeshVault"
$Root = $PSScriptRoot
Set-Location $Root

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git is not installed. Run: winget install --id Git.Git -e --source winget"
}
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw "GitHub CLI is not installed. Run: winget install --id GitHub.cli -e --source winget"
}

gh auth status 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Logging into GitHub..." -ForegroundColor Cyan
    gh auth login
}

if (-not (Test-Path ".git")) {
    git init
    git branch -M main
}

$approvedFiles = @(
    ".gitignore",
    "BUILD_WINDOWS.bat",
    "CONTRIBUTING.md",
    "GITHUB_AND_SIGNPATH_CHECKLIST.md",
    "LICENSE",
    "README.md",
    "README_FIRST.txt",
    "START_SOURCE_WINDOWS.bat",
    "THIRD_PARTY_NOTICES.md",
    "app.py",
    "core.py",
    "meshvault.ico",
    "migration.py",
    "setup-meshvault-github.ps1",
    "yt_dlp_entry.py",
    ".github/ISSUE_TEMPLATE/bug_report.yml",
    ".github/workflows/build-windows.yml",
    ".githooks/pre-push",
    "scripts/pre-push-safety-check.ps1"
)

$missing = @($approvedFiles | Where-Object { -not (Test-Path $_) })
if ($missing.Count -gt 0) {
    throw "Approved publication file is missing: $($missing -join ', ')"
}

# Never stage with git add . or an ignored-data wildcard.
git reset -q
foreach ($file in $approvedFiles) {
    git add -- $file
    if ($LASTEXITCODE -ne 0) {
        git reset -q
        throw "Could not stage approved file: $file"
    }
}

$staged = @(git diff --cached --name-only --diff-filter=ACMR)
if ($LASTEXITCODE -ne 0) {
    git reset -q
    throw "Could not review staged files."
}

$unapproved = @($staged | Where-Object { $_ -notin $approvedFiles })
if ($unapproved.Count -gt 0) {
    Write-Host "STOPPED - staged files outside the explicit allowlist:" -ForegroundColor Red
    $unapproved | ForEach-Object { Write-Host "  $_" }
    git reset -q
    exit 1
}

Write-Host "`nApproved staged files:" -ForegroundColor Cyan
$staged | ForEach-Object { Write-Host "  $_" }

$checkScript = Join-Path $Root "scripts\pre-push-safety-check.ps1"
& $checkScript -StagedOnly
if ($LASTEXITCODE -ne 0) {
    git reset -q
    exit 1
}

$ok = Read-Host "`nReview the staged files above, then type PUBLIC to create/publicly push '$RepoName'"
if ($ok -ne "PUBLIC") {
    Write-Host "Canceled; staged changes were left intact." -ForegroundColor Yellow
    exit 0
}

$hook = Join-Path $Root ".git\hooks\pre-push"
git config core.hooksPath .githooks
if ($LASTEXITCODE -ne 0) {
    throw "Could not configure the repository pre-push safety hook."
}

git commit -m "Prepare MeshVault public source release"
if ($LASTEXITCODE -ne 0) {
    throw "Commit failed."
}
gh repo create $RepoName --public --source=. --remote=origin --push

Write-Host "`nPublic source push complete. No build workflow or release was triggered." -ForegroundColor Green
