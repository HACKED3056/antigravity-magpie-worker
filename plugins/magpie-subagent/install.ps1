# One-click installer for Antigravity magpie-subagent plugin (Windows PowerShell)
param(
  [string]$MagpieBaseUrl = "http://127.0.0.1:3425/v1",
  [string]$OpenCodePrefix = "magpie/"
)

$ErrorActionPreference = "Stop"
$srcDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$destDir = Join-Path $env:USERPROFILE ".gemini\config\plugins\magpie-subagent"

Write-Host "Installing magpie-subagent to: $destDir" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path `
  $destDir, `
  (Join-Path $destDir "skills\magpie-delegate"), `
  (Join-Path $destDir "tests"), `
  (Join-Path $destDir ".agents\skills\verify-magpie-subagent\features") | Out-Null

foreach ($f in @("plugin.json","README.md","server.py","cp_tools_meta.py","cp_runner.py","cp_launcher.py","cp_tiers.py","cp_ledger.py")) {
  Copy-Item -Force (Join-Path $srcDir $f) (Join-Path $destDir $f)
}
Copy-Item -Force (Join-Path $srcDir "skills\magpie-delegate\SKILL.md") (Join-Path $destDir "skills\magpie-delegate\SKILL.md")
Copy-Item -Force (Join-Path $srcDir "tests\test_cp_core.py") (Join-Path $destDir "tests\test_cp_core.py")

$srcVerify = Join-Path $srcDir ".agents\skills\verify-magpie-subagent"
if (Test-Path -LiteralPath $srcVerify) {
  Copy-Item -Force (Join-Path $srcVerify "SKILL.md") (Join-Path $destDir ".agents\skills\verify-magpie-subagent\SKILL.md")
  Copy-Item -Force (Join-Path $srcVerify "features\*.md") (Join-Path $destDir ".agents\skills\verify-magpie-subagent\features\")
}

# Write machine-specific mcp_config.json
$serverPath = (Join-Path $destDir "server.py") -replace "\\", "/"
$mcpObj = [ordered]@{
  mcpServers = [ordered]@{
    "magpie-subagent-bridge" = [ordered]@{
      command = "python"
      args = @($serverPath)
      env = [ordered]@{
        MAGPIE_BASE_URL        = $MagpieBaseUrl
        MAGPIE_API_KEY         = ""
        MAGPIE_MODEL           = "auto/deepseek-v4-pro"
        MAGPIE_ALIASES         = "{}"
        MAGPIE_TIMEOUT         = "60"
        MAGPIE_OPENCODE_PREFIX = $OpenCodePrefix
      }
    }
  }
}
$mcpJson = $mcpObj | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText((Join-Path $destDir "mcp_config.json"), $mcpJson + "`n", [System.Text.UTF8Encoding]::new($false))

# Read-only CLI environment pre-check (never auto-downloads anything)
Write-Host ""
Write-Host "CLI pre-check (read-only, no auto-download):" -ForegroundColor Cyan
$agyLocal = Join-Path $env:LOCALAPPDATA "Programs\antigravity-cli\agy.exe"
$agyFound = if (Test-Path -LiteralPath $agyLocal) { $agyLocal } else { (Get-Command agy -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue) }
$agyCfg = Join-Path $env:USERPROFILE ".gemini\antigravity-cli\magpie-settings.json"
$ocLocal = Join-Path $env:APPDATA "npm\node_modules\opencode-ai\bin\opencode.exe"
$ocFound = if (Test-Path -LiteralPath $ocLocal) { $ocLocal } else { (Get-Command opencode -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue) }
$clFound = Get-Command claude -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue

if ($agyFound) { Write-Host "  [OK] agy.exe: $agyFound" -ForegroundColor Green }
else { Write-Host "  [MISSING] agy.exe (preferred default) -> please install Antigravity CLI manually" -ForegroundColor Yellow }
if (Test-Path -LiteralPath $agyCfg) { Write-Host "  [OK] magpie-settings.json: $agyCfg" -ForegroundColor Green }
else { Write-Host "  [MISSING] magpie-settings.json -> copy examples/magpie-settings.example.json to $agyCfg" -ForegroundColor Yellow }
if ($ocFound) { Write-Host "  [OK] opencode (fallback): $ocFound" -ForegroundColor Green }
else { Write-Host "  [MISSING] opencode (optional fallback) -> manual install: npm install -g opencode-ai" -ForegroundColor DarkYellow }
if ($clFound) { Write-Host "  [OK] claude (fallback): $clFound" -ForegroundColor Green }
else { Write-Host "  [MISSING] claude (optional fallback) -> manual install: npm install -g @anthropic-ai/claude-code" -ForegroundColor DarkYellow }

Write-Host ""
Write-Host "Installed successfully!" -ForegroundColor Green
Write-Host "  Plugin dir : $destDir"
Write-Host "  MCP server : $serverPath"
Write-Host "Next steps:" -ForegroundColor Yellow
Write-Host "  1. Ensure Python 3.10+ and your local Magpie gateway ($MagpieBaseUrl) are running."
Write-Host "  2. Restart or refresh plugins/MCP in Antigravity."
Write-Host "  3. Try typing /magpie-delegate in Antigravity!"
