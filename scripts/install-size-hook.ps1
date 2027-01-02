param(
  [string]$Dir = (Get-Location).Path,
  [int]$MaxKB = 20,
  [switch]$Force
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "guardrails.ps1")
$marker = "# antigravity-magpie-size-hook"

$prevEAP = $ErrorActionPreference
try {
  $ErrorActionPreference = "Continue"
  $hooksRaw = & git -C $Dir rev-parse --git-path hooks 2>$null
  $gitCode = $LASTEXITCODE
} finally {
  $ErrorActionPreference = $prevEAP
}
if ($gitCode -ne 0 -or [string]::IsNullOrWhiteSpace(($hooksRaw | Out-String))) {
  [Console]::Error.WriteLine("错误：目标目录不是 Git 仓库：$Dir")
  exit 1
}

$hooksPath = ([string]($hooksRaw | Select-Object -First 1)).Trim()
if (-not [System.IO.Path]::IsPathRooted($hooksPath)) {
  $hooksPath = Join-Path $Dir $hooksPath
}
$hooksPath = [System.IO.Path]::GetFullPath($hooksPath)
$hookFile = Join-Path $hooksPath "pre-commit"

if (Test-Path -LiteralPath $hookFile -PathType Leaf) {
  $existing = [System.IO.File]::ReadAllText($hookFile)
  if (-not $existing.Contains($marker)) {
    if (-not $Force) {
      [Console]::Error.WriteLine("已存在非本脚本管理的 pre-commit 钩子：$hookFile`n如需覆盖请添加 -Force（将自动备份为 pre-commit.bak.<时间戳>）。")
      exit 1
    }
    $bakPath = "$hookFile.bak.$(Get-Date -Format 'yyyyMMddHHmmss')"
    Copy-Item -LiteralPath $hookFile -Destination $bakPath -Force
    Write-Output "已备份原 pre-commit 钩子至：$bakPath"
  }
}

if (-not (Test-Path -LiteralPath $hooksPath)) {
  New-Item -ItemType Directory -Force -Path $hooksPath | Out-Null
}

$hookTemplate = @'
#!/bin/sh
# antigravity-magpie-size-hook
MAX_KB=__MAXKB__
LIMIT=$((MAX_KB * 1024))
LOCK_RE='__LOCK_RE__'
DIR_RE='__DIR_RE__'
EXT_RE='__EXT_RE__'

oversized=$(git -c core.quotepath=false diff --cached --name-only --diff-filter=ACM | while IFS= read -r f; do
  if [ -z "$f" ]; then continue; fi
  if printf '%s' "$f" | grep -Eq "$LOCK_RE"; then continue; fi
  if printf '%s' "$f" | grep -Eq "$DIR_RE"; then continue; fi
  if printf '%s' "$f" | grep -Eq "$EXT_RE"; then continue; fi
  size=$(git cat-file -s ":$f" 2>/dev/null)
  if [ $? -ne 0 ] || [ -z "$size" ]; then continue; fi
  if [ "$size" -gt "$LIMIT" ]; then
    kb=$(awk -v s="$size" 'BEGIN { printf "%.1f", s / 1024 }')
    printf '  - %s (%s KB)\n' "$f" "$kb"
  fi
done)

if [ -n "$oversized" ]; then
  echo "代码体积检查未通过：以下暂存文件超过 ${MAX_KB} KB 限制："
  printf '%s\n' "$oversized"
  echo "错误：请按功能职责将超标文件拆分为 < ${MAX_KB} KB 的小模块后再提交。"
  echo "紧急跳过方式（不推荐常规使用）：git commit --no-verify"
  exit 1
fi
exit 0
'@

$content = $hookTemplate.Replace('__MAXKB__', [string]$MaxKB).Replace('__LOCK_RE__', $script:SizeCheckLockRe).Replace('__DIR_RE__', $script:SizeCheckDirRe).Replace('__EXT_RE__', $script:SizeCheckExtRe) -replace '\r?\n', "`n"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($hookFile, $content, $utf8NoBom)
Write-Output "已安装 pre-commit 代码体积检查钩子：$hookFile (上限 ${MaxKB} KB)"
exit 0
