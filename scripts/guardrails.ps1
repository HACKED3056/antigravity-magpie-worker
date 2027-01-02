# Guardrail helpers dot-sourced by dispatch.ps1 (Windows PowerShell 5.1 compatible)

function Get-GitStatusMap {
  param([string]$RepoDir)
  $map = @{}
  $prevEAP = $ErrorActionPreference
  try {
    $ErrorActionPreference = "Continue"
    $lines = & git -c core.quotepath=false -C $RepoDir status --porcelain -uall 2>$null
    $code = $LASTEXITCODE
    if ($code -ne 0) { return $null }
    foreach ($line in $lines) {
      $s = [string]$line
      if ([string]::IsNullOrWhiteSpace($s) -or $s.Length -lt 4) { continue }
      $status = $s.Substring(0, 2)
      $pathPart = $s.Substring(3).Trim()
      if ($pathPart -match ' -> ') {
        $pathPart = ($pathPart -split ' -> ')[-1].Trim()
      }
      $pathPart = $pathPart.Trim('"') -replace '\\', '/'
      if (-not [string]::IsNullOrWhiteSpace($pathPart)) {
        $map[$pathPart] = $status
      }
    }
    return $map
  } catch {
    return $null
  } finally {
    $ErrorActionPreference = $prevEAP
  }
}

function ConvertTo-WinArgString {
  param([string[]]$ArgsList)
  $parts = New-Object System.Collections.Generic.List[string]
  foreach ($arg in $ArgsList) {
    if ($null -eq $arg -or $arg.Length -eq 0) {
      $parts.Add('""')
    } elseif ($arg -notmatch '[\s"]') {
      $parts.Add($arg)
    } else {
      $sb = New-Object System.Text.StringBuilder
      [void]$sb.Append('"')
      $bsCount = 0
      for ($i = 0; $i -lt $arg.Length; $i++) {
        $ch = $arg[$i]
        if ($ch -eq '\') {
          $bsCount++
        } elseif ($ch -eq '"') {
          if ($bsCount -gt 0) { [void]$sb.Append('\' * ($bsCount * 2)); $bsCount = 0 }
          [void]$sb.Append('\"')
        } else {
          if ($bsCount -gt 0) { [void]$sb.Append('\' * $bsCount); $bsCount = 0 }
          [void]$sb.Append($ch)
        }
      }
      if ($bsCount -gt 0) { [void]$sb.Append('\' * ($bsCount * 2)) }
      [void]$sb.Append('"')
      $parts.Add($sb.ToString())
    }
  }
  return ($parts -join ' ')
}

$script:SizeCheckLockRe = '(^|/)(pnpm-lock\.yaml|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|bun\.lockb?|Cargo\.lock|uv\.lock|poetry\.lock|Pipfile\.lock|composer\.lock|Gemfile\.lock|go\.sum)$'
$script:SizeCheckDirRe  = '(^|/)(dist|build|out|coverage|node_modules|vendor|target|\.next|\.nuxt|\.output|\.svelte-kit|\.vite|\.turbo|__pycache__)/'
$script:SizeCheckExtRe  = '(\.min\.(js|mjs|cjs|css)|\.bundle\.(js|css)|\.d\.ts|\.generated\.[^/]+|_pb2?\.py|\.pb\.go|\.(map|lock|snap|json|jsonl|csv|tsv|sql|md|mdx|txt|log|svg|png|jpe?g|webp|gif|ico|bmp|avif|woff2?|ttf|eot|otf|mp3|mp4|webm|wav|pdf|docx?|xlsx?|pptx?|zip|rar|7z|tar|gz))$'

function Test-CodeFileForSizeCheck {
  param([string]$RelPath)
  $p = $RelPath -replace '\\', '/'
  if ($p -match $script:SizeCheckLockRe -or $p -match $script:SizeCheckDirRe -or $p -match $script:SizeCheckExtRe) { return $false }
  return $true
}

function Invoke-PostRunAudit {
  param(
    [string]$RepoDir,
    $BeforeGit,
    [bool]$IsGitRepo,
    [bool]$ReadOnly,
    [bool]$SkipScopeCheck,
    [string[]]$WriteScopes = @(),
    [int]$MaxFileKB = 20
  )
  $result = [pscustomobject]@{
    ScopeCheck = "SKIPPED"
    OutOfScope = @()
    Changed    = @()
    Warnings   = @()
  }
  if ($SkipScopeCheck -or -not $IsGitRepo -or $null -eq $BeforeGit) { return $result }
  $afterGit = Get-GitStatusMap -RepoDir $RepoDir
  if ($null -eq $afterGit) { return $result }

  $allKeys = @{}
  foreach ($k in $BeforeGit.Keys) { $allKeys[$k] = $true }
  foreach ($k in $afterGit.Keys) { $allKeys[$k] = $true }
  $changedList = New-Object System.Collections.Generic.List[string]
  foreach ($k in ($allKeys.Keys | Sort-Object)) {
    if ($k.StartsWith(".omo/") -or $k.StartsWith(".omo-ds/")) { continue }
    if ((-not $BeforeGit.ContainsKey($k)) -or -not $afterGit.ContainsKey($k) -or $BeforeGit[$k] -ne $afterGit[$k]) {
      $changedList.Add($k)
    }
  }
  $changed = $changedList.ToArray()
  $result.Changed = $changed

  if ($ReadOnly) {
    if ($changed.Count -gt 0) {
      $result.ScopeCheck = "READONLY_VIOLATION (" + ($changed -join ", ") + ")"
      $result.Warnings += "READONLY_VIOLATION: read-only worker modified files (" + ($changed -join ", ") + ")"
    } else {
      $result.ScopeCheck = "READONLY_PASS"
    }
    return $result
  }

  if ($WriteScopes.Count -gt 0) {
    $normScopes = @($WriteScopes | ForEach-Object { (($_ -replace '\\', '/') -replace '^\./', '').TrimEnd('/') })
    $outList = New-Object System.Collections.Generic.List[string]
    foreach ($f in $changed) {
      $fNorm = $f -replace '^\./', ''
      $allowed = $false
      foreach ($sClean in $normScopes) {
        if ($fNorm -eq $sClean -or $fNorm.StartsWith($sClean + "/")) {
          $allowed = $true
          break
        }
      }
      if (-not $allowed) { $outList.Add($f) }
    }
    $result.OutOfScope = $outList.ToArray()
    if ($result.OutOfScope.Count -gt 0) {
      $result.ScopeCheck = "OUT_OF_SCOPE (" + ($result.OutOfScope -join ", ") + ")"
    } else {
      $result.ScopeCheck = "PASS"
    }
  } else {
    $result.ScopeCheck = "SKIPPED"
  }

  $truncPattern = '系统截断|其余代码省略|rest of (the )?code omitted|truncated by system'
  foreach ($f in $changed) {
    $fullPath = Join-Path $RepoDir ($f -replace '/', '\')
    if (Test-Path -LiteralPath $fullPath -PathType Leaf) {
      try {
        $item = Get-Item -LiteralPath $fullPath -ErrorAction Stop
        if ($item.Length -le 524288) {
          $content = [System.IO.File]::ReadAllText($fullPath, [System.Text.Encoding]::UTF8)
          if ($content -match $truncPattern) {
            $result.Warnings += "TRUNCATION_COMMENT_WARNING ($f)"
          }
        }
        if ($MaxFileKB -gt 0 -and (Test-CodeFileForSizeCheck -RelPath $f) -and $item.Length -gt ($MaxFileKB * 1024)) {
          $kb = [math]::Round($item.Length / 1024.0, 1)
          $result.Warnings += "LARGE_FILE_WARNING ($f : ${kb}KB > ${MaxFileKB}KB; split by responsibility)"
        }
      } catch {}
    }
  }
  return $result
}

function Write-DispatchLedger {
  param(
    [string]$LedgerPath,
    [System.Collections.IDictionary]$Entry
  )
  $ledgerDir = Split-Path -Parent $LedgerPath
  if (-not [string]::IsNullOrWhiteSpace($ledgerDir) -and -not (Test-Path -LiteralPath $ledgerDir)) {
    New-Item -ItemType Directory -Force -Path $ledgerDir | Out-Null
  }
  $ledgerLine = ($Entry | ConvertTo-Json -Depth 6 -Compress)
  $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
  $ledgerMutex = New-Object System.Threading.Mutex($false, "Local\MagpieDispatchLedgerMutex")
  $mutexAcquired = $false
  try {
    try {
      $mutexAcquired = $ledgerMutex.WaitOne(5000)
    } catch [System.Threading.AbandonedMutexException] {
      $mutexAcquired = $true
    }
    if (-not $mutexAcquired) {
      [Console]::Error.WriteLine("WARN: ledger mutex wait timed out; attempting retry write.")
    }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
      try {
        [System.IO.File]::AppendAllText($LedgerPath, $ledgerLine + "`n", $utf8NoBom)
        break
      } catch [System.IO.IOException] {
        if ($attempt -lt 3) {
          Start-Sleep -Milliseconds 150
        } else {
          [Console]::Error.WriteLine("WARN: failed to append ledger.jsonl after 3 attempts: $($_.Exception.Message)")
        }
      }
    }
  } finally {
    if ($mutexAcquired) { $ledgerMutex.ReleaseMutex() }
    $ledgerMutex.Dispose()
  }
}

function ConvertFrom-AgyOutput {
  param(
    [string[]]$RawOutput,
    [string]$InitialSessionId = "",
    [bool]$TimedOut = $false
  )
  $sessionId = $InitialSessionId
  $textParts = New-Object System.Collections.Generic.List[string]
  $deltas = New-Object System.Collections.Generic.List[string]
  $errors = New-Object System.Collections.Generic.List[string]
  $hasFinal = $false
  $inT = 0; $outT = 0; $rsnT = 0; $cacheT = 0
  $sIn = 0; $sOut = 0; $sRsn = 0; $sCache = 0
  $lastIdx = -1; $lastType = ""; $lastTool = ""

  foreach ($item in $RawOutput) {
    $trimmed = ([string]$item).Trim()
    if (-not ($trimmed.StartsWith("{") -and $trimmed.EndsWith("}"))) { continue }
    try {
      $o = $trimmed | ConvertFrom-Json
      if ($o.event -eq "init") {
        if ($null -ne $o.conversation_id -and [string]::IsNullOrWhiteSpace($sessionId)) { $sessionId = [string]$o.conversation_id }
      } elseif ($o.event -eq "step_update" -and $null -ne $o.step_update) {
        $su = $o.step_update
        if ($null -ne $su.conversation_id -and [string]::IsNullOrWhiteSpace($sessionId)) { $sessionId = [string]$su.conversation_id }
        if ($null -ne $su.step_index) { $lastIdx = [int]$su.step_index }
        if ($null -ne $su.step_type) { $lastType = [string]$su.step_type }
        if ($null -ne $su.tool_name) { $lastTool = [string]$su.tool_name }
        if ($null -ne $su.text_delta) { $deltas.Add([string]$su.text_delta) }
        if ($su.state -eq "DONE" -and $null -ne $su.usage) {
          $u = $su.usage
          if ($null -ne $u.input_tokens) { $sIn += [int]$u.input_tokens }
          if ($null -ne $u.output_tokens) { $sOut += [int]$u.output_tokens }
          if ($null -ne $u.thinking_tokens) { $sRsn += [int]$u.thinking_tokens }
          if ($null -ne $u.cache_read_tokens) { $sCache += [int]$u.cache_read_tokens }
        }
        if ($su.state -eq "ERROR" -or -not [string]::IsNullOrWhiteSpace([string]$su.error)) {
          $em = [string]$su.error
          if ($em.Length -gt 300) { $em = $em.Substring(0, 300) }
          $errors.Add("STEP_ERROR #$lastIdx`: $em")
        }
      } elseif ($o.event -eq "result" -and $null -ne $o.result) {
        $r = $o.result; $hasFinal = $true
        if ($null -ne $r.conversation_id -and [string]::IsNullOrWhiteSpace($sessionId)) { $sessionId = [string]$r.conversation_id }
        if ($null -ne $r.response) { $textParts.Add([string]$r.response) }
        if ($null -ne $r.usage) {
          $u = $r.usage
          if ($null -ne $u.input_tokens) { $inT = [int]$u.input_tokens }
          if ($null -ne $u.output_tokens) { $outT = [int]$u.output_tokens }
          if ($null -ne $u.thinking_tokens) { $rsnT = [int]$u.thinking_tokens }
          if ($null -ne $u.cache_read_tokens) { $cacheT = [int]$u.cache_read_tokens }
        }
        if ($null -ne $r.status -and [string]$r.status -ne "SUCCESS") { $errors.Add("AGY_STATUS: $($r.status)") }
      } elseif ($null -ne $o.response -or $null -ne $o.usage) {
        $hasFinal = $true
        if ($null -ne $o.conversation_id -and [string]::IsNullOrWhiteSpace($sessionId)) { $sessionId = [string]$o.conversation_id }
        if ($null -ne $o.response) { $textParts.Add([string]$o.response) }
        if ($null -ne $o.usage) {
          $u = $o.usage
          if ($null -ne $u.input_tokens) { $inT = [int]$u.input_tokens }
          if ($null -ne $u.output_tokens) { $outT = [int]$u.output_tokens }
          if ($null -ne $u.thinking_tokens) { $rsnT = [int]$u.thinking_tokens }
          if ($null -ne $u.cache_read_tokens) { $cacheT = [int]$u.cache_read_tokens }
        }
        if ($null -ne $o.status -and [string]$o.status -ne "SUCCESS") { $errors.Add("AGY_STATUS: $($o.status)") }
      }
    } catch {}
  }

  if (-not $hasFinal) {
    $inT = $sIn; $outT = $sOut; $rsnT = $sRsn; $cacheT = $sCache
    if ($textParts.Count -eq 0 -and $deltas.Count -gt 0) { $textParts.Add(($deltas -join "")) }
    if ($TimedOut -and $lastIdx -ge 0) {
      $toolSuffix = if ($lastTool) { ":$lastTool" } else { "" }
      $errors.Add("LAST_STEP: #$lastIdx ($lastType$toolSuffix)")
    }
    if ($TimedOut -and -not [string]::IsNullOrWhiteSpace($sessionId)) {
      try {
        $tp = Join-Path $env:USERPROFILE ".gemini\antigravity-cli\brain\$sessionId\.system_generated\logs\transcript.jsonl"
        if (Test-Path -LiteralPath $tp) {
          foreach ($tl in (Get-Content -LiteralPath $tp -Tail 5 -Encoding UTF8)) {
            $to = $tl | ConvertFrom-Json
            if ($to.status -eq "ERROR" -or -not [string]::IsNullOrWhiteSpace([string]$to.error)) {
              $te = [string]$to.error
              if ($te.Length -gt 260) { $te = $te.Substring(0, 260) }
              $errors.Add("LAST_TRANSCRIPT_ERROR: $te")
            }
          }
        }
      } catch {}
    }
  }

  return [pscustomobject]@{
    SessionId       = $sessionId
    TextParts       = $textParts.ToArray()
    InputTokens     = $inT
    OutputTokens    = $outT
    ReasoningTokens = $rsnT
    CacheReadTokens = $cacheT
    Errors          = $errors.ToArray()
  }
}

function Invoke-WatchedProcess {
  param(
    [string]$FilePath,
    [string[]]$Arguments,
    [string]$WorkingDirectory,
    [int]$HardTimeoutSec = 300,
    [int]$IdleTimeoutSec = 90
  )
  $outLines = New-Object System.Collections.Generic.List[string]
  $errLines = New-Object System.Collections.Generic.List[string]
  $startTime = [DateTime]::UtcNow
  $lastActivity = $startTime
  $timedOut = $false
  $timeoutReason = ""
  $exitCode = 0
  $proc = $null
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = (ConvertTo-WinArgString -ArgsList $Arguments)
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $proc.StandardInput.Close()

    $outTask = $proc.StandardOutput.ReadLineAsync()
    $errTask = $proc.StandardError.ReadLineAsync()
    $outEof = $false; $errEof = $false

    while ($true) {
      if (-not $outEof -and $outTask.IsCompleted) {
        $line = $null
        try { if ($outTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) { $line = $outTask.Result } } catch {}
        if ($null -eq $line) { $outEof = $true }
        else { $outLines.Add($line); $lastActivity = [DateTime]::UtcNow; $outTask = $proc.StandardOutput.ReadLineAsync() }
        continue
      }
      if (-not $errEof -and $errTask.IsCompleted) {
        $line = $null
        try { if ($errTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) { $line = $errTask.Result } } catch {}
        if ($null -eq $line) { $errEof = $true }
        else { $errLines.Add($line); $errTask = $proc.StandardError.ReadLineAsync() }
        continue
      }
      if ($proc.HasExited -and $outEof -and $errEof) { break }
      $now = [DateTime]::UtcNow
      if (-not $proc.HasExited) {
        if ($IdleTimeoutSec -gt 0 -and ($now - $lastActivity).TotalSeconds -ge $IdleTimeoutSec) {
          $timedOut = $true; $timeoutReason = "IDLE_TIMEOUT"
        } elseif ($HardTimeoutSec -gt 0 -and ($now - $startTime).TotalSeconds -ge $HardTimeoutSec) {
          $timedOut = $true; $timeoutReason = "HARD_TIMEOUT"
        }
        if ($timedOut) {
          $prevEAP = $ErrorActionPreference; $ErrorActionPreference = "Continue"
          & taskkill.exe /T /F /PID $proc.Id 2>$null | Out-Null
          $ErrorActionPreference = $prevEAP
          [void]$proc.WaitForExit(3000)
          $exitCode = 124
          break
        }
      } elseif ($outEof -or $errEof) {
        if (($now - $startTime).TotalSeconds -ge ($HardTimeoutSec + 2)) { break }
      }
      Start-Sleep -Milliseconds 100
    }

    if (-not $timedOut) { $exitCode = $proc.ExitCode }
    $drainDeadline = [DateTime]::UtcNow.AddSeconds(2)
    while ((-not $outEof -or -not $errEof) -and [DateTime]::UtcNow -lt $drainDeadline) {
      if (-not $outEof -and $outTask.IsCompleted) {
        $l = $null; try { if ($outTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) { $l = $outTask.Result } } catch {}
        if ($null -eq $l) { $outEof = $true } else { $outLines.Add($l); $outTask = $proc.StandardOutput.ReadLineAsync() }
        continue
      }
      if (-not $errEof -and $errTask.IsCompleted) {
        $l = $null; try { if ($errTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion) { $l = $errTask.Result } } catch {}
        if ($null -eq $l) { $errEof = $true } else { $errLines.Add($l); $errTask = $proc.StandardError.ReadLineAsync() }
        continue
      }
      Start-Sleep -Milliseconds 25
    }
  } finally {
    if ($null -ne $proc) { $proc.Dispose() }
  }
  $endTime = [DateTime]::UtcNow
  $combined = New-Object System.Collections.Generic.List[string]
  foreach ($l in $outLines) { $combined.Add($l) }
  foreach ($l in $errLines) { $combined.Add($l) }
  return [pscustomobject]@{
    ExitCode      = $exitCode
    TimedOut      = $timedOut
    TimeoutReason = $timeoutReason
    ElapsedSec    = ($endTime - $startTime).TotalSeconds
    IdleSec       = ($endTime - $lastActivity).TotalSeconds
    RawOutput     = $combined.ToArray()
  }
}
