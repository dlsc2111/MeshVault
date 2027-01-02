param(
    [switch]$StagedOnly,
    [string]$RepositoryRoot
)

$ErrorActionPreference = "Stop"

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

try {
    if (-not $RepositoryRoot) {
        $RepositoryRoot = Join-Path $PSScriptRoot ".."
    }
    if (-not (Test-Path -LiteralPath $RepositoryRoot -PathType Container)) {
        throw "Repository root is missing or inaccessible."
    }

    $root = (Resolve-Path -LiteralPath $RepositoryRoot).Path
    Set-Location -LiteralPath $root
    $gitRoot = (Invoke-Git -Arguments @("rev-parse", "--show-toplevel") | Select-Object -First 1)
    $gitRoot = (Resolve-Path -LiteralPath $gitRoot).Path
    if (-not [string]::Equals($root.TrimEnd('\', '/'), $gitRoot.TrimEnd('\', '/'), [StringComparison]::OrdinalIgnoreCase)) {
        throw "The requested scan directory is not the Git repository root."
    }

    if ($StagedOnly) {
        $files = @(Invoke-Git -Arguments @("diff", "--cached", "--name-only", "--diff-filter=ACMR") | Where-Object { $_ })
    } else {
        $files = @(Invoke-Git -Arguments @("ls-files") | Where-Object { $_ })
    }
    if ($files.Count -eq 0) {
        throw "No files were returned for scanning; refusing to pass an empty scan."
    }

    $blockedPath = '(?i)(^|/)(Data|Downloads|Merged_Data|bin|build|dist|release|out)(/|$)|(^|/)library_location\.json$|(^|/)\.env($|\.)|(^|/)(credentials|secrets?|auth|tokens?)[^/]*\.json$|\.(key|pem|pfx|p12|pvk|snk|cer|crt|p7b|p7s|spc)$'
    $secretPatterns = @(
        @{ Name = "Private key"; Pattern = '-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----' },
        @{ Name = "GitHub token"; Pattern = '(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})' },
        @{ Name = "AWS access key"; Pattern = '(?:AKIA|ASIA)[A-Z0-9]{16}' },
        @{ Name = "Credential assignment"; Pattern = '(?i)(?:password|passwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret)\s*[:=]\s*[\x22\x27][^\x22\x27\r\n]{8,}[\x22\x27]' }
    )
    $findings = New-Object System.Collections.Generic.List[string]
    $symlinks = @(Invoke-Git -Arguments @("ls-files", "--stage") | Where-Object { $_ -match '^120000 ' })
    if ($symlinks.Count -gt 0) {
        throw "Tracked symlinks are not allowed by the publication scanner."
    }
    $rootPrefix = $root.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar

    foreach ($file in $files) {
        if ([IO.Path]::IsPathRooted($file) -or $file -match '(^|[\\/])\.\.([\\/]|$)') {
            throw "Git returned an unsafe path; refusing to scan: $file"
        }

        $normalized = $file.Replace('\', '/')
        if ($normalized -match $blockedPath) {
            $findings.Add("BLOCKED PRIVATE/GENERATED PATH: $normalized")
            continue
        }

        $fullPath = [IO.Path]::GetFullPath((Join-Path $root $file))
        if (-not $fullPath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Git returned a path outside the repository; refusing to scan: $file"
        }
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            throw "Tracked or staged file is missing or inaccessible: $normalized"
        }

        try {
            $bytes = [IO.File]::ReadAllBytes($fullPath)
        } catch {
            throw "Could not read file for scanning: $normalized. $($_.Exception.Message)"
        }

        $contents = @(
            [Text.Encoding]::ASCII.GetString($bytes),
            [Text.Encoding]::Unicode.GetString($bytes),
            [Text.Encoding]::BigEndianUnicode.GetString($bytes)
        )
        foreach ($secret in $secretPatterns) {
            foreach ($content in $contents) {
                if ([regex]::IsMatch($content, $secret.Pattern)) {
                    $findings.Add("$($secret.Name): $normalized")
                    break
                }
            }
        }
    }

    if ($findings.Count -gt 0) {
        Write-Host "Publication safety check failed:" -ForegroundColor Red
        $findings | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
        exit 1
    }

    if ($StagedOnly) {
        Write-Host "Secret scan and staged private/generated path check passed."
    } else {
        Write-Host "Secret scan and tracked private/generated path check passed."
    }
    exit 0
} catch {
    [Console]::Error.WriteLine("Publication safety check failed closed: $($_.Exception.Message)")
    exit 1
}
