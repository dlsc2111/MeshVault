$ErrorActionPreference = "Stop"

if ($PSVersionTable.PSVersion.Major -ne 5) {
    throw "Run this integration test in Windows PowerShell 5.1."
}

$sourceRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$testRoot = Join-Path $env:TEMP ("meshvault-publication-test-" + [Guid]::NewGuid().ToString("N"))
$workTree = Join-Path $testRoot "work"
$bareRepo = Join-Path $testRoot "remote.git"

function Invoke-Git {
    param(
        [string[]]$Arguments,
        [int]$ExpectedExitCode = 0
    )

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & git @Arguments 2>&1
        $actualExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $text = ($output | ForEach-Object { "$_" }) -join "`n"
    if ($actualExitCode -ne $ExpectedExitCode) {
        throw "git $($Arguments -join ' ') returned $actualExitCode; expected $ExpectedExitCode. $text"
    }
    return $text
}

function Assert-RejectedPush {
    param(
        [string]$ExpectedMessage,
        [string]$Scenario
    )

    $output = Invoke-Git -Arguments @("push", "origin", "main") -ExpectedExitCode 1
    if ($output -notmatch [regex]::Escape($ExpectedMessage)) {
        throw "$Scenario was not rejected by the expected safety check. Output: $output"
    }
    Write-Host "PASS: pre-push hook rejected $Scenario."
}

try {
    New-Item -ItemType Directory -Path $workTree -Force | Out-Null
    Invoke-Git -Arguments @("init", "--bare", $bareRepo) | Out-Null
    Push-Location $workTree
    try {
        Invoke-Git -Arguments @("init", "-b", "main") | Out-Null
        Invoke-Git -Arguments @("config", "user.name", "MeshVault Safety Test") | Out-Null
        Invoke-Git -Arguments @("config", "user.email", "safety-test@example.invalid") | Out-Null

        New-Item -ItemType Directory -Path ".githooks", "scripts" -Force | Out-Null
        Copy-Item (Join-Path $sourceRoot ".githooks\pre-push") ".githooks\pre-push"
        Copy-Item (Join-Path $sourceRoot "scripts\pre-push-safety-check.ps1") "scripts\pre-push-safety-check.ps1"
        Invoke-Git -Arguments @("add", ".githooks/pre-push", "scripts/pre-push-safety-check.ps1") | Out-Null
        Invoke-Git -Arguments @("update-index", "--chmod=+x", ".githooks/pre-push") | Out-Null
        Invoke-Git -Arguments @("config", "core.hooksPath", ".githooks") | Out-Null
        Invoke-Git -Arguments @("remote", "add", "origin", $bareRepo) | Out-Null

        Set-Content -Path "README.md" -Value "Synthetic publication safety test."
        Invoke-Git -Arguments @("add", "README.md") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Safe baseline") | Out-Null
        Invoke-Git -Arguments @("push", "-u", "origin", "main") | Out-Null
        Write-Host "PASS: pre-push hook allowed a harmless baseline push."

        New-Item -ItemType Directory -Path "Data" -Force | Out-Null
        Set-Content -Path "Data\test-record.json" -Value '{"synthetic":"private test data"}'
        Invoke-Git -Arguments @("add", "Data/test-record.json") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Synthetic blocked path test") | Out-Null
        Assert-RejectedPush -ExpectedMessage "BLOCKED PRIVATE/GENERATED PATH" -Scenario "a private data path"

        Invoke-Git -Arguments @("rm", "Data/test-record.json") | Out-Null
        if (Test-Path -LiteralPath "Data") {
            Remove-Item -LiteralPath "Data" -Force
        }
        Invoke-Git -Arguments @("commit", "-m", "Remove synthetic private path") | Out-Null
        Invoke-Git -Arguments @("push", "origin", "main") | Out-Null

        $syntheticToken = "github_pat_" + ("A" * 24)
        Set-Content -Path "synthetic-secret-test.txt" -Value $syntheticToken
        Invoke-Git -Arguments @("add", "synthetic-secret-test.txt") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Synthetic secret scan test") | Out-Null
        Assert-RejectedPush -ExpectedMessage "GitHub token" -Scenario "a synthetic token-shaped test string"

        Invoke-Git -Arguments @("rm", "synthetic-secret-test.txt") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Remove synthetic secret test") | Out-Null
        Invoke-Git -Arguments @("push", "origin", "main") | Out-Null

        Set-Content -Path "missing-test-file.txt" -Value "synthetic missing-file test"
        Invoke-Git -Arguments @("add", "missing-test-file.txt") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Synthetic missing-file test") | Out-Null
        Remove-Item -LiteralPath "missing-test-file.txt" -Force
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $scanOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\pre-push-safety-check.ps1" 2>&1
            $scanExitCode = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
        $scanText = ($scanOutput | ForEach-Object { "$_" }) -join "`n"
        if ($scanExitCode -ne 1 -or $scanText -notmatch "file is missing or inaccessible") {
            throw "Scanner did not fail closed on a missing tracked file. Output: $scanText"
        }
        Write-Host "PASS: scanner failed closed on a missing tracked file."

        $nonRepository = Join-Path $testRoot "not-a-repository"
        New-Item -ItemType Directory -Path $nonRepository -Force | Out-Null
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $scanOutput = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\pre-push-safety-check.ps1" -RepositoryRoot $nonRepository 2>&1
            $scanExitCode = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
        $scanText = ($scanOutput | ForEach-Object { "$_" }) -join "`n"
        if ($scanExitCode -ne 1 -or $scanText -notmatch "failed with exit code") {
            throw "Scanner did not fail closed on a Git command failure. Output: $scanText"
        }
        Write-Host "PASS: scanner failed closed on a nonzero Git command."
    } finally {
        Pop-Location
    }
    Write-Host "All publication safety integration tests passed under Windows PowerShell $($PSVersionTable.PSVersion)."
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}

$global:LASTEXITCODE = 0
