param(
  [string]$Prompt = "",
  [string]$PromptFile = "",
  [string]$Dir = (Get-Location).Path,
  [ValidateSet("worker", "omo")][string]$Mode = "worker",
  [ValidateSet("auto", "agy", "opencode")][string]$Engine = "auto",
  [switch]$EnableMcp,
  [string]$AgySettingsPath = (Join-Path $env:USERPROFILE ".gemini\antigravity-cli\magpie-settings.json"),
  [string]$Agent = "",
  [ValidateSet("", "quick", "backend", "longctx", "visual", "frontend-pro", "audit", "deep", "ultrabrain")][string]$Category = "",
  [ValidateSet("", "deepseek", "kimi", "kimi-pro", "minimax", "glm", "qwen")][string]$Preset = "",
  [string]$Model = "magpie/group/deepseek-v4.1-flash-1214",
  [ValidateSet("", "minimal", "low", "medium", "high", "max")][string]$Variant = "",
  [string]$Session = "",
  [string[]]$WriteScopes = @(),
  [string]$BatchId = "",
  [string]$LaneId = "",
  [switch]$SkipScopeCheck,
  [switch]$ReadOnly,
  [switch]$Visible,
  [int]$TimeoutSec = 0,
  [string]$OmoHome = (Join-Path $env:USERPROFILE ".omo-ds"),
  [string]$LedgerPath = (Join-Path $env:USERPROFILE ".gemini\config\skills\deepseek-worker\ledger.jsonl"),
  [string]$MagpieBaseUrl = "http://127.0.0.1:3425/v1"
)

$ErrorActionPreference = "Stop"

# 0.0 Resolve -Category semantic alias to default -Preset / -Variant
if (-not [string]::IsNullOrWhiteSpace($Category)) {
  $categoryMap = @{
    quick          = @{ preset = "deepseek"; variant = "low" }
    backend        = @{ preset = "kimi";     variant = "high" }
    longctx        = @{ preset = "kimi";     variant = "medium" }
    visual         = @{ preset = "minimax";  variant = "medium" }
    "frontend-pro" = @{ preset = "kimi-pro"; variant = "high" }
    audit          = @{ preset = "glm";      variant = "high" }
    deep           = @{ preset = "glm";      variant = "high" }
    ultrabrain     = @{ preset = "qwen";     variant = "max" }
  }
  $catCfg = $categoryMap[$Category.ToLower()]
  if (-not $PSBoundParameters.ContainsKey("Preset") -and -not $PSBoundParameters.ContainsKey("Model")) {
    $Preset = $catCfg.preset
  }
  if (-not $PSBoundParameters.ContainsKey("Variant")) {
    $Variant = $catCfg.variant
  }
}

# 0a. Resolve -Preset alias to -Model (unless -Model was explicitly provided)
if (-not [string]::IsNullOrWhiteSpace($Preset) -and -not $PSBoundParameters.ContainsKey("Model")) {
  $presetMap = @{
    deepseek   = "magpie/group/deepseek-v4.1-flash-1214"
    kimi       = "magpie/auto/kimi-k3.2-flash"
    "kimi-pro" = "magpie/auto/kimi-k3.1-pro"
    minimax    = "magpie/auto/minimax-m4"
    glm        = "magpie/auto/glm-5.4"
    qwen       = "magpie/group/qwen4-max"
  }
  $Model = $presetMap[$Preset.ToLower()]
}

# 0b. MiniMax-M4 max -> high auto-cap (avoid 128K reasoning flip-flop)
if ($Model -match '(?i)minimax' -and $Variant -eq "max") {
  [Console]::Error.WriteLine("WARN: MiniMax-M4 capped from Variant 'max' to 'high' to avoid 128K reasoning flip-flop.")
  $Variant = "high"
}

# 0. Resolve prompt input
if ([string]::IsNullOrWhiteSpace($Prompt) -and [string]::IsNullOrWhiteSpace($PromptFile)) {
  [Console]::Error.WriteLine("Either -Prompt or -PromptFile must be provided.")
  exit 2
}
if (-not [string]::IsNullOrWhiteSpace($PromptFile)) {
  if (-not (Test-Path -LiteralPath $PromptFile)) {
    [Console]::Error.WriteLine("PromptFile not found: $PromptFile")
    exit 2
  }
  $Prompt = [System.IO.File]::ReadAllText($PromptFile, [System.Text.Encoding]::UTF8)
}
if ([string]::IsNullOrWhiteSpace($Prompt)) {
  [Console]::Error.WriteLine("Prompt content is empty.")
  exit 2
}

# 1. Forbidden DeepSeek Pro / GPT / OpenAI hard guard (Exit 4; allows local kimi-k3.1-pro)
if ($Model -match '(?i)(deepseek[-_/\.]*v?\d*\.?\d*[-_/\.]*pro|gpt|chatgpt|openai)') {
  [Console]::Error.WriteLine("BLOCKED (Exit 4): Model '$Model' is forbidden by DeepSeek Pro/GPT/OpenAI policy.")
  exit 4
}

# 2. Exact Magpie /v1/models check (Exit 3, no silent fallback)
$requestedId = $Model
if ($requestedId.StartsWith("magpie/")) {
  $requestedId = $requestedId.Substring(7)
}
$modelsUrl = $MagpieBaseUrl.TrimEnd("/") + "/models"
try {
  $modelsResp = Invoke-RestMethod -Uri $modelsUrl -TimeoutSec 10
  $availableIds = @()
  if ($null -ne $modelsResp.data) {
    $availableIds = @($modelsResp.data | ForEach-Object { [string]$_.id })
  }
} catch {
  [Console]::Error.WriteLine("BLOCKED (Exit 3): Failed to reach Magpie gateway at $modelsUrl : $($_.Exception.Message)")
  exit 3
}

if ($availableIds -notcontains $requestedId) {
  [Console]::Error.WriteLine("BLOCKED (Exit 3): Model '$requestedId' (from '$Model') is not listed by $modelsUrl. No silent fallback.")
  Write-Output "Available models ($($availableIds.Count)):"
  $availableIds | ForEach-Object { Write-Output "  - $_" }
  exit 3
}

# 3. Resolve execution engine (agy vs opencode) and binary
$agyExe = $null
$candidateAgy = Join-Path $env:LOCALAPPDATA "Programs\antigravity-cli\agy.exe"
if (Test-Path -LiteralPath $candidateAgy) {
  $agyExe = $candidateAgy
} else {
  $agyCmd = Get-Command agy -ErrorAction SilentlyContinue
  if ($null -ne $agyCmd) {
    $agyExe = $agyCmd.Source
  }
}

$hasAgy = (-not [string]::IsNullOrWhiteSpace($agyExe)) -and (Test-Path -LiteralPath $AgySettingsPath)
if ($Engine -eq "auto") {
  if ($Mode -eq "omo" -or $Visible) {
    $effectiveEngine = "opencode"
  } elseif ($hasAgy) {
    $effectiveEngine = "agy"
  } else {
    $effectiveEngine = "opencode"
  }
} else {
  $effectiveEngine = $Engine
}

$opencodeExe = $null
if ($effectiveEngine -eq "agy") {
  if (-not $hasAgy) {
    [Console]::Error.WriteLine("agy.exe or AgySettingsPath not found: $AgySettingsPath")
    exit 2
  }
} else {
  $candidateExe = Join-Path $env:APPDATA "npm\node_modules\opencode-ai\bin\opencode.exe"
  if (Test-Path -LiteralPath $candidateExe) {
    $opencodeExe = $candidateExe
  } else {
    $cmd = Get-Command opencode -ErrorAction SilentlyContinue
    if ($null -ne $cmd) {
      $opencodeExe = $cmd.Source
    }
  }
  if ([string]::IsNullOrWhiteSpace($opencodeExe)) {
    [Console]::Error.WriteLine("opencode.exe not found in APPDATA or PATH.")
    exit 2
  }
}

# Default agent by mode
if ([string]::IsNullOrWhiteSpace($Agent)) {
  if ($Mode -eq "omo") {
    $Agent = "sisyphus"
  } else {
    $Agent = "DeepSeek"
  }
}

# Helper: git status snapshot
function Get-GitStatusMap {
  param([string]$RepoDir)
  $map = @{}
  try {
    $lines = & git -C $RepoDir status --porcelain 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    foreach ($line in $lines) {
      if ([string]::IsNullOrWhiteSpace($line) -or $line.Length -lt 4) { continue }
      $status = $line.Substring(0, 2)
      $pathPart = $line.Substring(3).Trim().Trim('"')
      if ($pathPart -match ' -> ') {
        $pathPart = ($pathPart -split ' -> ')[-1].Trim('"')
      }
      $norm = $pathPart -replace '\\', '/'
      $map[$norm] = $status
    }
    return $map
  } catch {
    return $null
  }
}

# Helper: Windows CreateProcess argument quoting (PS 5.1 / .NET 4.x compatible)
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

$beforeGit = $null
$isGitRepo = $false
if (-not $SkipScopeCheck -and $WriteScopes.Count -gt 0) {
  $beforeGit = Get-GitStatusMap -RepoDir $Dir
  if ($null -ne $beforeGit) {
    $isGitRepo = $true
  }
}

# 4. Isolate environment variables with restore in finally
$prevOmoHome = [Environment]::GetEnvironmentVariable("OMO_HOME", "Process")
$prevConfigContent = [Environment]::GetEnvironmentVariable("OPENCODE_CONFIG_CONTENT", "Process")
$prevGeminiApiKey = [Environment]::GetEnvironmentVariable("GEMINI_API_KEY", "Process")
$prevGeminiBaseUrl = [Environment]::GetEnvironmentVariable("GOOGLE_GEMINI_BASE_URL", "Process")
$exitCode = 0
$timedOut = $false
$effectiveTimeoutSec = if ($TimeoutSec -gt 0) {
  $TimeoutSec
} elseif ($ReadOnly) {
  120
} elseif ($Model -match '(?i)kimi-k3\.2') {
  600
} else {
  300
}
$rawOutput = @()

try {
  $exeToRun = $opencodeExe
  $execArgs = @()

  if ($effectiveEngine -eq "agy") {
    # Resolve exact customModels key in magpie-settings.json
    $agyModelKey = $Model
    try {
      $agyCfg = Get-Content -LiteralPath $AgySettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
      $customModelNames = @($agyCfg.customModelsConfig.customModels.PSObject.Properties.Name)
      if (-not [string]::IsNullOrWhiteSpace($Variant)) {
        $candKey = "${Model}:${Variant}"
        if ($customModelNames -contains $candKey) {
          $agyModelKey = $candKey
        } elseif ($Variant -eq "minimal" -and ($customModelNames -contains "${Model}:low")) {
          $agyModelKey = "${Model}:low"
        } elseif ($Variant -eq "max" -and ($customModelNames -contains "${Model}:high")) {
          $agyModelKey = "${Model}:high"
        }
      }
    } catch {
      # Keep bare $Model fallback if settings JSON cannot be inspected
    }

    [Environment]::SetEnvironmentVariable("GEMINI_API_KEY", "magpie", "Process")
    [Environment]::SetEnvironmentVariable("GOOGLE_GEMINI_BASE_URL", ($MagpieBaseUrl -replace '/v1/?$', ''), "Process")

    $exeToRun = $agyExe
    $execArgs = @("--settings", $AgySettingsPath, "--model", $agyModelKey, "--disable-slash-commands", "--output-format", "json", "--print-timeout", "${effectiveTimeoutSec}s")
    if ($ReadOnly) {
      $execArgs += @("--mode", "plan")
    } else {
      $execArgs += @("--mode", "auto", "--dangerously-skip-permissions")
    }
    if (-not [string]::IsNullOrWhiteSpace($Session)) {
      $execArgs += @("--conversation", $Session)
    }
    $execArgs += @("-p", $Prompt)
  } else {
    [Environment]::SetEnvironmentVariable("OMO_HOME", $OmoHome, "Process")

    $variantsMap = @{
      minimal = @{ reasoningEffort = "minimal" }
      low     = @{ reasoningEffort = "low" }
      medium  = @{ reasoningEffort = "medium" }
      high    = @{ reasoningEffort = "high" }
      max     = @{ reasoningEffort = "high" }
    }
    $providerCfg = @{
      magpie = @{
        models = @{
          $requestedId = @{
            variants = $variantsMap
          }
        }
      }
    }

    if ($ReadOnly) {
      $agentPermCfg = @{}
      $agentPermCfg[$Agent] = @{
        permission = @{
          edit = "deny"
          write = "deny"
          apply_patch = "deny"
        }
      }
      $cfgObj = @{
        model = $Model
        provider = $providerCfg
        permission = @{
          edit = "deny"
          write = "deny"
          apply_patch = "deny"
        }
        agent = $agentPermCfg
      }
    } else {
      $cfgObj = @{
        model = $Model
        provider = $providerCfg
      }
    }
    if (-not $EnableMcp) {
      $cfgObj["mcp"] = @{
        magpie = @{ enabled = $false }
        chrome = @{ enabled = $false }
      }
    }
    $cfgJson = $cfgObj | ConvertTo-Json -Depth 8 -Compress
    [Environment]::SetEnvironmentVariable("OPENCODE_CONFIG_CONTENT", $cfgJson, "Process")

    # Build run arguments (--pure skips oh-my-openagent for lightweight worker runs)
    $runArgs = @("run")
    if ($Mode -eq "worker") {
      $runArgs += "--pure"
    }
    $runArgs += @("--format", "json", "--model", $Model, "--agent", $Agent, "--dir", $Dir)
    if (-not [string]::IsNullOrWhiteSpace($Variant)) {
      $runArgs += @("--variant", $Variant)
    }
    if (-not [string]::IsNullOrWhiteSpace($Session)) {
      $runArgs += @("--session", $Session)
    }
    if (-not $ReadOnly) {
      $runArgs += "--auto"
    }

    # 5. Visible mode via port 4097
    if ($Visible) {
      $portOpen = $false
      try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $iar = $tcp.BeginConnect("127.0.0.1", 4097, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne(300, $false)) {
          $tcp.EndConnect($iar)
          $portOpen = $true
        }
        $tcp.Close()
      } catch {
        $portOpen = $false
      }

      if (-not $portOpen) {
        Start-Process -FilePath $opencodeExe -ArgumentList @("serve", "--port", "4097") -WorkingDirectory $Dir -WindowStyle Hidden | Out-Null
        for ($i = 0; $i -lt 30; $i++) {
          Start-Sleep -Milliseconds 300
          try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $iar = $tcp.BeginConnect("127.0.0.1", 4097, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(200, $false)) {
              $tcp.EndConnect($iar)
              $portOpen = $true
              $tcp.Close()
              break
            }
            $tcp.Close()
          } catch {}
        }
      }

      $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
      if ($null -ne $wt) {
        Start-Process -FilePath $wt.Source -ArgumentList @("new-tab", "--title", "OpenCode-DS", $opencodeExe, "attach", "http://127.0.0.1:4097") | Out-Null
      } else {
        Start-Process -FilePath $opencodeExe -ArgumentList @("attach", "http://127.0.0.1:4097") | Out-Null
      }

      $runArgs += @("--attach", "http://127.0.0.1:4097")
    }

    $runArgs += $Prompt
    $execArgs = $runArgs
  }

  # Execute selected engine via System.Diagnostics.Process with hard timeout watchdog
  $proc = $null
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exeToRun
    $psi.Arguments = (ConvertTo-WinArgString -ArgsList $execArgs)
    $psi.WorkingDirectory = $Dir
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
    # Close stdin immediately so CLI does not block waiting for EOF
    $proc.StandardInput.Close()

    # Begin async reads before waiting to avoid pipe buffer deadlocks
    $stdoutTask = $proc.StandardOutput.ReadToEndAsync()
    $stderrTask = $proc.StandardError.ReadToEndAsync()

    $exited = $proc.WaitForExit($effectiveTimeoutSec * 1000)
    if (-not $exited) {
      $timedOut = $true
      $prevEAP = $ErrorActionPreference
      $ErrorActionPreference = "Continue"
      & taskkill.exe /T /F /PID $proc.Id 2>$null | Out-Null
      $ErrorActionPreference = $prevEAP
      [void]$proc.WaitForExit(3000)
      $exitCode = 124
    } else {
      $timedOut = $false
      $exitCode = $proc.ExitCode
    }

    try { [void]$stdoutTask.Wait(2000) } catch {}
    try { [void]$stderrTask.Wait(2000) } catch {}

    $combined = New-Object System.Collections.Generic.List[string]
    if ($stdoutTask.IsCompleted -and $stdoutTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion -and -not [string]::IsNullOrEmpty($stdoutTask.Result)) {
      foreach ($l in ($stdoutTask.Result -split '\r?\n')) { $combined.Add($l) }
    }
    if ($stderrTask.IsCompleted -and $stderrTask.Status -eq [System.Threading.Tasks.TaskStatus]::RanToCompletion -and -not [string]::IsNullOrEmpty($stderrTask.Result)) {
      foreach ($l in ($stderrTask.Result -split '\r?\n')) { $combined.Add($l) }
    }
    $rawOutput = $combined.ToArray()
  } finally {
    if ($null -ne $proc) {
      $proc.Dispose()
    }
  }
} finally {
  [Environment]::SetEnvironmentVariable("OMO_HOME", $prevOmoHome, "Process")
  [Environment]::SetEnvironmentVariable("OPENCODE_CONFIG_CONTENT", $prevConfigContent, "Process")
  [Environment]::SetEnvironmentVariable("GEMINI_API_KEY", $prevGeminiApiKey, "Process")
  [Environment]::SetEnvironmentVariable("GOOGLE_GEMINI_BASE_URL", $prevGeminiBaseUrl, "Process")
}

# 6. Parse output by engine
$sessionId = $Session
$textParts = New-Object System.Collections.Generic.List[string]
$inputTokens = 0
$outputTokens = 0
$reasoningTokens = 0
$cacheReadTokens = 0
$totalCost = 0.0
$errors = New-Object System.Collections.Generic.List[string]
if ($timedOut) {
  $errors.Add("TIMEOUT after ${effectiveTimeoutSec}s (process tree killed)")
}

if ($effectiveEngine -eq "agy") {
  $agyParsed = $false
  foreach ($item in $rawOutput) {
    $line = [string]$item
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $trimmed = $line.Trim()
    if (-not ($trimmed.StartsWith("{") -and $trimmed.EndsWith("}"))) { continue }
    try {
      $agyObj = $trimmed | ConvertFrom-Json
      if ($null -ne $agyObj.conversation_id -or $null -ne $agyObj.response -or $null -ne $agyObj.usage) {
        $agyParsed = $true
        if ($null -ne $agyObj.conversation_id -and [string]::IsNullOrWhiteSpace($sessionId)) {
          $sessionId = [string]$agyObj.conversation_id
        }
        if ($null -ne $agyObj.response) {
          $textParts.Add([string]$agyObj.response)
        }
        if ($null -ne $agyObj.usage) {
          $u = $agyObj.usage
          if ($null -ne $u.input_tokens) { $inputTokens = [int]$u.input_tokens }
          if ($null -ne $u.output_tokens) { $outputTokens = [int]$u.output_tokens }
          if ($null -ne $u.thinking_tokens) { $reasoningTokens = [int]$u.thinking_tokens }
          if ($null -ne $u.cache_read_tokens) { $cacheReadTokens = [int]$u.cache_read_tokens }
        }
        if ($null -ne $agyObj.status -and [string]$agyObj.status -ne "SUCCESS") {
          $errors.Add("AGY_STATUS: $($agyObj.status)")
        }
        break
      }
    } catch {}
  }
} else {
  foreach ($item in $rawOutput) {
    $line = [string]$item
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $trimmed = $line.Trim()
    if (-not ($trimmed.StartsWith("{") -and $trimmed.EndsWith("}"))) {
      continue
    }
    try {
      $evt = $trimmed | ConvertFrom-Json
      if ($null -ne $evt.sessionID -and [string]::IsNullOrWhiteSpace($sessionId)) {
        $sessionId = [string]$evt.sessionID
      }
      if ($evt.type -eq "text" -and $null -ne $evt.part -and $null -ne $evt.part.text) {
        $textParts.Add([string]$evt.part.text)
      }
      if ($evt.type -eq "step_finish" -and $null -ne $evt.part) {
        if ($null -ne $evt.part.cost) {
          $totalCost += [double]$evt.part.cost
        }
        if ($null -ne $evt.part.tokens) {
          $tk = $evt.part.tokens
          if ($null -ne $tk.input) { $inputTokens += [int]$tk.input }
          if ($null -ne $tk.output) { $outputTokens += [int]$tk.output }
          if ($null -ne $tk.reasoning) { $reasoningTokens += [int]$tk.reasoning }
          if ($null -ne $tk.cache -and $null -ne $tk.cache.read) { $cacheReadTokens += [int]$tk.cache.read }
        }
      }
      if ($evt.type -eq "error") {
        $errMsg = if ($null -ne $evt.error) { ($evt.error | ConvertTo-Json -Compress) } else { $trimmed }
        $errors.Add($errMsg)
      }
    } catch {
      # Ignore non-JSON lines
    }
  }
}

$finalReply = ($textParts -join "")

# 6b. Empty response detector (guard against silent exitCode=0假完成)
$emptyResponse = $false
if (-not $timedOut -and $exitCode -eq 0 -and [string]::IsNullOrWhiteSpace($finalReply)) {
  $emptyResponse = $true
  $errors.Add("EMPTY_RESPONSE_WARNING: exitCode=0 but assistant returned empty text")
}

# 7. WriteScopes check
$scopeCheck = "SKIPPED"
$outOfScope = @()
if (-not $SkipScopeCheck -and $WriteScopes.Count -gt 0 -and $isGitRepo) {
  $afterGit = Get-GitStatusMap -RepoDir $Dir
  if ($null -ne $afterGit) {
    $changed = @()
    foreach ($k in $afterGit.Keys) {
      if ($k.StartsWith(".omo/") -or $k.StartsWith(".omo-ds/")) { continue }
      if (-not $beforeGit.ContainsKey($k) -or $beforeGit[$k] -ne $afterGit[$k]) {
        $changed += $k
      }
    }
    $normScopes = @($WriteScopes | ForEach-Object { (($_ -replace '\\', '/') -replace '^\./', '') })
    foreach ($f in $changed) {
      $fNorm = $f -replace '^\./', ''
      $allowed = $false
      foreach ($s in $normScopes) {
        $sClean = $s.TrimEnd("/")
        if ($fNorm -eq $sClean -or $fNorm.StartsWith($sClean + "/")) {
          $allowed = $true
          break
        }
      }
      if (-not $allowed) {
        $outOfScope += $f
      }
    }
    if ($outOfScope.Count -gt 0) {
      $scopeCheck = "OUT_OF_SCOPE (" + ($outOfScope -join ", ") + ")"
    } else {
      $scopeCheck = "PASS"
    }
    # 7b. Scan changed files (<512 KB) for fake truncation placeholder comments
    $truncPattern = '系统截断|其余代码省略|rest of (the )?code omitted|truncated by system'
    foreach ($f in $changed) {
      $fullPath = Join-Path $Dir ($f -replace '/', '\')
      if (Test-Path -LiteralPath $fullPath -PathType Leaf) {
        try {
          $item = Get-Item -LiteralPath $fullPath -ErrorAction Stop
          if ($item.Length -le 524288) {
            $content = [System.IO.File]::ReadAllText($fullPath, [System.Text.Encoding]::UTF8)
            if ($content -match $truncPattern) {
              $errors.Add("TRUNCATION_COMMENT_WARNING ($f)")
            }
          }
        } catch {}
      }
    }
  }
}

# 8. Append ledger.jsonl
$ledgerDir = Split-Path -Parent $LedgerPath
if (-not (Test-Path -LiteralPath $ledgerDir)) {
  New-Item -ItemType Directory -Force -Path $ledgerDir | Out-Null
}
$ledgerEntry = [ordered]@{
  timestamp = (Get-Date).ToUniversalTime().ToString("o")
  batchId = $BatchId
  laneId = $LaneId
  category = $Category
  mode = $Mode
  agent = $Agent
  engine = $effectiveEngine
  model = $Model
  variant = $Variant
  readOnly = [bool]$ReadOnly
  dir = $Dir
  sessionID = $sessionId
  exitCode = $exitCode
  timeout = $timedOut
  timeoutSec = $effectiveTimeoutSec
  emptyResponse = $emptyResponse
  tokens = [ordered]@{
    input = $inputTokens
    output = $outputTokens
    reasoning = $reasoningTokens
    cache_read = $cacheReadTokens
  }
  cost = [math]::Round($totalCost, 6)
  scopeCheck = $scopeCheck
}
$ledgerLine = ($ledgerEntry | ConvertTo-Json -Depth 4 -Compress)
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
  $ledgerWritten = $false
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    try {
      [System.IO.File]::AppendAllText($LedgerPath, $ledgerLine + [Environment]::NewLine, [System.Text.Encoding]::UTF8)
      $ledgerWritten = $true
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
  if ($mutexAcquired) {
    $ledgerMutex.ReleaseMutex()
  }
  $ledgerMutex.Dispose()
}

# 9. Concise structured summary
$batchLaneSuffix = ""
if (-not [string]::IsNullOrWhiteSpace($BatchId)) { $batchLaneSuffix += " | Batch: $BatchId" }
if (-not [string]::IsNullOrWhiteSpace($LaneId)) { $batchLaneSuffix += " | Lane: $LaneId" }
if (-not [string]::IsNullOrWhiteSpace($Category)) { $batchLaneSuffix += " | Category: $Category" }
Write-Output "=== DEEPSEEK WORKER SUMMARY ==="
Write-Output "Engine: $effectiveEngine | Mode: $Mode | Agent: $Agent | Model: $Model | Variant: $Variant | ReadOnly: $([bool]$ReadOnly)$batchLaneSuffix"
Write-Output "SessionID: $sessionId"
$timeoutFlag = if ($timedOut) { " [TIMED_OUT]" } else { "" }
Write-Output "ExitCode: $exitCode | ScopeCheck: $scopeCheck | Timeout: ${effectiveTimeoutSec}s$timeoutFlag"
Write-Output "Tokens: input=$inputTokens output=$outputTokens reasoning=$reasoningTokens cache_read=$cacheReadTokens | Cost: $([math]::Round($totalCost, 6))"
if ($errors.Count -gt 0) {
  Write-Output "Errors: $($errors -join '; ')"
}
Write-Output "--- Reply ---"
if (-not [string]::IsNullOrWhiteSpace($finalReply)) {
  Write-Output $finalReply
} else {
  $rawText = ($rawOutput | ForEach-Object { [string]$_ }) -join "`n"
  if ($rawText.Length -gt 800) { $rawText = $rawText.Substring(0, 800) + "..." }
  Write-Output $rawText
}

exit $exitCode
