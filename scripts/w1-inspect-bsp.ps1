# W1 步骤 0：BSP 结构探查
# 用法：在**你自己的 PowerShell 窗口**里执行
#       powershell -ExecutionPolicy Bypass -File "C:\Users\13217\新建文件夹\项目\gateway\scripts\w1-inspect-bsp.ps1"
#
# 作用：RT-Thread 克隆完成后，一条命令查清 W1 需要的全部事实：
#       启动汇编在哪、entry/rtthread_startup 在哪、工具链前缀是什么、
#       .rti_fn 初始化段有哪些、有没有现成工程文件。
#       输出直接贴回会话，我据此给你 W1 的准确步骤（不再标 [待核对]）。

$ErrorActionPreference = 'Continue'

$root = Split-Path -Parent $PSScriptRoot
$rt   = Join-Path (Join-Path $root "external") "rt-thread"
$bsp  = Join-Path $rt "bsp\stm32\stm32f407-atk-explorer"

function Head ($m) { Write-Host "`n===== $m =====" -ForegroundColor Cyan }
function Hit  ($m) { Write-Host "  $m" -ForegroundColor Green }
function Miss ($m) { Write-Host "  $m" -ForegroundColor Yellow }

if (-not (Test-Path $rt))  { Write-Host "RT-Thread 未克隆，先跑 w0-clone-rtthread.ps1" -ForegroundColor Red; exit 1 }
if (-not (Test-Path $bsp)) { Write-Host "未找到 BSP：$bsp" -ForegroundColor Red; exit 1 }

Head "0. 版本信息"
Push-Location $rt
Write-Host "  commit : $(& git log -1 --format='%H')"
Write-Host "  date   : $(& git log -1 --format='%ci')"
Write-Host "  subject: $(& git log -1 --format='%s')"
$tag = & git describe --tags --always 2>$null
Write-Host "  describe: $tag"
Pop-Location

Head "1. BSP 顶层文件"
Get-ChildItem $bsp | ForEach-Object {
    $kind = if ($_.PSIsContainer) { "DIR " } else { "FILE" }
    "  [$kind] $($_.Name)"
}

Head "2. 启动汇编文件（复位入口、向量表在这里）"
$startups = Get-ChildItem $bsp -Recurse -Filter "startup_*.s" -ErrorAction SilentlyContinue
if ($startups) { $startups | ForEach-Object { Hit $_.FullName.Replace($root + '\', '') } }
else { Miss "BSP 下没有 startup_*.s —— 可能在 rt-thread\libcpu\arm\cortex-m4\ 或工具链目录下" }

Head "2b. libcpu 下的 Cortex-M4 启动/上下文切换代码"
$m4 = Join-Path $rt "libcpu\arm\cortex-m4"
if (Test-Path $m4) {
    Get-ChildItem $m4 -File | ForEach-Object { Hit $_.FullName.Replace($root + '\', '') }
} else { Miss "未找到 $m4" }

Head "3. 工具链前缀与编译配置（rtconfig.py）"
$rc = Join-Path $bsp "rtconfig.py"
if (Test-Path $rc) {
    Hit "找到 rtconfig.py，关键行："
    Select-String -Path $rc -Pattern "CROSS_TOOL|EXEC_PATH|PREFIX|PLATFORM|BUILD\s*=|^\s*'CC'|arm-none-eabi|armclang|armcc" |
        ForEach-Object { "    L{0,3}: {1}" -f $_.LineNumber, $_.Line.Trim() }
} else { Miss "没有 rtconfig.py（这个 BSP 可能只提供 MDK/IAR 工程）" }

Head "4. 是否已有 rtconfig.h（决定了要不要先 menuconfig）"
$rth = Join-Path $bsp "rtconfig.h"
if (Test-Path $rth) {
    Hit "已有 rtconfig.h（$((Get-Item $rth).Length) 字节），可直接尝试编译"
    Write-Host "  关键配置项：" -ForegroundColor Cyan
    Select-String -Path $rth -Pattern "RT_TICK_PER_SECOND|RT_MAIN_THREAD_STACK_SIZE|RT_THREAD_PRIORITY_MAX|RT_USING_HEAP|RT_USING_CONSOLE|RT_CONSOLE_DEVICE_NAME|RT_USING_DEVICE|RT_USING_SERIAL|RT_USING_CAN|RT_USING_LWIP|RT_USING_DFS|BSP_USING_" |
        ForEach-Object { "    L{0,3}: {1}" -f $_.LineNumber, $_.Line.Trim() }
} else { Miss "没有 rtconfig.h —— 需要先生成配置（menuconfig 或使用默认 .config）" }

Head "5. 现成的工程文件（Keil / IAR / VSCode）"
foreach ($pat in @("*.uvprojx", "*.uvproj", "*.ewp", "*.ioc", "*.code-workspace", "SConstruct", "SConscript", "Kconfig", "Makefile")) {
    $f = Get-ChildItem $bsp -Filter $pat -ErrorAction SilentlyContinue
    if ($f) { $f | ForEach-Object { Hit $_.Name } }
}

Head "6. 链接脚本（内存布局在这里）"
$ls = Get-ChildItem $bsp -Recurse -Include "*.lds", "*.ld", "*.sct", "*.icf" -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -notmatch "\\packages\\" }
if ($ls) { $ls | Select-Object -First 12 | ForEach-Object { Hit $_.FullName.Replace($root + '\', '') } }
else { Miss "未找到链接脚本" }

Head "7. board 目录（板级初始化、时钟、控制台）"
$bd = Join-Path $bsp "board"
if (Test-Path $bd) {
    Get-ChildItem $bd -Recurse -File | Select-Object -First 25 |
        ForEach-Object { Hit $_.FullName.Replace($root + '\', '') }
} else { Miss "没有 board 目录" }

Head "8. 自动初始化机制：宏定义与段名"
$inc = Join-Path $rt "include"
foreach ($pat in @("INIT_BOARD_EXPORT", "INIT_PREV_EXPORT", "INIT_DEVICE_EXPORT", "INIT_COMPONENT_EXPORT", "INIT_ENV_EXPORT", "INIT_APP_EXPORT", "rti_fn")) {
    $m = Get-ChildItem $inc -Recurse -Include *.h -ErrorAction SilentlyContinue |
         Select-String -Pattern $pat -List -ErrorAction SilentlyContinue | Select-Object -First 2
    if ($m) { $m | ForEach-Object { "  {0,-24} -> {1} L{2}" -f $pat, (Split-Path $_.Path -Leaf), $_.LineNumber } }
    else    { Miss "$pat 未找到" }
}

Head "9. entry / rtthread_startup / main_thread_entry 定义位置"
$src = Join-Path $rt "src"
foreach ($sym in @("int entry", "rtthread_startup", "main_thread_entry", "rt_application_init", "rt_hw_board_init")) {
    $m = Get-ChildItem $src -Recurse -Include *.c -ErrorAction SilentlyContinue |
         Select-String -Pattern $sym -List -ErrorAction SilentlyContinue | Select-Object -First 2
    if ($m) { $m | ForEach-Object { "  {0,-22} -> {1} L{2}" -f $sym, (Split-Path $_.Path -Leaf), $_.LineNumber } }
    else    { Miss "$sym 未在 src\ 找到" }
}

Head "完成"
Write-Host "  把以上**完整输出**贴回会话。" -ForegroundColor Cyan
Write-Host "  我会据此把 W1 的步骤写成确定版本（去掉所有 [待核对] 标记）。" -ForegroundColor Cyan
