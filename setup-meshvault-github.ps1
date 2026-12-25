$ErrorActionPreference = "Stop"
$RepoName = "MeshVault"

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

if (-not (Test-Path "meshvault.ico")) {
    Write-Warning "meshvault.ico is missing! Copy it into this folder before running GitHub Actions."
    $cont = Read-Host "Continue anyway? (y/N)"
    if ($cont -ne "y") { exit 1 }
}
if (-not (Test-Path ".gitignore")) {
    throw ".gitignore is missing. Make sure you extracted the full GitHub-ready kit."
}

if (-not (Test-Path ".git")) {
    git init
    git branch -M main
}
git add .

$blocked = git diff --cached --name-only | Select-String -Pattern '^(Data|Downloads|bin|build|dist)/|(history|library|settings)\.json$|\.zip$|\.log$'
if ($blocked) {
    Write-Host "STOPPED - personal or build files are staged:" -ForegroundColor Red
    $blocked | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    git reset | Out-Null
    exit 1
}

Write-Host "`nFiles ready to publish to GitHub (public):" -ForegroundColor Cyan
git diff --cached --name-only
$ok = Read-Host "`nCreate public repo '$RepoName' and push these files? (y/N)"
if ($ok -ne "y") { Write-Host "Canceled."; exit 0 }

git commit -m "Initial public release: MeshVault 1.3.1 (GPLv3)"
gh repo create $RepoName --public --source=. --remote=origin --push

Write-Host "`nTriggering Windows portable build workflow..." -ForegroundColor Cyan
gh workflow run build-windows.yml

Write-Host "`nDone! Opening your repo..." -ForegroundColor Green
gh repo view --web
