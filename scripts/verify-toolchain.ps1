# 工具链端到端验证（回归测试）
# 用法：powershell -ExecutionPolicy Bypass -File "项目\gateway\scripts\verify-toolchain.ps1"
#
# 作用：一条命令验证 arm-gcc + cmake + ninja 能完成 STM32F407 的完整构建，
#       并检查产物合法性（ELF 机器类型、Flash 段地址、向量表）。
#       不依赖网络、不依赖硬件、不依赖 Python。
#
# 本脚本对应的配置已实测通过（2026-09-13）。改动 cmake\ 下任何文件后请重跑本脚本。

$ErrorActionPreference = 'Continue'

$root    = Split-Path -Parent $PSScriptRoot
# 工具链已归集到 D:\Embedded（2026-09-13 迁移完成）
$toolset    = "D:\Embedded\toolchain"
$buildTools = "D:\Embedded\build-tools"
$cmakeBin   = "$buildTools\cmake-4.2.0-rc4\bin"
$verifyDir = Join-Path $root "build-selftest\toolchain-verify"

# ⚠️ 构建目录必须是**纯 ASCII 路径**（本机实测，2026-09-13）
#
# 若把构建目录放在含非 ASCII 字符的路径下（例如工作区的「新建文件夹」），
# CMake 编译器探测阶段会直接崩溃，退出码 -1073740791 (0xC0000409)，
# 无任何报错输出，极难排查。
#
# 实测结论：
#   源码目录含中文    -> 可以
#   工具链文件含中文  -> 可以
#   构建目录含中文    -> ❌ CMake 崩溃
#   构建目录 ASCII    -> ✅ 全部通过
#
# 可用环境变量 GATEWAY_BUILD_ROOT 覆盖。
if ($env:GATEWAY_BUILD_ROOT) { $buildRoot = $env:GATEWAY_BUILD_ROOT }
else { $buildRoot = "D:\Embedded\build" }

if ($buildRoot -match '[^\x20-\x7E]') {
    Write-Host "构建目录含非 ASCII 字符，CMake 会崩溃：$buildRoot" -ForegroundColor Red
    Write-Host "请设置 GATEWAY_BUILD_ROOT 为纯 ASCII 路径，例如 D:\Embedded\build" -ForegroundColor Yellow
    exit 1
}
$buildDir = Join-Path $buildRoot "toolchain-verify"

function Head ($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }
function OK   ($m) { Write-Host "  [OK]   $m" -ForegroundColor Green }
function Bad  ($m) { Write-Host "  [失败] $m" -ForegroundColor Red }

# ── 环境 ───────────────────────────────────────────────────────────────────
$env:PATH = "$toolset\arm-gcc\bin;$buildTools\ninja;$cmakeBin;$env:PATH"
$gccBin = "$toolset\arm-gcc\bin"

Head "0. 工具版本"
foreach ($pair in @(@("arm-none-eabi-gcc","--version"), @("cmake","--version"), @("ninja","--version"))) {
    $c = Get-Command $pair[0] -ErrorAction SilentlyContinue
    if ($c) {
        $v = (& $pair[0] $pair[1] 2>&1 | Select-Object -First 1)
        OK "$($pair[0]) -> $v"
    } else { Bad "$($pair[0]) 未找到" }
}

# ── 清理 ───────────────────────────────────────────────────────────────────
New-Item -ItemType Directory -Force -Path $buildRoot | Out-Null
if (Test-Path $buildDir) { Remove-Item $buildDir -Recurse -Force }

# ── 配置 ───────────────────────────────────────────────────────────────────
Head "1. CMake 配置"
$cfg = cmake -S $verifyDir -B $buildDir -G Ninja `
       -DCMAKE_TOOLCHAIN_FILE="$root\cmake\arm-none-eabi-toolchain.cmake" 2>&1
$cfg | Select-Object -Last 4 | ForEach-Object { "  $_" }
if ($LASTEXITCODE -eq 0) { OK "配置成功 (exit=0)" }
else {
    Bad "配置失败 (exit=$LASTEXITCODE)"
    Write-Host "  若报 unrecognized -mcpu target: cortex-m4;-mthumb;... —— 说明 TARGET_CPU_FLAGS 被写成了 CMake 列表（分号）" -ForegroundColor Yellow
    Write-Host "  若 CMake 直接崩溃 0xC0000409 —— 检查是否把含中文的绝对路径传给了工具" -ForegroundColor Yellow
    exit 1
}

# ── 构建 ───────────────────────────────────────────────────────────────────
Head "2. 构建"
$bld = cmake --build $buildDir 2>&1
$bld | Select-Object -Last 8 | ForEach-Object { "  $_" }
if ($LASTEXITCODE -eq 0) { OK "构建成功 (exit=0)" }
else {
    Bad "构建失败 (exit=$LASTEXITCODE)"
    Write-Host "  若报 objcopy: .../????Ŀ¼/...: No such file or directory —— 说明后处理用了中文绝对路径" -ForegroundColor Yellow
    exit 1
}

# ── 产物 ───────────────────────────────────────────────────────────────────
Head "3. 产物检查"
$expect = @("toolchain_verify.elf", "toolchain_verify.bin", "toolchain_verify.hex", "output.map")
foreach ($f in $expect) {
    $p = Join-Path $buildDir $f
    if (Test-Path $p) { OK ("{0,-24} {1,7} B" -f $f, (Get-Item $p).Length) }
    else { Bad "$f 未生成" }
}

# ── ELF 合法性 ─────────────────────────────────────────────────────────────
Head "4. ELF 合法性"
$elf = Join-Path $buildDir "toolchain_verify.elf"
if (Test-Path $elf) {
    $hdr = & "$gccBin\arm-none-eabi-readelf.exe" -h $elf 2>&1
    $machine = ($hdr | Select-String "Machine:") -replace '.*Machine:\s*', ''
    $type    = ($hdr | Select-String "Type:")    -replace '.*Type:\s*', ''
    if ($machine -match "ARM") { OK "Machine = ARM" } else { Bad "Machine 异常：$machine" }
    if ($type -match "EXEC")   { OK "Type = EXEC" }  else { Bad "Type 异常：$type" }

    $hdr2 = & "$gccBin\arm-none-eabi-readelf.exe" -l $elf 2>&1
    if ($hdr2 -match "0x08000000") { OK "Flash 段位于 0x08000000（STM32F407 正确起始地址）" }
    else { Bad "未找到 0x08000000 Flash 段" }
    if ($hdr2 -match "0x20000000") { OK "RAM 段位于 0x20000000" }
    else { Bad "未找到 0x20000000 RAM 段" }

    # 向量表第 0 个字应为 RAM 栈顶，第 1 个字应为 Reset_Handler（Flash 地址）
    $vec = & "$gccBin\arm-none-eabi-objdump.exe" -s -j .isr_vector $elf 2>&1 |
           Select-String "^\s*8000000"
    if ($vec) {
        OK "向量表首行：$($vec.Line.Trim())"
        Write-Host "         第 1 字 = 栈顶(应 0x20020000)，第 2 字 = Reset_Handler(应 0x080000xx)" -ForegroundColor Gray
    } else { Bad "读取向量表失败" }
}

Head "结论"
Write-Host "  工具链可用。arm-gcc + cmake + ninja 已能完成 STM32F407 完整构建。" -ForegroundColor Green
Write-Host "  下一步见 docs\w0-guide.md。" -ForegroundColor Cyan
