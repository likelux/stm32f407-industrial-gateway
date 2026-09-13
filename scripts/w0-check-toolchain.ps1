# W0 步骤 1：工具链自检
# 用法：在**你自己的 PowerShell 窗口**里执行
#       powershell -ExecutionPolicy Bypass -File "C:\Users\13217\新建文件夹\项目\gateway\scripts\w0-check-toolchain.ps1"
#
# 作用：一次性查清所有依赖是否就绪，并识别 Microsoft Store 的 Python 占位符陷阱。

$ErrorActionPreference = 'Continue'
$fail = 0
$warn = 0

function Say-OK   ($m) { Write-Host "  [OK]   $m" -ForegroundColor Green }
function Say-Fail ($m) { Write-Host "  [缺失] $m" -ForegroundColor Red;   $script:fail++ }
function Say-Warn ($m) { Write-Host "  [注意] $m" -ForegroundColor Yellow; $script:warn++ }
function Section  ($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }

# ─────────────────────────────────────────────────────────────
Section "1. Python（最容易踩坑的一项）"

$storeStub = "C:\Users\13217\AppData\Local\Microsoft\WindowsApps\python.exe"
if (Test-Path $storeStub) {
    $len = (Get-Item $storeStub).Length
    if ($len -eq 0) {
        Say-Warn "存在 Store 占位符（0 字节）：$storeStub"
        Say-Warn "敲 python 会静默打开应用商店而**不报错**。必须装真 Python，"
        Say-Warn "或到「设置 > 应用 > 高级应用设置 > 应用执行别名」关闭 python.exe / python3.exe。"
    } else {
        Say-OK "Store 路径下的 python.exe 非占位符（$len 字节）"
    }
}

$py = Get-Command python -ErrorAction SilentlyContinue
if ($py) {
    if ($py.Source -like "*WindowsApps*") {
        Say-Warn "python 解析到 Store 路径：$($py.Source) —— 大概率仍是占位符"
    }
    $v = & python --version 2>&1 | Out-String
    if ($v -match "Python 3\.(\d+)") {
        $minor = [int]$Matches[1]
        if ($minor -ge 8) { Say-OK "python --version -> $($v.Trim())" }
        else { Say-Fail "Python 版本过旧（需要 3.8+，建议 3.12）：$($v.Trim())" }
    } else {
        Say-Fail "python --version 未输出正常版本：$($v.Trim())"
    }
} else {
    Say-Fail "PATH 中没有 python"
}

$pip = & python -m pip --version 2>&1 | Out-String
if ($LASTEXITCODE -eq 0 -and $pip -match "pip") { Say-OK "pip -> $($pip.Trim())" }
else { Say-Fail "python -m pip 不可用" }

# ─────────────────────────────────────────────────────────────
Section "2. scons（RT-Thread 的构建工具）"

$scons = Get-Command scons -ErrorAction SilentlyContinue
if ($scons) {
    $sv = & scons --version 2>&1 | Out-String
    Say-OK "scons -> $($scons.Source)"
    ($sv -split "`n" | Where-Object { $_ -match "SCons|script:" } | Select-Object -First 2) | ForEach-Object { Write-Host "         $($_.Trim())" }
} else {
    Say-Fail "未安装 scons。安装：python -m pip install -i https://pypi.tuna.tsinghua.edu.cn/simple scons"
}

# ─────────────────────────────────────────────────────────────
Section "3. ARM 交叉编译工具链（二选一即可）"

$gcc = Get-Command arm-none-eabi-gcc -ErrorAction SilentlyContinue
if ($gcc) {
    $gv = & arm-none-eabi-gcc --version 2>&1 | Select-Object -First 1
    Say-OK "arm-none-eabi-gcc -> $($gcc.Source)"
    Write-Host "         $gv"
} else {
    Say-Warn "未找到 arm-none-eabi-gcc（RT-Thread scons 默认用它）"
    Write-Host "         下载：https://github.com/xpack-dev-tools/arm-none-eabi-gcc-xpack/releases" -ForegroundColor Gray
    Write-Host "         或 ARM 官方：https://developer.arm.com/downloads/-/arm-gnu-toolchain-downloads" -ForegroundColor Gray
}

$keilCandidates = @(
    "D:\keilv5\ARM\UV4\UV4.exe",
    "C:\Keil_v5\UV4\UV4.exe",
    "C:\Program Files\Keil_v5\UV4\UV4.exe",
    "C:\Program Files (x86)\Keil_v5\UV4\UV4.exe"
)
$keil = $keilCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($keil) { Say-OK "Keil MDK -> $keil（备用构建/烧录路径）" }
else { Say-Warn "未找到 Keil MDK UV4.exe" }

$pyocd  = Get-Command pyocd  -ErrorAction SilentlyContinue
$openocd = Get-Command openocd -ErrorAction SilentlyContinue
$stm32cp = Get-Command STM32_Programmer_CLI -ErrorAction SilentlyContinue
if ($pyocd)   { Say-OK "pyocd -> $($pyocd.Source)" }
if ($openocd) { Say-OK "openocd -> $($openocd.Source)" }
if ($stm32cp) { Say-OK "STM32_Programmer_CLI -> $($stm32cp.Source)" }
if (-not ($pyocd -or $openocd -or $stm32cp)) {
    Say-Warn "没有独立的命令行烧录工具（pyocd / openocd / STM32_Programmer_CLI 都没有）"
    Write-Host "         可以先只用 Keil 烧录，W1 再补命令行工具链" -ForegroundColor Gray
}

# ─────────────────────────────────────────────────────────────
Section "4. 其它"

$git = Get-Command git -ErrorAction SilentlyContinue
if ($git) { Say-OK "git -> $($git.Source)"; Write-Host "         $(& git --version)" }
else { Say-Fail "未找到 git" }

$code = Get-Command code -ErrorAction SilentlyContinue
if ($code) { Say-OK "VS Code -> $($code.Source)" } else { Say-Warn "未找到 VS Code（可选）" }

# ─────────────────────────────────────────────────────────────
Section "5. 项目状态"

$root = Split-Path -Parent $PSScriptRoot
$rt   = Join-Path (Join-Path $root "external") "rt-thread"
if (Test-Path $rt) {
    Say-OK "RT-Thread 已克隆：$rt"
    $c = & git -C $rt log -1 --format="%h %ci %s" 2>&1
    Write-Host "         $c"
} else {
    Say-Warn "RT-Thread 尚未克隆（跑 scripts\w0-clone-rtthread.ps1）"
}

$bf = Join-Path (Join-Path $root "docs") "board-facts.md"
if (Test-Path $bf) {
    $blanks = (Select-String -Path $bf -Pattern "______" -AllMatches).Matches.Count
    if ($blanks -gt 0) { Say-Warn "docs\board-facts.md 还有 $blanks 个空未填（硬件事实必须实机确认）" }
    else { Say-OK "docs\board-facts.md 已填完" }
}

# ─────────────────────────────────────────────────────────────
Section "结论"
if ($fail -eq 0 -and $warn -eq 0) {
    Write-Host "  全部就绪，可以进入 W1 编译。" -ForegroundColor Green
} elseif ($fail -eq 0) {
    Write-Host "  没有阻塞项，但有 $warn 条注意事项（见上）。" -ForegroundColor Yellow
} else {
    Write-Host "  有 $fail 个阻塞项必须先解决（见上红色条目），另有 $warn 条注意事项。" -ForegroundColor Red
}
Write-Host "`n把上面完整输出贴回会话，我据此判断下一步。" -ForegroundColor Cyan
