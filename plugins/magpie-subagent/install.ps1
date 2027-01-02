# One-click installer for Antigravity magpie-subagent plugin (Windows PowerShell)
param(
  [string]$MagpieBaseUrl = "http://127.0.0.1:3425/v1",
  [string]$OpenCodePrefix = "magpie/"
)

$ErrorActionPreference = "Stop"
$srcDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$destDir = Join-Path $env:USERPROFILE ".gemini\config\plugins\magpie-subagent"

Write-Host "Installing magpie-subagent to: $destDir" -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $destDir, (Join-Path $destDir "skills\magpie-delegate"), (Join-Path $destDir "tests") | Out-Null

foreach ($f in @("plugin.json","README.md","server.py","cp_tools_meta.py","cp_runner.py","cp_launcher.py","cp_tiers.py","cp_ledger.py")) {
  Copy-Item -Force (Join-Path $srcDir $f) (Join-Path $destDir $f)
}
Copy-Item -Force (Join-Path $srcDir "skills\magpie-delegate\SKILL.md") (Join-Path $destDir "skills\magpie-delegate\SKILL.md")
Copy-Item -Force (Join-Path $srcDir "tests\test_cp_core.py") (Join-Path $destDir "tests\test_cp_core.py")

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

Write-Host ""
Write-Host "Installed successfully!" -ForegroundColor Green
Write-Host "  Plugin dir : $destDir"
Write-Host "  MCP server : $serverPath"
Write-Host "Next steps:" -ForegroundColor Yellow
Write-Host "  1. Ensure Python 3.10+ and your local Magpie gateway ($MagpieBaseUrl) are running."
Write-Host "  2. Restart or refresh plugins/MCP in Antigravity."
Write-Host "  3. Try typing /magpie-delegate in Antigravity!"
