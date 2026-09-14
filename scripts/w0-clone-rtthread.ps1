# W0 步骤 2：克隆 RT-Thread 并定位探索者 BSP
# 用法：powershell -ExecutionPolicy Bypass -File .\scripts\w0-clone-rtthread.ps1
#
# 注意：本脚本用相对路径推导项目根目录，移动项目后无需修改。
#       （项目已于 2026-09-14 迁至 D:\Gateway\gateway）

$ErrorActionPreference = 'Stop'

# scripts\ 的上一级就是项目根目录
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$ExtDir      = Join-Path $ProjectRoot "external"
$RtDir       = Join-Path $ExtDir "rt-thread"

New-Item -ItemType Directory -Force -Path $ExtDir | Out-Null

if (Test-Path $RtDir) {
    Write-Host "[跳过] 已存在：$RtDir" -ForegroundColor Yellow
} else {
    Write-Host "[1/4] 从 GitHub 克隆 RT-Thread（--depth 1 只取最新提交，省流量）..." -ForegroundColor Cyan
    $ok = $false
    try {
        git clone --depth 1 https://github.com/RT-Thread/rt-thread.git $RtDir
        $ok = $true
    } catch {
        Write-Host "[警告] GitHub 克隆失败，原因：$($_.Exception.Message)" -ForegroundColor Red
        Write-Host "       正在尝试 Gitee 镜像..." -ForegroundColor Cyan
    }

    if (-not $ok) {
        # Gitee 上 RT-Thread 有官方镜像，仓库名 rt-thread
        git clone --depth 1 https://gitee.com/rtthread/rt-thread.git $RtDir
    }
}

Write-Host "`n[2/4] 记录克隆到的版本（务必写进 README 的版本信息表）..." -ForegroundColor Cyan
Push-Location $RtDir
git log -1 --format="commit=%H%ndate=%ci%nsubject=%s"
Write-Host "`n提示：--depth 1 拿不到 tag 列表。要固定版本，改用：" -ForegroundColor Yellow
Write-Host "  git -C `"$RtDir`" fetch --tags --depth 1" -ForegroundColor Gray
Write-Host "  git -C `"$RtDir`" tag | Select-Object -Last 10" -ForegroundColor Gray
Write-Host "  git -C `"$RtDir`" checkout <你选定的 tag>   # 例：v5.1.0" -ForegroundColor Gray

Write-Host "`n[3/4] 定位探索者 BSP..." -ForegroundColor Cyan
$Bsp = Join-Path $RtDir "bsp\stm32\stm32f407-atk-explorer"
if (Test-Path $Bsp) {
    Write-Host "  ✅ 找到：$Bsp" -ForegroundColor Green
    Write-Host "`n  BSP 顶层内容：" -ForegroundColor Cyan
    Get-ChildItem $Bsp | Select-Object Mode, Name | Format-Table -AutoSize
    Write-Host "  关键文件检查：" -ForegroundColor Cyan
    foreach ($f in @("Kconfig", "SConscript", "SConstruct", "README.md", "board\Kconfig", "board\linker_scripts", "rtconfig.py")) {
        $p = Join-Path $Bsp $f
        $mark = if (Test-Path $p) { "✅" } else { "❌" }
        Write-Host ("    {0} {1}" -f $mark, $f)
    }
} else {
    Write-Host "  ❌ 未找到 stm32f407-atk-explorer，列出 bsp\stm32 下的候选：" -ForegroundColor Red
    Get-ChildItem (Join-Path $RtDir "bsp\stm32") -Directory |
        Where-Object { $_.Name -match 'f407|atk|explorer' } |
        Select-Object -ExpandProperty Name
}

Write-Host "`n[4/4] 把以下两项贴回会话（我据此校正计划）：" -ForegroundColor Cyan
Write-Host "  (a) 上面的 commit / tag" -ForegroundColor Gray
Write-Host "  (b) docs\board-facts.md 里的丝印版本、SPI Flash 型号、NAND 型号、以太网 PHY 型号" -ForegroundColor Gray

Pop-Location
