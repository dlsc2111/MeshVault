$ErrorActionPreference = "Stop"
$RepoOwner = "dlsc2111"
$RepoName = "MeshVault"
$FullRepoName = "$RepoOwner/$RepoName"
$ExpectedBranch = "main"
$Root = $PSScriptRoot
Set-Location -LiteralPath $Root
Write-Host "Initial public repository creation only for $FullRepoName; existing repositories are never reused." -ForegroundColor Cyan

function Invoke-Git {
    param([string[]]$Arguments)

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & git @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    if ($exitCode -ne 0) {
        throw "git $($Arguments -join ' ') failed with exit code $exitCode. $($output -join ' ')"
    }

    return @($output | ForEach-Object { "$_" })
}

function Assert-InitialBranchAndRemotes {
    $branch = (Invoke-Git -Arguments @("branch", "--show-current") | Select-Object -First 1)
    if ($branch -ne $ExpectedBranch) {
        throw "Initial publication requires branch '$ExpectedBranch'; current branch is '$branch'."
    }

    $remotes = @(Invoke-Git -Arguments @("remote"))
    if ($remotes.Count -gt 0) {
        throw "Initial publication requires no configured Git remotes. Found: $($remotes -join ', ')."
    }
}

function Assert-InitialRepositoryState {
    Assert-InitialBranchAndRemotes
    $staged = @(Invoke-Git -Arguments @("diff", "--cached", "--name-only"))
    if ($staged.Count -gt 0) {
        throw "Existing staged changes were found. Review or commit them separately; this script will not reset or discard them."
    }
    $headOutput = & git rev-parse --quiet --verify HEAD 2>&1
    $headExitCode = $LASTEXITCODE
    if ($headExitCode -eq 0) {
        throw "Initial publication requires a repository with no existing commits; refusing to publish local history."
    }
    if ($headExitCode -ne 1) {
        throw "Could not verify local repository history; refusing initial publication."
    }
}

function Assert-NoUnstagedOrUntrackedFiles {
    $unstaged = @(Invoke-Git -Arguments @("diff", "--name-only"))
    $untracked = @(Invoke-Git -Arguments @("ls-files", "--others", "--exclude-standard"))
    if ($unstaged.Count -gt 0 -or $untracked.Count -gt 0) {
        $paths = @($unstaged + $untracked)
        throw "Unstaged or unapproved untracked files remain; review them before publishing. Nothing was reset or discarded: $($paths -join ', ')"
    }
}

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
    if ($LASTEXITCODE -ne 0) {
        throw "GitHub authentication failed."
    }
}

$authenticatedUser = (gh api user --jq .login 2>$null)
if ($LASTEXITCODE -ne 0 -or $authenticatedUser -ine $RepoOwner) {
    throw "Authenticated GitHub user must be '$RepoOwner'; repository creation was refused."
}

$ownedRepos = @(gh api user/repos --paginate --jq '.[].full_name' 2>$null)
if ($LASTEXITCODE -ne 0) {
    throw "Could not verify the authenticated user's repositories; refusing initial repository creation."
}
if ($ownedRepos | Where-Object { $_ -ieq $FullRepoName }) {
    throw "Repository '$FullRepoName' already exists. This script is for initial repository creation only and will not reuse or alter it."
}

if (-not (Test-Path -LiteralPath ".git" -PathType Container)) {
    git init --initial-branch $ExpectedBranch
    if ($LASTEXITCODE -ne 0) {
        throw "Could not initialize the local Git repository."
    }
}

$repoRoot = (Invoke-Git -Arguments @("rev-parse", "--show-toplevel") | Select-Object -First 1)
$repoRoot = (Resolve-Path -LiteralPath $repoRoot).Path
$expectedRoot = (Resolve-Path -LiteralPath $Root).Path
if (-not [string]::Equals($repoRoot.TrimEnd('\', '/'), $expectedRoot.TrimEnd('\', '/'), [StringComparison]::OrdinalIgnoreCase)) {
    throw "Run this script from the root of the initial MeshVault source directory."
}
Assert-InitialRepositoryState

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
    "data_location.py",
    "meshvault.ico",
    "migration.py",
    "setup-meshvault-github.ps1",
    "sync_preview.py",
    "yt_dlp_entry.py",
    ".github/ISSUE_TEMPLATE/bug_report.yml",
    ".github/ISSUE_TEMPLATE/feature_request.yml",
    ".github/workflows/build-windows.yml",
    ".github/workflows/test-publication-safety.yml",
    ".githooks/pre-push",
    "scripts/pre-push-safety-check.ps1",
    "scripts/test-publication-safety.ps1"
)
$optionalFiles = @("data_location.py", "sync_preview.py")

$missing = @($approvedFiles | Where-Object { -not (Test-Path -LiteralPath $_) -and $_ -notin $optionalFiles })
if ($missing.Count -gt 0) {
    throw "Approved publication file is missing: $($missing -join ', ')"
}

foreach ($file in $approvedFiles) {
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        Invoke-Git -Arguments @("add", "--", $file) | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "Could not stage approved file: $file. Any staged files were left intact."
        }
    }
}

$staged = @(Invoke-Git -Arguments @("diff", "--cached", "--name-only", "--diff-filter=ACMR"))
$unapproved = @($staged | Where-Object { $_ -notin $approvedFiles })
if ($unapproved.Count -gt 0) {
    throw "Unapproved files are staged; no changes were reset or discarded: $($unapproved -join ', ')"
}
if ($staged.Count -eq 0) {
    throw "No approved source or documentation files are staged."
}
Assert-NoUnstagedOrUntrackedFiles

Write-Host "`nApproved staged files:" -ForegroundColor Cyan
$staged | ForEach-Object { Write-Host "  $_" }

$checkScript = Join-Path $Root "scripts\pre-push-safety-check.ps1"
if (-not (Get-Command powershell.exe -ErrorAction SilentlyContinue)) {
    throw "Windows PowerShell is required to run the publication safety check."
}
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $checkScript -StagedOnly
if ($LASTEXITCODE -ne 0) {
    throw "Staged publication safety check failed. Staged files were left intact."
}

$ok = Read-Host "`nReview every staged file above, then type PUBLIC to create '$FullRepoName' and push '$ExpectedBranch'"
if ($ok -cne "PUBLIC") {
    Write-Host "Canceled; staged changes were left intact." -ForegroundColor Yellow
    exit 0
}

$reviewedStaged = @($staged)
$currentBranch = (Invoke-Git -Arguments @("branch", "--show-current") | Select-Object -First 1)
if ($currentBranch -ne $ExpectedBranch) {
    throw "Branch changed during review. No files were reset or discarded."
}
$currentRemotes = @(Invoke-Git -Arguments @("remote"))
if ($currentRemotes.Count -gt 0) {
    throw "A remote was added during review. No files were reset or discarded."
}
$stagedNow = @(Invoke-Git -Arguments @("diff", "--cached", "--name-only", "--diff-filter=ACMR"))
if (($stagedNow -join "`n") -cne ($reviewedStaged -join "`n")) {
    throw "The index changed during review. No files were reset or discarded; review the staged changes and rerun."
}
Assert-NoUnstagedOrUntrackedFiles

git config core.hooksPath .githooks
if ($LASTEXITCODE -ne 0) {
    throw "Could not enable the repository pre-push safety hook."
}

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $checkScript -StagedOnly
if ($LASTEXITCODE -ne 0) {
    throw "Staged publication safety check failed. Staged files were left intact."
}

Invoke-Git -Arguments @("commit", "-m", "Prepare MeshVault public source release") | Out-Null
Assert-InitialBranchAndRemotes
$stagedAfterCommit = @(Invoke-Git -Arguments @("diff", "--cached", "--name-only"))
if ($stagedAfterCommit.Count -gt 0) {
    throw "Unexpected staged changes remain after the initial commit; refusing repository creation."
}

$ownedRepos = @(gh api user/repos --paginate --jq '.[].full_name' 2>$null)
if ($LASTEXITCODE -ne 0) {
    throw "Could not re-verify repository ownership immediately before creation."
}
if ($ownedRepos | Where-Object { $_ -ieq $FullRepoName }) {
    throw "Repository '$FullRepoName' now exists. Refusing to create or push to it."
}

gh repo create $FullRepoName --public --source=. --remote=origin
if ($LASTEXITCODE -ne 0) {
    throw "GitHub repository creation failed. No push or release was attempted."
}

$createdName = gh repo view $FullRepoName --json nameWithOwner --jq .nameWithOwner
if ($LASTEXITCODE -ne 0 -or $createdName -ine $FullRepoName) {
    throw "Created repository identity did not match '$FullRepoName'; refusing to push."
}
$remoteUrl = (Invoke-Git -Arguments @("remote", "get-url", "origin") | Select-Object -First 1)
if ($remoteUrl -notmatch '^(?i:https://github\.com/dlsc2111/MeshVault(?:\.git)?|git@github\.com:dlsc2111/MeshVault(?:\.git)?)$') {
    throw "Origin URL does not match '$FullRepoName'; refusing to push."
}
$pushUrl = (Invoke-Git -Arguments @("remote", "get-url", "--push", "origin") | Select-Object -First 1)
if ($pushUrl -notmatch '^(?i:https://github\.com/dlsc2111/MeshVault(?:\.git)?|git@github\.com:dlsc2111/MeshVault(?:\.git)?)$') {
    throw "Origin push URL does not match '$FullRepoName'; refusing to push."
}
$configuredRemotes = @(Invoke-Git -Arguments @("remote"))
if ($configuredRemotes.Count -ne 1 -or $configuredRemotes[0] -ne "origin") {
    throw "Unexpected Git remotes are configured; refusing to push."
}
$currentBranch = (Invoke-Git -Arguments @("branch", "--show-current") | Select-Object -First 1)
if ($currentBranch -ne $ExpectedBranch) {
    throw "Branch changed from '$ExpectedBranch'; refusing to push."
}

Invoke-Git -Arguments @("push", "-u", "origin", $ExpectedBranch) | Out-Null
Write-Host "`nInitial public source push complete. No build workflow or release was triggered." -ForegroundColor Green
