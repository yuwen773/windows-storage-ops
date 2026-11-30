#requires -Version 5.1
<#
.SYNOPSIS
    Self-verification suite for windows-storage-ops skill repository.
    Checks:
      1. Zero leaked private paths/usernames/secrets across all files.
      2. Clean PowerShell 5.1 AST syntax parse on every scripts/*.ps1.
      3. Valid JSON on .claude-plugin/marketplace.json and tests/test-prompts.json.
      4. End-to-end sandbox test of invoke-storage-plan.ps1 (Auth block -> DryRun -> Execute -> LIFO Undo).
#>

$ErrorActionPreference = 'Stop'
$skillRoot = Split-Path -Path $PSScriptRoot -Parent
$failures = 0

Write-Host "================ WINDOWS-STORAGE-OPS VERIFY SUITE ================" -ForegroundColor Cyan

# 1. Privacy & Hardcoded Path Leak Scan
Write-Host "`n[1/4] Privacy & Hardcoded Path Leak Scan..." -ForegroundColor Yellow
$patterns = New-Object System.Collections.Generic.List[string]
$patterns.Add('C:\\Users\\(?!(?:dev|user|YourName|runneradmin|runner|Administrator|Default|Public|<user>)\b)[A-Za-z0-9._-]+\\')
$patterns.Add('sk-[A-Za-z0-9]{20,}')
$patterns.Add('ghp_[A-Za-z0-9]{20,}')
$patterns.Add('AKIA[0-9A-Z]{16}')
$patterns.Add('-----BEGIN (?:RSA |OPENSSH |EC )?PRIVATE KEY-----')

$localDenylist = Join-Path $skillRoot ".privacy-denylist.local"
if (Test-Path -LiteralPath $localDenylist) {
    Get-Content -LiteralPath $localDenylist -Encoding UTF8 | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith('#')) { $patterns.Add($line) }
    }
}
$forbiddenPattern = ($patterns | ForEach-Object { "(?:$_)" }) -join '|'

$leakHits = @()
Get-ChildItem -LiteralPath $skillRoot -Recurse -File | Where-Object {
    $_.Name -ne '.privacy-denylist.local' -and
    $_.FullName -notmatch '\\\.git\\' -and
    $_.Extension -notin @('.gif','.png','.jpg','.ico')
} | ForEach-Object {
    $m = Select-String -Path $_.FullName -Pattern $forbiddenPattern -ErrorAction SilentlyContinue
    if ($m) { $leakHits += $m }
}
if ($leakHits.Count -eq 0) {
    Write-Host "  [PASS] 0 private path / secret leaks found." -ForegroundColor Green
} else {
    $failures++
    Write-Host "  [FAIL] Found $($leakHits.Count) leak(s):" -ForegroundColor Red
    $leakHits | ForEach-Object { Write-Host "    $($_.Path):$($_.LineNumber): $($_.Line.Trim())" -ForegroundColor Red }
}

# 2. PowerShell 5.1 AST Syntax Validation
Write-Host "`n[2/4] PowerShell 5.1 AST Syntax Validation..." -ForegroundColor Yellow
$psFiles = @(Get-ChildItem -LiteralPath (Join-Path $skillRoot "scripts") -Filter "*.ps1")
$parseErrs = 0
foreach ($f in $psFiles) {
    $tokens = $null; $errs = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
    if ($errs.Count -gt 0) {
        $parseErrs += $errs.Count
        Write-Host "  [FAIL] $($f.Name): $($errs[0].Message)" -ForegroundColor Red
    } else {
        Write-Host "  [PASS] $($f.Name)" -ForegroundColor Green
    }
}
if ($parseErrs -gt 0) { $failures++ }

# 3. JSON Manifest & Test Suite Validation
Write-Host "`n[3/4] JSON Schema Validation..." -ForegroundColor Yellow
foreach ($rel in @('.claude-plugin\marketplace.json','tests\test-prompts.json')) {
    $jp = Join-Path $skillRoot $rel
    try {
        $null = Get-Content -LiteralPath $jp -Raw -Encoding UTF8 | ConvertFrom-Json
        Write-Host "  [PASS] $rel" -ForegroundColor Green
    } catch {
        $failures++
        Write-Host "  [FAIL] $rel : $($_.Exception.Message)" -ForegroundColor Red
    }
}

# 4. End-to-End Sandbox Test (Auth Gate -> Dry-Run -> Execute -> LIFO Undo + Edge Regressions)
Write-Host "`n[4/4] End-to-End Sandbox Test (Auth Gate -> Dry-Run -> Execute -> LIFO Undo + Regressions)..." -ForegroundColor Yellow
$sbx = Join-Path $env:TEMP ("wso_verify_" + [guid]::NewGuid().ToString('N').Substring(0,8))
$logDir = Join-Path $sbx "logs"
$tmpEnv = "WSO_VERIFY_TMP_" + [guid]::NewGuid().ToString('N').Substring(0,8)
$srcDir = Join-Path $sbx 'src_$money'
$dstDir = Join-Path $sbx 'dst_$money'
try {
    New-Item -ItemType Directory -Path $srcDir,"$sbx\cache_dir","$sbx\external_target","$sbx\junk_with_junction" -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $srcDir "data.txt") -Value "ok" -Encoding UTF8
    Set-Content -Path "$sbx\cache_dir\junk.tmp" -Value "tmp" -Encoding UTF8
    Set-Content -Path "$sbx\external_target\precious.txt" -Value "KEEP_ME" -Encoding UTF8
    Set-Content -Path "$sbx\junk_with_junction\stale.tmp" -Value "stale" -Encoding UTF8
    cmd.exe /c "mklink /J `"$sbx\junk_with_junction\ext_link`" `"$sbx\external_target`"" 2>&1 | Out-Null
    if (-not (Test-Path -LiteralPath "$sbx\junk_with_junction\ext_link\precious.txt")) { throw "Failed to create test junction!" }
    [System.IO.File]::WriteAllText("$sbx\app.ini", "path=C:\Old", (New-Object System.Text.UTF8Encoding($false)))

    $planFile = Join-Path $sbx "plan.json"
    $planJson = @{
        name = "verify-sandbox"
        actions = @(
            @{ type = "move_dir_atomic"; source = $srcDir; destination = $dstDir; description = "move dollar path" },
            @{ type = "clean_cache_best_effort"; path = "$sbx\cache_dir"; description = "clean" },
            @{ type = "remove_longpath_dir"; path = "$sbx\junk_with_junction"; description = "remove dir with junction safely" },
            @{ type = "update_text_replace"; path = "$sbx\app.ini"; find = "C:\Old"; replace = "D:\New"; description = "edit no-BOM ini" },
            @{ type = "set_env_var"; scope = "User"; name = $tmpEnv; value = "D:\TempCache"; description = "create temp env var" }
        )
    } | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($planFile, $planJson, (New-Object System.Text.UTF8Encoding($false)))

    $execScript = Join-Path $PSScriptRoot "invoke-storage-plan.ps1"

    # 4a. Auth gate must block (exit 2) -- expect stderr under Continue
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $execScript -PlanPath $planFile -Execute -LogDir $logDir 2>&1
    $authCode = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if ($authCode -ne 2) { throw "Auth gate returned $authCode instead of 2" }

    # 4b. Dry-run must not mutate
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $execScript -PlanPath $planFile -LogDir $logDir 2>&1 | Out-Null
    if (-not (Test-Path -LiteralPath (Join-Path $srcDir "data.txt")) -or (Test-Path -LiteralPath $dstDir) -or -not (Test-Path "$sbx\junk_with_junction\stale.tmp") -or ($null -ne [Environment]::GetEnvironmentVariable($tmpEnv, 'User'))) {
        throw "Dry-run mutated files or env!"
    }

    # 4c. Authorized execute must mutate, preserve junction target (/XJ), preserve no-BOM, set env, & emit log/json/undo
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $execScript -PlanPath $planFile -Execute -ConfirmedByUser -LogDir $logDir 2>&1 | Out-Null
    $undo = Get-ChildItem $logDir -Filter "undo_*.ps1" | Select-Object -First 1
    $resJson = Get-ChildItem $logDir -Filter "result_*.json" | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ((Test-Path -LiteralPath $srcDir) -or -not (Test-Path -LiteralPath (Join-Path $dstDir "data.txt")) -or -not $undo -or -not $resJson) {
        throw "Execute failed or missing undo/result artifact!"
    }
    if ((Test-Path "$sbx\junk_with_junction") -or -not (Test-Path "$sbx\external_target\precious.txt") -or ((Get-Content "$sbx\external_target\precious.txt" -Raw).Trim() -ne "KEEP_ME")) {
        throw "Junction protection (/XJ) failed: external target was modified or junk_with_junction remained!"
    }
    $appBytes = [System.IO.File]::ReadAllBytes("$sbx\app.ini")
    if ($appBytes.Length -ge 3 -and $appBytes[0] -eq 0xEF -and $appBytes[1] -eq 0xBB -and $appBytes[2] -eq 0xBF) {
        throw "update_text_replace injected an unexpected UTF-8 BOM!"
    }
    $jsonBytes = [System.IO.File]::ReadAllBytes($resJson.FullName)
    if ($jsonBytes.Length -ge 3 -and $jsonBytes[0] -eq 0xEF -and $jsonBytes[1] -eq 0xBB -and $jsonBytes[2] -eq 0xBF) {
        throw "result_*.json was written with a UTF-8 BOM!"
    }
    if ([Environment]::GetEnvironmentVariable($tmpEnv, 'User') -ne 'D:\TempCache') {
        throw "set_env_var failed to set $tmpEnv!"
    }

    # 4d. Undo must restore dollar-path moved dir, no-BOM config, & remove newly created env var ($null)
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $undo.FullName 2>&1 | Out-Null
    if (-not (Test-Path -LiteralPath (Join-Path $srcDir "data.txt")) -or (Test-Path -LiteralPath $dstDir) -or ([System.IO.File]::ReadAllText("$sbx\app.ini", [System.Text.Encoding]::UTF8).Trim() -ne "path=C:\Old")) {
        throw "Undo failed to restore directory or config state!"
    }
    if ($null -ne [Environment]::GetEnvironmentVariable($tmpEnv, 'User')) {
        throw "Undo failed to remove newly created env var $tmpEnv!"
    }

    # 4e. Parser unit regression: quoted MySQL --defaults-file path containing spaces
    $sampleMysql = '"C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe" --defaults-file="C:\ProgramData\MySQL\MySQL Server 8.0\my.ini" MySQL80'
    if ($sampleMysql -notmatch '--defaults-file=(?:"([^"]+)"|([^\s]+))') {
        throw "MySQL --defaults-file regex failed to match!"
    }
    $parsedIni = if ($Matches[1]) { $Matches[1] } else { $Matches[2] }
    if ($parsedIni -ne 'C:\ProgramData\MySQL\MySQL Server 8.0\my.ini') {
        throw "MySQL --defaults-file regex truncated spaces: got '$parsedIni'"
    }

    Write-Host "  [PASS] AuthGate=2, DryRun=0-mutation, Execute=OK, Junction=safe, NoBOM=OK, EnvNullUndo=OK, DollarPathUndo=OK." -ForegroundColor Green
} catch {
    $failures++
    Write-Host "  [FAIL] Sandbox test: $($_.Exception.Message)" -ForegroundColor Red
} finally {
    [Environment]::SetEnvironmentVariable($tmpEnv, $null, 'User')
    [Environment]::SetEnvironmentVariable($tmpEnv, $null, 'Process')
    if (Test-Path -LiteralPath "$sbx\junk_with_junction\ext_link") {
        cmd.exe /c "rmdir `"$sbx\junk_with_junction\ext_link`"" 2>&1 | Out-Null
    }
    Remove-Item -LiteralPath $sbx -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host "`n================ RESULT: $failures FAILURE(S) ================" -ForegroundColor $(if($failures -eq 0){'Green'}else{'Red'})
exit $failures
