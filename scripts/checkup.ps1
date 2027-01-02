param(
  [int]$Days = 30,
  [string]$ConfigRoot = (Join-Path $env:USERPROFILE ".gemini\config"),
  [string]$AgentsSkillsRoot = (Join-Path $env:USERPROFILE ".agents\skills"),
  [string]$BrainRoot = (Join-Path $env:USERPROFILE ".gemini\antigravity\brain"),
  [string]$LedgerPath = (Join-Path $env:USERPROFILE ".gemini\config\skills\deepseek-worker\ledger.jsonl"),
  [switch]$Json
)

$ErrorActionPreference = "SilentlyContinue"
$cutoff = (Get-Date).AddDays(-$Days)
$skills = New-Object System.Collections.Generic.List[object]
$nameMap = @{}
$mcpServers = @{}
$addSkill = {
  param($name, $source, $kind, $mdPath)
  $exists = Test-Path -LiteralPath $mdPath -PathType Leaf
  $bytes = if ($exists) { (Get-Item -LiteralPath $mdPath).Length } else { 0 }
  $skills.Add([pscustomobject]@{ Name=$name; Source=$source; Kind=$kind; Exists=$exists; Bytes=$bytes; McpIssue="" })
  if (-not $nameMap.ContainsKey($name)) { $nameMap[$name] = @() }
  $nameMap[$name] += $source
}

# 1. Inventory installed skills and plugins (skipping disabled plugins via GetAllPlugins when reachable)
$disabledPlugins = @{}
$skippedDisabled = 0
$pluginSource = "disk-only"
try {
  $addr = if ($env:ANTIGRAVITY_LS_ADDRESS) { $env:ANTIGRAVITY_LS_ADDRESS } else { "localhost:5387" }
  $headers = @{}
  if ($env:ANTIGRAVITY_CSRF_TOKEN) { $headers["x-codeium-csrf-token"] = $env:ANTIGRAVITY_CSRF_TOKEN }
  $lsResp = Invoke-RestMethod -Method Post -Uri "http://$addr/exa.language_server_pb.LanguageServerService/GetAllPlugins" -ContentType "application/json" -Headers $headers -Body "{}" -TimeoutSec 3
  foreach ($lp in @($lsResp.plugins)) {
    if ($null -ne $lp -and [bool]$lp.disabled -and $lp.path) {
      $pDir = ($lp.path.TrimEnd('/', '\') -split '[/\\]')[-1]
      if (-not [string]::IsNullOrWhiteSpace($pDir)) { $disabledPlugins[$pDir] = $true }
    }
  }
  $pluginSource = "GetAllPlugins"
} catch {}

foreach ($base in @((Join-Path $ConfigRoot "skills"), $AgentsSkillsRoot)) {
  foreach ($d in (Get-ChildItem -Path $base -Directory)) {
    & $addSkill $d.Name $d.FullName "skill" (Join-Path $d.FullName "SKILL.md")
  }
}
foreach ($p in (Get-ChildItem -Path (Join-Path $ConfigRoot "plugins") -Directory)) {
  if ($disabledPlugins.ContainsKey($p.Name)) { $skippedDisabled++; continue }
  $mcpFile = Join-Path $p.FullName "mcp_config.json"
  $mcpIssue = ""
  if (Test-Path -LiteralPath $mcpFile -PathType Leaf) {
    try {
      $mcpCfg = Get-Content -LiteralPath $mcpFile -Raw -Encoding UTF8 | ConvertFrom-Json
      foreach ($prop in $mcpCfg.mcpServers.PSObject.Properties) {
        $mcpServers[$prop.Name] = $true
        $cands = @([string]$prop.Value.command) + @($prop.Value.args)
        foreach ($c in $cands) {
          if ([string]::IsNullOrWhiteSpace($c)) { continue }
          if (($c -match '^[A-Za-z]:[\\/]' -or $c.StartsWith('\') -or $c.StartsWith('/')) -and -not (Test-Path -LiteralPath $c)) {
            $mcpIssue = "MCP_MISSING_LOCAL_PATH ($c)"
          }
        }
      }
    } catch { $mcpIssue = "MCP_CONFIG_PARSE_ERROR" }
  }
  $pSkillDirs = @(Get-ChildItem -Path (Join-Path $p.FullName "skills") -Directory)
  foreach ($sd in $pSkillDirs) {
    $label = "plugin:$($p.Name)/$($sd.Name)"
    & $addSkill $sd.Name $label "plugin-skill" (Join-Path $sd.FullName "SKILL.md")
    $skills[$skills.Count - 1].McpIssue = $mcpIssue
  }
  if ($mcpIssue -and $pSkillDirs.Count -eq 0) {
    $skills.Add([pscustomobject]@{ Name=$p.Name; Source="plugin:$($p.Name)"; Kind="plugin"; Exists=$true; Bytes=0; McpIssue=$mcpIssue })
  }
}

# 2. Scan recent transcripts for skill and MCP server hits
$hits = @{}; $lastHit = @{}
foreach ($k in $nameMap.Keys) { $hits["s|$k"] = 0; $lastHit["s|$k"] = $null }
foreach ($k in $mcpServers.Keys) { $hits["m|$k"] = 0; $lastHit["m|$k"] = $null }
$transcriptPattern = Join-Path $BrainRoot "*\.system_generated\logs\transcript.jsonl"
$transcripts = @(Get-ChildItem -Path $transcriptPattern -File | Where-Object { $_.LastWriteTime -ge $cutoff })
foreach ($t in $transcripts) {
  $text = [System.IO.File]::ReadAllText($t.FullName)
  foreach ($k in $nameMap.Keys) {
    $c = [regex]::Matches($text, ([regex]::Escape($k) + '[/\\]+SKILL\.md')).Count
    if ($c -gt 0) {
      $hits["s|$k"] += $c
      if ($null -eq $lastHit["s|$k"] -or $t.LastWriteTime -gt $lastHit["s|$k"]) { $lastHit["s|$k"] = $t.LastWriteTime }
    }
  }
  foreach ($k in $mcpServers.Keys) {
    $pat = '(mcp_' + [regex]::Escape($k) + '_|"ServerName"\s*:\s*"' + [regex]::Escape($k) + '")'
    $c = [regex]::Matches($text, $pat).Count
    if ($c -gt 0) {
      $hits["m|$k"] += $c
      if ($null -eq $lastHit["m|$k"] -or $t.LastWriteTime -gt $lastHit["m|$k"]) { $lastHit["m|$k"] = $t.LastWriteTime }
    }
  }
}

$flagged = New-Object System.Collections.Generic.List[object]
$normalCount = 0
$df = "yyyy" + "-" + "MM" + "-" + "dd"
foreach ($s in $skills) {
  $reasons = @()
  if (-not $s.Exists) { $reasons += "缺失 SKILL.md" }
  elseif ($s.Bytes -gt 8192) { $reasons += "SKILL.md 超过 8192 字节 ($($s.Bytes)B)" }
  if ($nameMap[$s.Name].Count -gt 1) { $reasons += "同名重复 Skill (" + ($nameMap[$s.Name] -join ", ") + ")" }
  if ($s.McpIssue) { $reasons += $s.McpIssue }
  $sk = "s|$($s.Name)"
  $hCount = [int]$hits[$sk]
  if ($s.Exists -and $hCount -eq 0) { $reasons += "0 命中常驻项" }
  if ($reasons.Count -gt 0) {
    $lh = if ($null -ne $lastHit[$sk]) { $lastHit[$sk].ToString($df) } else { "-" }
    $tk = if ($s.Exists) { [math]::Ceiling($s.Bytes / 4.0) } else { 0 }
    $flagged.Add([pscustomobject]@{
      Type=$s.Kind; Name=$s.Name; Source=$s.Source; Reason=($reasons -join "; ")
      Bytes=$s.Bytes; Tokens=$tk; Hits=$hCount; LastHit=$lh
    })
  } else { $normalCount++ }
}
foreach ($k in $mcpServers.Keys) {
  if ([int]$hits["m|$k"] -eq 0) {
    $flagged.Add([pscustomobject]@{
      Type="mcp-server"; Name=$k; Source="mcp_config.json"; Reason="MCP server 0 命中"
      Bytes=0; Tokens=0; Hits=0; LastHit="-"
    })
  }
}

# 3. Ledger stats for last $Days days
$ledgerStats = [ordered]@{
  TotalCalls=0; ByModel=@{}; TotalTokens=[long]0
  Timeouts=0; EmptyResponses=0; OutOfScope=0; ReadOnlyViolations=0
}
if (Test-Path -LiteralPath $LedgerPath -PathType Leaf) {
  $utcCutoff = (Get-Date).ToUniversalTime().AddDays(-$Days)
  foreach ($line in (Get-Content -LiteralPath $LedgerPath -Encoding UTF8)) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try { $e = $line | ConvertFrom-Json } catch { continue }
    $inWindow = $true
    if ($null -ne $e.timestamp) {
      try { if ([datetime]::Parse([string]$e.timestamp).ToUniversalTime() -lt $utcCutoff) { $inWindow = $false } } catch {}
    }
    if (-not $inWindow) { continue }
    $ledgerStats.TotalCalls++
    $m = [string]$e.model
    if (-not $ledgerStats.ByModel.ContainsKey($m)) { $ledgerStats.ByModel[$m] = 0 }
    $ledgerStats.ByModel[$m]++
    if ($null -ne $e.tokens) {
      $tkObj = $e.tokens
      $ledgerStats.TotalTokens += ([long]$tkObj.input + [long]$tkObj.output + [long]$tkObj.reasoning + [long]$tkObj.cache_read)
    }
    if ($e.timeout -eq $true -or $e.exitCode -eq 124) { $ledgerStats.Timeouts++ }
    if ($e.emptyResponse -eq $true) { $ledgerStats.EmptyResponses++ }
    $sc = [string]$e.scopeCheck
    if ($sc.StartsWith("OUT_OF_SCOPE")) { $ledgerStats.OutOfScope++ }
    if ($sc.StartsWith("READONLY_VIOLATION")) { $ledgerStats.ReadOnlyViolations++ }
  }
}

$summary = [pscustomobject]@{
  Days=$Days; PluginSource=$pluginSource; SkippedDisabledPlugins=$skippedDisabled
  ScannedSkills=$skills.Count; ScannedTranscripts=$transcripts.Count
  NormalCount=$normalCount; Flagged=$flagged.ToArray(); Ledger=[pscustomobject]$ledgerStats
}
if ($Json) { Write-Output ($summary | ConvertTo-Json -Depth 6 -Compress); exit 0 }

Write-Output "## 常驻 Skill / MCP 体检报告（最近 $Days 天）"
Write-Output ""
if ($flagged.Count -gt 0) {
  Write-Output "| 类型 | 名称 | 来源 | 标记原因 | 大小/估算Token | 命中 | 最近命中 |"
  Write-Output "| --- | --- | --- | --- | --- | --- | --- |"
  foreach ($f in $flagged) {
    $srcEsc = ($f.Source -replace '\|', '\|')
    $rEsc = ($f.Reason -replace '\|', '\|')
    $szInfo = if ($f.Bytes -gt 0) { "$($f.Bytes)B / $($f.Tokens)t" } else { "-" }
    Write-Output "| $($f.Type) | $($f.Name) | $srcEsc | $rEsc | $szInfo | $($f.Hits) | $($f.LastHit) |"
  }
} else { Write-Output "（无被标记项）" }
Write-Output ""
Write-Output "正常项总数：$normalCount（共扫描 $($skills.Count) 个常驻 skill，跳过已禁用插件 $skippedDisabled 个 [$pluginSource]，窗口内 transcript $($transcripts.Count) 个）"
Write-Output ""
Write-Output "### Magpie 台账摘要"
$modelDist = ($ledgerStats.ByModel.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ", "
Write-Output "- 调用总数：$($ledgerStats.TotalCalls) ｜ 模型分布：$modelDist"
Write-Output "- 总 tokens：$($ledgerStats.TotalTokens) ｜ 超时：$($ledgerStats.Timeouts) ｜ 空返回：$($ledgerStats.EmptyResponses) ｜ OUT_OF_SCOPE：$($ledgerStats.OutOfScope) ｜ READONLY_VIOLATION：$($ledgerStats.ReadOnlyViolations)"
exit 0
