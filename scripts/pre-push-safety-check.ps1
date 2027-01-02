param(
    [switch]$StagedOnly,
    [switch]$PrePush,
    [string]$RepositoryRoot
)

$ErrorActionPreference = "Stop"

function Invoke-GitText {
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

function Invoke-GitBytes {
    param([string[]]$Arguments)

    $gitCommand = Get-Command git -ErrorAction Stop
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo.FileName = $gitCommand.Source
    $process.StartInfo.Arguments = $Arguments -join " "
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardOutput = $true
    $process.StartInfo.RedirectStandardError = $true

    $buffer = New-Object System.IO.MemoryStream
    try {
        if (-not $process.Start()) {
            throw "Could not start Git to read object data."
        }
        $errorTask = $process.StandardError.ReadToEndAsync()
        $process.StandardOutput.BaseStream.CopyTo($buffer)
        $process.WaitForExit()
        $errorText = $errorTask.Result
        if ($process.ExitCode -ne 0) {
            throw "git $($Arguments -join ' ') failed with exit code $($process.ExitCode). $errorText"
        }
        return ,$buffer.ToArray()
    } finally {
        $buffer.Dispose()
        $process.Dispose()
    }
}

function Convert-NulSeparatedUtf8 {
    param([byte[]]$Bytes)

    try {
        $encoding = [System.Text.UTF8Encoding]::new($false, $true)
        $text = $encoding.GetString($Bytes)
    } catch {
        throw "Git returned path data that is not valid UTF-8."
    }
    return @($text.Split([char]0) | Where-Object { $_ -ne "" })
}

function Get-RawDiffEntries {
    param([byte[]]$Bytes)

    $fields = @(Convert-NulSeparatedUtf8 -Bytes $Bytes)
    if (($fields.Count % 2) -ne 0) {
        throw "Git returned an incomplete raw diff; refusing to scan."
    }

    $entries = New-Object System.Collections.Generic.List[object]
    for ($index = 0; $index -lt $fields.Count; $index += 2) {
        $header = $fields[$index]
        $path = $fields[$index + 1]
        if ($header -notmatch '^:([0-7]{6}) ([0-7]{6}) ([0-9a-f]{40,64}) ([0-9a-f]{40,64}) ([A-Z][0-9]*)$') {
            throw "Git returned an unsupported raw diff entry; refusing to scan."
        }
        $entries.Add([pscustomobject]@{
            OldMode = $Matches[1]
            NewMode = $Matches[2]
            OldOid  = $Matches[3]
            NewOid  = $Matches[4]
            Status  = $Matches[5]
            Path    = $path
        })
    }
    return $entries.ToArray()
}

function Get-TreeEntries {
    param([string]$Commit)

    if ($Commit -notmatch '^(?:[0-9a-f]{40}|[0-9a-f]{64})$') {
        throw "Git returned an invalid commit ID; refusing to scan."
    }
    $fields = @(Convert-NulSeparatedUtf8 -Bytes (Invoke-GitBytes -Arguments @("ls-tree", "-r", "-z", $Commit)))
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($field in $fields) {
        $separator = $field.IndexOf([char]9)
        if ($separator -lt 0) {
            throw "Git returned an incomplete tree entry; refusing to scan."
        }
        $metadata = $field.Substring(0, $separator)
        $path = $field.Substring($separator + 1)
        if ($metadata -notmatch '^([0-7]{6}) (blob|commit) ([0-9a-f]{40,64})$') {
            throw "Git returned an unsupported tree entry; refusing to scan."
        }
        $entries.Add([pscustomobject]@{
            Mode = $Matches[1]
            Type = $Matches[2]
            Oid  = $Matches[3]
            Path = $path
        })
    }
    return $entries.ToArray()
}

function Test-BinaryContent {
    param([byte[]]$Bytes)

    if ($Bytes.Length -ge 2 -and (($Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) -or ($Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF))) {
        return $false
    }
    $controlCount = 0
    foreach ($byte in $Bytes) {
        if ($byte -eq 0 -or ($byte -lt 9) -or ($byte -gt 13 -and $byte -lt 32)) {
            $controlCount++
        }
    }
    return ($controlCount -gt 0 -and $controlCount / [Math]::Max(1, $Bytes.Length) -gt 0.02)
}

try {
    if ($StagedOnly -and $PrePush) {
        throw "Choose either staged-file scanning or pre-push scanning, not both."
    }
    if (-not $StagedOnly -and -not $PrePush) {
        throw "An explicit scan mode is required."
    }
    if (-not $RepositoryRoot) {
        $RepositoryRoot = Join-Path $PSScriptRoot ".."
    }
    if (-not (Test-Path -LiteralPath $RepositoryRoot -PathType Container)) {
        throw "Repository root is missing or inaccessible."
    }

    $root = (Resolve-Path -LiteralPath $RepositoryRoot).Path
    Set-Location -LiteralPath $root
    $gitRoot = (Invoke-GitText -Arguments @("rev-parse", "--show-toplevel") | Select-Object -First 1)
    $gitRoot = (Resolve-Path -LiteralPath $gitRoot).Path
    if (-not [string]::Equals($root.TrimEnd('\', '/'), $gitRoot.TrimEnd('\', '/'), [StringComparison]::OrdinalIgnoreCase)) {
        throw "The requested scan directory is not the Git repository root."
    }

    $blockedPath = '(?i)(^|/)(Data|Downloads|Merged_Data|bin|build|dist|release|out|portable_data|portabledata|_internal)(/|$)|(^|/)library_location\.json$|(^|/)\.env($|\.)|(^|/)(credentials?|secrets?|auth|tokens?)([._-].*)?$|(^|/)(history|library|settings|bookmarks)\.json$|(^|/)\.(netrc|npmrc|pypirc|git-credentials)$|(^|/)\.aws/credentials$|(^|/)\.docker/config\.json$|(^|/)\.ssh/|\.(key|pem|pfx|p12|pvk|snk|cer|crt|p7b|p7s|spc|jks|keystore|jceks|p8|ppk|mobileprovision|provisionprofile)$'
    $binaryExtension = '(?i)\.(exe|dll|pyd|pyz|zip|7z|rar|tar|gz|bz2|xz|msi|msix|whl|so|dylib|o|obj|bin|pdf|docx|xlsx|pptx|jar|war|class|wasm|apk|dmg|iso|sqlite|sqlite3|db|dat|psd|ai|blend|ttf|otf|mp4|mkv|webm|mov|mp3|m4a|wav|flac|opus|ogg)$'
    $secretPatterns = @(
        @{ Name = "Private key"; Pattern = '-----BEGIN (?:(?:RSA|EC|OPENSSH|DSA|ENCRYPTED) )?PRIVATE KEY-----' },
        @{ Name = "PGP private key"; Pattern = '-----BEGIN PGP PRIVATE KEY' + ' BLOCK-----' },
        @{ Name = "GitHub token"; Pattern = '(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})' },
        @{ Name = "AWS access key"; Pattern = '(?:AKIA|ASIA)[A-Z0-9]{16}' },
        @{ Name = "Credential assignment"; Pattern = '(?i)(?:password|passwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret)\s*[:=]\s*[\x22\x27][^\x22\x27\r\n]{8,}[\x22\x27]' }
    )
    $findings = New-Object System.Collections.Generic.List[string]
    $scannedBlobs = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

    function Add-BlobForScan {
        param([string]$Oid, [string]$Path, [string]$Mode)

        if ($Mode -ne "100644" -and $Mode -ne "100755") {
            $findings.Add("UNSUPPORTED FILE MODE: $Path")
            return
        }
        if ($Oid -notmatch '^(?:[0-9a-f]{40}|[0-9a-f]{64})$') {
            throw "Git returned an invalid blob ID for '$Path'; refusing to scan."
        }
        $sizeOutput = @(Invoke-GitText -Arguments @("cat-file", "-s", $Oid))
        if ($sizeOutput.Count -ne 1 -or $sizeOutput[0] -notmatch '^\d+$') {
            throw "Could not verify blob size for '$Path'; refusing to scan."
        }
        if ([long]$sizeOutput[0] -gt 33554432) {
            $findings.Add("UNAPPROVED OVERSIZED BLOB: $Path")
            return
        }
        if ($Path -ceq "meshvault.ico") {
            $bytes = Invoke-GitBytes -Arguments @("cat-file", "blob", $Oid)
            if ($bytes.Length -lt 4 -or $bytes[0] -ne 0 -or $bytes[1] -ne 0 -or $bytes[2] -ne 1 -or $bytes[3] -ne 0) {
                $findings.Add("INVALID PERMITTED ICON ASSET: $Path")
            }
        } elseif ($Path -match $binaryExtension) {
            $findings.Add("UNAPPROVED BINARY ARTIFACT: $Path")
            return
        } elseif (-not $scannedBlobs.Contains($Oid)) {
            $bytes = Invoke-GitBytes -Arguments @("cat-file", "blob", $Oid)
            if (Test-BinaryContent -Bytes $bytes) {
                $findings.Add("UNAPPROVED BINARY ARTIFACT: $Path")
                return
            }
        } elseif ($Path -ceq "meshvault.ico") {
            return
        }

        if (-not $scannedBlobs.Contains($Oid)) {
            $bytes = Invoke-GitBytes -Arguments @("cat-file", "blob", $Oid)
            $contents = @(
                [Text.Encoding]::ASCII.GetString($bytes),
                [Text.Encoding]::Unicode.GetString($bytes),
                [Text.Encoding]::BigEndianUnicode.GetString($bytes)
            )
            foreach ($secret in $secretPatterns) {
                foreach ($content in $contents) {
                    if ([regex]::IsMatch($content, $secret.Pattern)) {
                        $findings.Add("$($secret.Name): $Path")
                        break
                    }
                }
            }
            [void]$scannedBlobs.Add($Oid)
        }
    }

    function Assert-ScannablePath {
        param([string]$Path)

        $normalized = $Path.Replace('\', '/')
        if (-not $normalized -or $normalized.StartsWith("/") -or $normalized -match '(^|/)\.\.?(/|$)') {
            throw "Git returned an unsafe path; refusing to scan."
        }
        if ($normalized -match $blockedPath) {
            $findings.Add("BLOCKED PRIVATE/CREDENTIAL PATH: $normalized")
            return $false
        }
        if ($normalized -match $binaryExtension -and $normalized -cne "meshvault.ico") {
            $findings.Add("UNAPPROVED BINARY ARTIFACT: $normalized")
            return $false
        }
        if ($normalized -match '\.ico$' -and $normalized -cne "meshvault.ico") {
            $findings.Add("UNAPPROVED BINARY ARTIFACT: $normalized")
            return $false
        }
        return $true
    }

    if ($StagedOnly) {
        $rawDiff = Invoke-GitBytes -Arguments @("diff", "--cached", "--raw", "--full-index", "--abbrev=64", "-z", "--no-renames")
        $entries = @(Get-RawDiffEntries -Bytes $rawDiff)
        if ($entries.Count -eq 0) {
            throw "No staged changes were returned for scanning."
        }
        foreach ($entry in $entries) {
            $shouldScan = Assert-ScannablePath -Path $entry.Path
            if (-not $shouldScan -or $entry.Status -eq "D") {
                continue
            }
            if ($entry.Status -notmatch '^[AMT]$') {
                throw "Git returned an unsupported staged status for '$($entry.Path)'."
            }
            Add-BlobForScan -Oid $entry.NewOid -Path $entry.Path -Mode $entry.NewMode
        }
    } else {
        $shallowState = @(Invoke-GitText -Arguments @("rev-parse", "--is-shallow-repository"))
        if ($shallowState.Count -ne 1 -or $shallowState[0] -ne "false") {
            throw "Shallow or unverifiable repository history cannot be safely scanned."
        }
        $updates = New-Object System.Collections.Generic.List[object]
        while ($null -ne ($line = [Console]::In.ReadLine())) {
            $parts = @($line.Trim() -split '\s+')
            if ($parts.Count -ne 4) {
                throw "Git supplied a malformed pre-push ref update; refusing to publish."
            }
            if ($parts[1] -notmatch '^(?:[0-9a-f]{40}|[0-9a-f]{64})$' -or
                $parts[3] -notmatch '^(?:[0-9a-f]{40}|[0-9a-f]{64})$') {
                throw "Git supplied an invalid pre-push object ID; refusing to publish."
            }
            $updates.Add([pscustomobject]@{
                LocalRef  = $parts[0]
                LocalOid  = $parts[1]
                RemoteRef = $parts[2]
                RemoteOid = $parts[3]
            })
        }
        if ($updates.Count -eq 0) {
            throw "Git supplied no pre-push ref updates; refusing to publish."
        }

        $scannedCommits = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($update in $updates) {
            if ($update.LocalOid -match '^0+$') {
                continue
            }
            if ($update.RemoteOid -match '^0+$') {
                $commits = @(Invoke-GitText -Arguments @("rev-list", $update.LocalOid))
            } else {
                $commits = @(Invoke-GitText -Arguments @("rev-list", "$($update.RemoteOid)..$($update.LocalOid)"))
            }
            foreach ($commit in $commits) {
                $commit = $commit.Trim()
                if ($commit -notmatch '^(?:[0-9a-f]{40}|[0-9a-f]{64})$') {
                    throw "Git returned an invalid commit ID; refusing to scan."
                }
                if (-not $scannedCommits.Add($commit)) {
                    continue
                }
                foreach ($entry in (Get-TreeEntries -Commit $commit)) {
                    $shouldScan = Assert-ScannablePath -Path $entry.Path
                    if (-not $shouldScan) {
                        continue
                    }
                    if ($entry.Type -ne "blob") {
                        $findings.Add("UNSUPPORTED GIT OBJECT TYPE: $($entry.Path)")
                        continue
                    }
                    Add-BlobForScan -Oid $entry.Oid -Path $entry.Path -Mode $entry.Mode
                }
            }
        }
    }

    if ($findings.Count -gt 0) {
        Write-Host "Publication safety check failed:" -ForegroundColor Red
        $findings | Sort-Object -Unique | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
        exit 1
    }

    if ($StagedOnly) {
        Write-Host "Exact staged Git blob scan passed."
    } else {
        Write-Host "Pre-push commit and blob scan passed for every supplied ref update."
    }
    exit 0
} catch {
    [Console]::Error.WriteLine("Publication safety check failed closed: $($_.Exception.Message)")
    exit 1
}
