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

function Invoke-Scanner {
    param(
        [string[]]$Arguments,
        [int]$ExpectedExitCode = 0
    )

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\scripts\pre-push-safety-check.ps1" @Arguments 2>&1
        $actualExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $text = ($output | ForEach-Object { "$_" }) -join "`n"
    if ($actualExitCode -ne $ExpectedExitCode) {
        throw "Scanner returned $actualExitCode; expected $ExpectedExitCode. $text"
    }
    return $text
}

function Assert-ScannerRejects {
    param(
        [string]$ExpectedMessage,
        [string]$Scenario,
        [string[]]$Arguments
    )

    $output = Invoke-Scanner -Arguments $Arguments -ExpectedExitCode 1
    if ($output -notmatch [regex]::Escape($ExpectedMessage)) {
        throw "$Scenario was not rejected by the expected scanner check. Output: $output"
    }
    Write-Host "PASS: staged scanner rejected $Scenario."
}

function Assert-RejectedPush {
    param(
        [string]$ExpectedMessage,
        [string]$Scenario,
        [string[]]$Refspecs
    )

    $arguments = @("push", "origin") + $Refspecs
    $output = Invoke-Git -Arguments $arguments -ExpectedExitCode 1
    if ($output -notmatch [regex]::Escape($ExpectedMessage)) {
        throw "$Scenario was not rejected by the expected pre-push check. Output: $output"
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
        Copy-Item (Join-Path $sourceRoot "meshvault.ico") "meshvault.ico"
        Invoke-Git -Arguments @("add", ".githooks/pre-push", "scripts/pre-push-safety-check.ps1", "meshvault.ico") | Out-Null
        Invoke-Git -Arguments @("update-index", "--chmod=+x", ".githooks/pre-push") | Out-Null
        Invoke-Git -Arguments @("config", "core.hooksPath", ".githooks") | Out-Null
        Invoke-Git -Arguments @("remote", "add", "origin", $bareRepo) | Out-Null

        Set-Content -Path "README.md" -Value "Synthetic publication safety test."
        Invoke-Git -Arguments @("add", "README.md") | Out-Null
        $stagedOutput = Invoke-Scanner -Arguments @("-StagedOnly")
        if ($stagedOutput -notmatch "Exact staged Git blob scan passed") {
            throw "Scanner did not allow the explicitly permitted meshvault.ico source asset."
        }
        Write-Host "PASS: staged scanner allowed the explicit meshvault.ico source asset."
        Invoke-Git -Arguments @("commit", "-m", "Safe baseline with permitted icon") | Out-Null
        Invoke-Git -Arguments @("push", "-u", "origin", "main") | Out-Null
        Write-Host "PASS: hook allowed the baseline and explicitly permitted meshvault.ico."

        Invoke-Git -Arguments @("switch", "-c", "safe-one", "main") | Out-Null
        Set-Content -Path "safe-one.txt" -Value "safe new branch one"
        Invoke-Git -Arguments @("add", "safe-one.txt") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Safe branch one") | Out-Null

        Invoke-Git -Arguments @("switch", "-c", "safe-two", "main") | Out-Null
        Set-Content -Path "safe-two.txt" -Value "safe new branch two"
        Invoke-Git -Arguments @("add", "safe-two.txt") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Safe branch two") | Out-Null
        Invoke-Git -Arguments @("push", "origin", "safe-one", "safe-two") | Out-Null
        Write-Host "PASS: hook scanned and allowed multiple new branch ref updates."

        Invoke-Git -Arguments @("switch", "-c", "blocked-path", "main") | Out-Null
        New-Item -ItemType Directory -Path "Data" -Force | Out-Null
        Set-Content -Path "Data\test-record.json" -Value '{"synthetic":"private test data"}'
        Invoke-Git -Arguments @("add", "Data/test-record.json") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Synthetic blocked path test") | Out-Null
        Assert-RejectedPush -ExpectedMessage "BLOCKED PRIVATE/CREDENTIAL PATH" -Scenario "a private data path" -Refspecs @("blocked-path")

        Invoke-Git -Arguments @("switch", "-c", "signing-key", "main") | Out-Null
        New-Item -ItemType Directory -Path "certs" -Force | Out-Null
        Set-Content -Path "certs\release.pfx" -Value "synthetic signing key placeholder"
        Invoke-Git -Arguments @("add", "certs/release.pfx") | Out-Null
        Assert-ScannerRejects -ExpectedMessage "BLOCKED PRIVATE/CREDENTIAL PATH" -Scenario "a signing certificate path" -Arguments @("-StagedOnly")
        Invoke-Git -Arguments @("reset", "--", "certs/release.pfx") | Out-Null
        Remove-Item -LiteralPath "certs\release.pfx" -Force
        if (Test-Path -LiteralPath "certs") {
            Remove-Item -LiteralPath "certs" -Force
        }

        Invoke-Git -Arguments @("switch", "-c", "secret-history", "main") | Out-Null
        $syntheticToken = "github_pat_" + ("A" * 24)
        Set-Content -Path "content-check.txt" -Value $syntheticToken -NoNewline
        Invoke-Git -Arguments @("add", "content-check.txt") | Out-Null
        Set-Content -Path "content-check.txt" -Value "safe working-tree version" -NoNewline
        Assert-ScannerRejects -ExpectedMessage "GitHub token" -Scenario "a staged blob differing from the working tree" -Arguments @("-StagedOnly")

        Invoke-Git -Arguments @("commit", "-m", "Synthetic committed secret test") | Out-Null
        Invoke-Git -Arguments @("add", "content-check.txt") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Remove synthetic token from tip") | Out-Null
        Assert-RejectedPush -ExpectedMessage "GitHub token" -Scenario "a secret in a prior commit removed from the final tree" -Refspecs @("secret-history")

        Invoke-Git -Arguments @("switch", "-c", "binary-artifact", "main") | Out-Null
        Set-Content -Path "unexpected.exe" -Value "synthetic binary artifact marker"
        Invoke-Git -Arguments @("add", "unexpected.exe") | Out-Null
        Assert-ScannerRejects -ExpectedMessage "UNAPPROVED BINARY ARTIFACT" -Scenario "an unapproved executable artifact" -Arguments @("-StagedOnly")

        Invoke-Git -Arguments @("switch", "-c", "missing-scanner", "main") | Out-Null
        Set-Content -Path "missing-scanner-test.txt" -Value "safe content"
        Invoke-Git -Arguments @("add", "missing-scanner-test.txt") | Out-Null
        Invoke-Git -Arguments @("commit", "-m", "Missing scanner hook test") | Out-Null
        Remove-Item -LiteralPath "scripts\pre-push-safety-check.ps1" -Force
        Assert-RejectedPush -ExpectedMessage "scanner is missing" -Scenario "a missing scanner" -Refspecs @("missing-scanner")
        Copy-Item (Join-Path $sourceRoot "scripts\pre-push-safety-check.ps1") "scripts\pre-push-safety-check.ps1"

        $nonRepository = Join-Path $testRoot "not-a-repository"
        New-Item -ItemType Directory -Path $nonRepository -Force | Out-Null
        $output = Invoke-Scanner -Arguments @("-StagedOnly", "-RepositoryRoot", $nonRepository) -ExpectedExitCode 1
        if ($output -notmatch "failed with exit code") {
            throw "Scanner did not fail closed on a Git command failure. Output: $output"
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
