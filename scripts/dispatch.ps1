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
  [int]$IdleTimeoutSec = 0,
  [string]$OmoHome = (Join-Path $env:USERPROFILE ".omo-ds"),
  [string]$LedgerPath = (Join-Path $env:USERPROFILE ".gemini\config\skills\deepseek-worker\ledger.jsonl"),
  [string]$MagpieBaseUrl = "http://127.0.0.1:3425/v1",
  [string[]]$AddDirs = @(),
  [int]$MaxFileKB = 20,
  [int]$MaxReplyChars = 1200
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "guardrails.ps1")

if (-not [string]::IsNullOrWhiteSpace($Category)) {
  $categoryMap = @{
    quick = @{ preset = "deepseek"; variant = "low" }; backend = @{ preset = "kimi"; variant = "high" }
    longctx = @{ preset = "kimi"; variant = "medium" }; visual = @{ preset = "minimax"; variant = "medium" }
    "frontend-pro" = @{ preset = "kimi-pro"; variant = "high" }; audit = @{ preset = "glm"; variant = "high" }
    deep = @{ preset = "glm"; variant = "high" }; ultrabrain = @{ preset = "qwen"; variant = "max" }
  }
  $catCfg = $categoryMap[$Category.ToLower()]
  if (-not $PSBoundParameters.ContainsKey("Preset") -and -not $PSBoundParameters.ContainsKey("Model")) { $Preset = $catCfg.preset }
  if (-not $PSBoundParameters.ContainsKey("Variant")) { $Variant = $catCfg.variant }
}
if (-not [string]::IsNullOrWhiteSpace($Preset) -and -not $PSBoundParameters.ContainsKey("Model")) {
  $presetMap = @{
    deepseek = "magpie/group/deepseek-v4.1-flash-1214"; kimi = "magpie/auto/kimi-k3.2-flash"
    "kimi-pro" = "magpie/auto/kimi-k3.1-pro"; minimax = "magpie/auto/minimax-m4"
    glm = "magpie/auto/glm-5.4"; qwen = "magpie/group/qwen4-max"
  }
  $Model = $presetMap[$Preset.ToLower()]
}
if ($Model -match '(?i)minimax' -and $Variant -eq "max") {
  [Console]::Error.WriteLine("WARN: MiniMax-M4 capped from Variant 'max' to 'high' to avoid 128K reasoning flip-flop.")
  $Variant = "high"
}
if ([string]::IsNullOrWhiteSpace($Prompt) -and [string]::IsNullOrWhiteSpace($PromptFile)) {
  [Console]::Error.WriteLine("Either -Prompt or -PromptFile must be provided.")
  exit 2
}
if (-not [string]::IsNullOrWhiteSpace($PromptFile)) {
  if (-not (Test-Path -LiteralPath $PromptFile)) { [Console]::Error.WriteLine("PromptFile not found: $PromptFile"); exit 2 }
  $Prompt = [System.IO.File]::ReadAllText($PromptFile, [System.Text.Encoding]::UTF8)
}
if ([string]::IsNullOrWhiteSpace($Prompt)) { [Console]::Error.WriteLine("Prompt content is empty."); exit 2 }

# Forbidden DeepSeek Pro / GPT / OpenAI guard (Exit 4; kimi-k3.1-pro allowed)
if ($Model -match '(?i)(deepseek[-_/\.]*v?\d*\.?\d*[-_/\.]*pro|gpt|chatgpt|openai)') {
  [Console]::Error.WriteLine("BLOCKED (Exit 4): Model '$Model' is forbidden by DeepSeek Pro/GPT/OpenAI policy.")
  exit 4
}

# Exact Magpie /v1/models check (Exit 3, no silent fallback)
$requestedId = $Model
if ($requestedId.StartsWith("magpie/")) { $requestedId = $requestedId.Substring(7) }
$modelsUrl = $MagpieBaseUrl.TrimEnd("/") + "/models"
try {
  $modelsResp = Invoke-RestMethod -Uri $modelsUrl -TimeoutSec 10
  $availableIds = @()
  if ($null -ne $modelsResp.data) { $availableIds = @($modelsResp.data | ForEach-Object { [string]$_.id }) }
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

# Resolve execution engine (agy vs opencode) and binary (no silent auto-download)
$agyExe = $null
$candidateAgy = Join-Path $env:LOCALAPPDATA "Programs\antigravity-cli\agy.exe"
if (Test-Path -LiteralPath $candidateAgy) { $agyExe = $candidateAgy }
else { $agyCmd = Get-Command agy -ErrorAction SilentlyContinue; if ($null -ne $agyCmd) { $agyExe = $agyCmd.Source } }
$hasAgyExe = -not [string]::IsNullOrWhiteSpace($agyExe)
$hasAgyCfg = Test-Path -LiteralPath $AgySettingsPath
$hasAgy = $hasAgyExe -and $hasAgyCfg
if ($Engine -eq "auto") {
  if ($Mode -eq "omo" -or $Visible) { $effectiveEngine = "opencode" }
  elseif ($hasAgy) { $effectiveEngine = "agy" }
  else {
    $why = @(); if (-not $hasAgyExe) { $why += "未找到 agy.exe" }; if (-not $hasAgyCfg) { $why += "未找到配置文件 $AgySettingsPath" }
    [Console]::Error.WriteLine("[WARN] 默认 agy 不可用（$($why -join '；')），正在尝试回落到 opencode（未自动下载 CLI）。")
    $effectiveEngine = "opencode"
  }
} else { $effectiveEngine = $Engine }

$opencodeExe = $null
if ($effectiveEngine -eq "agy") {
  if (-not $hasAgy) {
    $why = @(); if (-not $hasAgyExe) { $why += "未找到 agy.exe" }; if (-not $hasAgyCfg) { $why += "未找到配置文件 $AgySettingsPath" }
    [Console]::Error.WriteLine("BLOCKED (Exit 2): agy 引擎不可用（$($why -join '；')）。未自动下载任何 CLI。")
    [Console]::Error.WriteLine("  1) 安装 Antigravity CLI（确保 agy.exe 在 %LOCALAPPDATA%\Programs\antigravity-cli\agy.exe 或 PATH 中）；")
    [Console]::Error.WriteLine("  2) 准备 $AgySettingsPath（可参考 examples/magpie-settings.example.json）；")
    [Console]::Error.WriteLine("  3) 或显式传 -Engine opencode（需先手动安装 OpenCode）。")
    exit 2
  }
} else {
  $candidateExe = Join-Path $env:APPDATA "npm\node_modules\opencode-ai\bin\opencode.exe"
  if (Test-Path -LiteralPath $candidateExe) { $opencodeExe = $candidateExe }
  else { $cmd = Get-Command opencode -ErrorAction SilentlyContinue; if ($null -ne $cmd) { $opencodeExe = $cmd.Source } }
  if ([string]::IsNullOrWhiteSpace($opencodeExe)) {
    [Console]::Error.WriteLine("BLOCKED (Exit 2): 未找到 opencode.exe（且未自动下载任何 CLI）。请选择以下任一方式手动准备：")
    [Console]::Error.WriteLine("  1) 首选（默认）：安装 Antigravity CLI (agy.exe) 并配置 $AgySettingsPath（参考 examples/magpie-settings.example.json）；")
    [Console]::Error.WriteLine("  2) 备选：手动运行 npm install -g opencode-ai 后重试。")
    exit 2
  }
}
if ([string]::IsNullOrWhiteSpace($Agent)) { if ($Mode -eq "omo") { $Agent = "sisyphus" } else { $Agent = "DeepSeek" } }

$beforeGit = $null
$isGitRepo = $false
if (-not $SkipScopeCheck) {
  $beforeGit = Get-GitStatusMap -RepoDir $Dir
  if ($null -ne $beforeGit) { $isGitRepo = $true }
}

# Isolate environment variables with restore in finally
$envNames = @("OMO_HOME", "OPENCODE_CONFIG_CONTENT", "GEMINI_API_KEY", "GOOGLE_GEMINI_BASE_URL")
$prevEnv = @{}
foreach ($n in $envNames) { $prevEnv[$n] = [Environment]::GetEnvironmentVariable($n, "Process") }
$exitCode = 0
$timedOut = $false
$timeoutReason = ""
$elapsedSec = 0.0
$effectiveTimeoutSec = if ($TimeoutSec -gt 0) { $TimeoutSec } elseif ($ReadOnly) { 300 } elseif ($Model -match '(?i)kimi-k3\.2') { 600 } else { 450 }
$effectiveIdleSec = if ($IdleTimeoutSec -gt 0) { $IdleTimeoutSec } elseif ($Model -match '(?i)kimi-k3\.2' -or $Variant -eq "max") { 180 } elseif ($Variant -eq "high") { 150 } else { 90 }
if ($IdleTimeoutSec -le 0 -and $effectiveIdleSec -gt $effectiveTimeoutSec) { $effectiveIdleSec = $effectiveTimeoutSec }
$rawOutput = @()

try {
  $exeToRun = $opencodeExe
  $execArgs = @()
  if ($effectiveEngine -eq "agy") {
    $agyModelKey = $Model
    try {
      $agyCfg = Get-Content -LiteralPath $AgySettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
      $customModelNames = @($agyCfg.customModelsConfig.customModels.PSObject.Properties.Name)
      if (-not [string]::IsNullOrWhiteSpace($Variant)) {
        $candKey = "${Model}:${Variant}"
        if ($customModelNames -contains $candKey) { $agyModelKey = $candKey }
        elseif ($Variant -eq "minimal" -and ($customModelNames -contains "${Model}:low")) { $agyModelKey = "${Model}:low" }
        elseif ($Variant -eq "max" -and ($customModelNames -contains "${Model}:high")) { $agyModelKey = "${Model}:high" }
      }
    } catch {}
    [Environment]::SetEnvironmentVariable("GEMINI_API_KEY", "magpie", "Process")
    [Environment]::SetEnvironmentVariable("GOOGLE_GEMINI_BASE_URL", ($MagpieBaseUrl -replace '/v1/?$', ''), "Process")
    $exeToRun = $agyExe
    $execArgs = @("--settings", $AgySettingsPath, "--model", $agyModelKey, "--output-format", "stream-json", "--print-timeout", "${effectiveTimeoutSec}s")
    if ($ReadOnly) { $execArgs += @("--mode", "plan") } else { $execArgs += @("--disable-slash-commands", "--mode", "auto", "--dangerously-skip-permissions") }
    if (-not [string]::IsNullOrWhiteSpace($Session)) { $execArgs += @("--conversation", $Session) }
    foreach ($addDir in $AddDirs) { if (-not [string]::IsNullOrWhiteSpace($addDir)) { $execArgs += @("--add-dir", $addDir) } }
    $execArgs += @("-p", $Prompt)
  } else {
    if ($AddDirs.Count -gt 0) { [Console]::Error.WriteLine("WARN: -AddDirs is only supported on agy engine; ignored on opencode.") }
    [Environment]::SetEnvironmentVariable("OMO_HOME", $OmoHome, "Process")
    $variantsMap = @{
      minimal = @{ reasoningEffort = "minimal" }; low = @{ reasoningEffort = "low" }
      medium = @{ reasoningEffort = "medium" }; high = @{ reasoningEffort = "high" }; max = @{ reasoningEffort = "high" }
    }
    $providerCfg = @{ magpie = @{ models = @{ $requestedId = @{ variants = $variantsMap } } } }
    if ($ReadOnly) {
      $perm = @{ edit = "deny"; write = "deny"; apply_patch = "deny" }
      $agentPermCfg = @{}; $agentPermCfg[$Agent] = @{ permission = $perm }
      $cfgObj = @{ model = $Model; provider = $providerCfg; permission = $perm; agent = $agentPermCfg }
    } else {
      $cfgObj = @{ model = $Model; provider = $providerCfg }
    }
    if (-not $EnableMcp) { $cfgObj["mcp"] = @{ magpie = @{ enabled = $false }; chrome = @{ enabled = $false } } }
    [Environment]::SetEnvironmentVariable("OPENCODE_CONFIG_CONTENT", ($cfgObj | ConvertTo-Json -Depth 8 -Compress), "Process")

    $runArgs = @("run")
    if ($Mode -eq "worker") { $runArgs += "--pure" }
    $runArgs += @("--format", "json", "--model", $Model, "--agent", $Agent, "--dir", $Dir)
    if (-not [string]::IsNullOrWhiteSpace($Variant)) { $runArgs += @("--variant", $Variant) }
    if (-not [string]::IsNullOrWhiteSpace($Session)) { $runArgs += @("--session", $Session) }
    if (-not $ReadOnly) { $runArgs += "--auto" }

    if ($Visible) {
      $portOpen = $false
      try {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $iar = $tcp.BeginConnect("127.0.0.1", 4097, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne(300, $false)) { $tcp.EndConnect($iar); $portOpen = $true }
        $tcp.Close()
      } catch { $portOpen = $false }
      if (-not $portOpen) {
        Start-Process -FilePath $opencodeExe -ArgumentList @("serve", "--port", "4097") -WorkingDirectory $Dir -WindowStyle Hidden | Out-Null
        for ($i = 0; $i -lt 30; $i++) {
          Start-Sleep -Milliseconds 300
          try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $iar = $tcp.BeginConnect("127.0.0.1", 4097, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(200, $false)) { $tcp.EndConnect($iar); $portOpen = $true; $tcp.Close(); break }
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

  # Execute selected engine with Idle + Hard dual watchdog
  $run = Invoke-WatchedProcess -FilePath $exeToRun -Arguments $execArgs -WorkingDirectory $Dir -HardTimeoutSec $effectiveTimeoutSec -IdleTimeoutSec $effectiveIdleSec
  $exitCode = $run.ExitCode
  $timedOut = $run.TimedOut
  $timeoutReason = $run.TimeoutReason
  $elapsedSec = $run.ElapsedSec
  $rawOutput = $run.RawOutput
} finally {
  foreach ($n in $envNames) { [Environment]::SetEnvironmentVariable($n, $prevEnv[$n], "Process") }
}

# Parse output by engine
$sessionId = $Session
$textParts = New-Object System.Collections.Generic.List[string]
$inputTokens = 0; $outputTokens = 0; $reasoningTokens = 0; $cacheReadTokens = 0
$totalCost = 0.0
$errors = New-Object System.Collections.Generic.List[string]
if ($timedOut) {
  if ($timeoutReason -eq "IDLE_TIMEOUT") { $errors.Add("IDLE_TIMEOUT: no stdout activity for ${effectiveIdleSec}s (elapsed $([math]::Round($elapsedSec,1))s; process tree killed)") }
  else { $errors.Add("HARD_TIMEOUT: exceeded ${effectiveTimeoutSec}s cap (process tree killed)") }
}

if ($effectiveEngine -eq "agy") {
  $parsed = ConvertFrom-AgyOutput -RawOutput $rawOutput -InitialSessionId $sessionId -TimedOut $timedOut
  $sessionId = $parsed.SessionId
  $inputTokens = $parsed.InputTokens; $outputTokens = $parsed.OutputTokens
  $reasoningTokens = $parsed.ReasoningTokens; $cacheReadTokens = $parsed.CacheReadTokens
  foreach ($tp in $parsed.TextParts) { $textParts.Add($tp) }
  foreach ($er in $parsed.Errors) { $errors.Add($er) }
} else {
  $lastOcEvent = ""
  foreach ($item in $rawOutput) {
    $trimmed = ([string]$item).Trim()
    if (-not ($trimmed.StartsWith("{") -and $trimmed.EndsWith("}"))) { continue }
    try {
      $evt = $trimmed | ConvertFrom-Json
      if ($null -ne $evt.type) { $lastOcEvent = [string]$evt.type }
      if ($null -ne $evt.sessionID -and [string]::IsNullOrWhiteSpace($sessionId)) { $sessionId = [string]$evt.sessionID }
      if ($evt.type -eq "text" -and $null -ne $evt.part -and $null -ne $evt.part.text) { $textParts.Add([string]$evt.part.text) }
      if ($evt.type -eq "step_finish" -and $null -ne $evt.part) {
        if ($null -ne $evt.part.cost) { $totalCost += [double]$evt.part.cost }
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
    } catch {}
  }
  if ($timedOut -and -not [string]::IsNullOrWhiteSpace($lastOcEvent)) { $errors.Add("LAST_EVENT: $lastOcEvent") }
}

$finalReply = ($textParts -join "")
$emptyResponse = $false
if (-not $timedOut -and $exitCode -eq 0 -and [string]::IsNullOrWhiteSpace($finalReply)) {
  $emptyResponse = $true
  $errors.Add("EMPTY_RESPONSE_WARNING: exitCode=0 but assistant returned empty text")
}

$audit = Invoke-PostRunAudit -RepoDir $Dir -BeforeGit $beforeGit -IsGitRepo $isGitRepo -ReadOnly ([bool]$ReadOnly) -SkipScopeCheck ([bool]$SkipScopeCheck) -WriteScopes $WriteScopes -MaxFileKB $MaxFileKB
$scopeCheck = $audit.ScopeCheck
foreach ($w in $audit.Warnings) { $errors.Add($w) }
if ($scopeCheck.StartsWith("READONLY_VIOLATION") -and $exitCode -eq 0) {
  $exitCode = 5
}

$ledgerEntry = [ordered]@{
  timestamp = (Get-Date).ToUniversalTime().ToString("o"); batchId = $BatchId; laneId = $LaneId; category = $Category
  mode = $Mode; agent = $Agent; engine = $effectiveEngine; model = $Model; variant = $Variant; readOnly = [bool]$ReadOnly
  dir = $Dir; sessionID = $sessionId; exitCode = $exitCode; timeout = $timedOut; timeoutReason = $timeoutReason
  timeoutSec = $effectiveTimeoutSec; idleTimeoutSec = $effectiveIdleSec; elapsedSec = [math]::Round($elapsedSec, 1)
  emptyResponse = $emptyResponse
  tokens = [ordered]@{ input = $inputTokens; output = $outputTokens; reasoning = $reasoningTokens; cache_read = $cacheReadTokens }
  cost = [math]::Round($totalCost, 6); scopeCheck = $scopeCheck
}
Write-DispatchLedger -LedgerPath $LedgerPath -Entry $ledgerEntry

$batchLaneSuffix = ""
if (-not [string]::IsNullOrWhiteSpace($BatchId)) { $batchLaneSuffix += " | Batch: $BatchId" }
if (-not [string]::IsNullOrWhiteSpace($LaneId)) { $batchLaneSuffix += " | Lane: $LaneId" }
if (-not [string]::IsNullOrWhiteSpace($Category)) { $batchLaneSuffix += " | Category: $Category" }
Write-Output "=== DEEPSEEK WORKER SUMMARY ==="
Write-Output "Engine: $effectiveEngine | Mode: $Mode | Agent: $Agent | Model: $Model | Variant: $Variant | ReadOnly: $([bool]$ReadOnly)$batchLaneSuffix"
Write-Output "SessionID: $sessionId"
$timeoutFlag = if ($timedOut) { " [$timeoutReason]" } else { "" }
Write-Output "ExitCode: $exitCode | ScopeCheck: $scopeCheck | Timeout: idle=${effectiveIdleSec}s/hard=${effectiveTimeoutSec}s$timeoutFlag"
Write-Output "Tokens: input=$inputTokens output=$outputTokens reasoning=$reasoningTokens cache_read=$cacheReadTokens | Cost: $([math]::Round($totalCost, 6))"
if ($errors.Count -gt 0) { Write-Output "Errors: $($errors -join '; ')" }
Write-Output "--- Reply ---"
if (-not [string]::IsNullOrWhiteSpace($finalReply)) {
  if ($MaxReplyChars -gt 0 -and $finalReply.Length -gt $MaxReplyChars) {
    Write-Output ($finalReply.Substring(0, $MaxReplyChars) + "`n... [REPLY_TRUNCATED: $($finalReply.Length) chars > $MaxReplyChars limit; inspect git diff or session]")
  } else { Write-Output $finalReply }
} else {
  $rawText = ($rawOutput | ForEach-Object { [string]$_ }) -join "`n"
  if ($rawText.Length -gt 800) { $rawText = $rawText.Substring(0, 800) + "..." }
  Write-Output $rawText
}

exit $exitCode
