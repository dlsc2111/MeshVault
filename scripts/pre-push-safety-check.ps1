$ErrorActionPreference = "Stop"

param(
    [switch]$StagedOnly
)

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $Root

if ($StagedOnly) {
    $files = @(git diff --cached --name-only --diff-filter=ACMR)
} else {
    $files = @(git ls-files)
}

$blockedPath = '(?i)(^|/)(Data|Downloads|Merged_Data|bin|build|dist|release|out)(/|$)|(^|/)library_location\.json$|(^|/)\.env($|\.)|(^|/)(credentials|secrets?|auth|tokens?)[^/]*\.json$|\.?(key|pem|pfx|p12|pvk|snk|cer|crt|p7b|p7s|spc)$'

$secretPatterns = @(
    @{ Name = "Private key"; Pattern = "-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----" },
    @{ Name = "GitHub token"; Pattern = "(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})" },
    @{ Name = "AWS access key"; Pattern = "(?:AKIA|ASIA)[A-Z0-9]{16}" },
    @{ Name = "Credential assignment"; Pattern = "(?i)(?:password|passwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret)\s*[:=]\s*[`"'][^`"'\r\n]{8,}[`"']" }
)

$textExtensions = @(".txt",".md",".ps1",".bat",".cmd",".py",".json",".yaml",".yml",".toml",".ini",".cfg",".conf",".xml",".cs",".js",".ts",".html",".css",".gitignore")
$binaryExtensions = @(".exe",".dll",".pyd",".pyz",".zip",".png",".jpg",".jpeg",".gif",".ico",".mp3",".mp4",".mkv",".mov",".wav",".flac",".opus",".ogg",".pfx",".p12",".key",".pem")

$findings = New-Object System.Collections.Generic.List[string]

foreach ($file in $files) {
    if (-not $file) { continue }
    $normalized = $file.Replace('\', '/')

    if ($normalized -match $blockedPath) {
        $findings.Add("BLOCKED PRIVATE/GENERATED PATH: $normalized")
    }

    $fullPath = Join-Path $Root $normalized
    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) { continue }

    $extension = [IO.Path]::GetExtension($normalized).ToLowerInvariant()
    if ($binaryExtensions -contains $extension) { continue }
    if ($textExtensions -notcontains $extension -and $normalized -notmatch '/\.gitignore$') { continue }

    $lines = [IO.File]::ReadAllLines($fullPath)
    for ($i = 0; $i -lt $lines.Count; $i++) {
        foreach ($secret in $secretPatterns) {
            if ($lines[$i] -match $secret.Pattern) {
                $findings.Add("$($secret.Name): $normalized:$($i + 1)")
                break
            }
        }
    }
}

if ($findings.Count -gt 0) {
    Write-Host "Publication safety check failed:" -ForegroundColor Red
    $findings | ForEach-Object { Write-Host "  $_" }
    exit 1
}

if ($StagedOnly) {
    Write-Host "Secret scan and staged private/generated path check passed."
} else {
    Write-Host "Secret scan and tracked private/generated path check passed."
}
