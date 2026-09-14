# W0 步骤 1：工具链自检
# 用法：powershell -ExecutionPolicy Bypass -File "D:\Gateway\gateway\scripts\w0-check-toolchain.ps1"
#
# 作用：一次性查清所有依赖是否就绪，并识别 Microsoft Store 的 Python 占位符陷阱。
# 注意：项目已于 2026-09-14 由 C:\Users\13217\新建文件夹\项目\gateway 迁至 D:\Gateway\gateway

$ErrorActionPreference = 'Continue'
$fail = 0
$warn = 0

function Say-OK   ($m) { Write-Host "  [OK]   $m" -ForegroundColor Green }
function Say-Fail ($m) { Write-Host "  [缺失] $m" -ForegroundColor Red;   $script:fail++ }
function Say-Warn ($m) { Write-Host "  [注意] $m" -ForegroundColor Yellow; $script:warn++ }
function Section  ($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }

# ─────────────────────────────────────────────────────────────
Section "1. Python（最容易踩坑的一项）"

# 归集后的 Python（2026-09-13 安装）
$knownPython = "D:\Embedded\toolchain\python312\python.exe"

# 先解析出可靠的解释器路径，供后续所有检测复用
$py = Get-Command python -ErrorAction SilentlyContinue
$pyExe = if (Test-Path $knownPython) { $knownPython }
         elseif ($py -and $py.Source -notlike "*WindowsApps*") { $py.Source }
         else { "python" }

if (Test-Path $knownPython) {
    Say-OK "已安装归集版 Python：$knownPython"
} else {
    Say-Warn "未找到 $knownPython（若你用了别的安装路径，可忽略）"
}

$storeStub = "C:\Users\13217\AppData\Local\Microsoft\WindowsApps\python.exe"
if (Test-Path $storeStub) {
    $len = (Get-Item $storeStub).Length
    if ($len -eq 0) {
        Say-Warn "存在 Store 占位符（0 字节）：$storeStub"
        Say-Warn "若 python 解析到该路径会静默打开应用商店而不报错。"
        Say-Warn "处理：设置 > 应用 > 高级应用设置 > 应用执行别名，关闭 python.exe / python3.exe"
    } else {
        Say-OK "Store 路径下的 python.exe 非占位符（$len 字节）"
    }
}

if ($py -and $py.Source -like "*WindowsApps*") {
    Say-Warn "当前终端里 python 仍解析到 Store 路径：$($py.Source)"
    Say-Warn "本进程沿用的是旧 PATH。新开终端后应解析到 D:\Embedded\toolchain\python312"
}

# 用解析出的可靠解释器做版本校验（不依赖裸 python）
$v = & $pyExe --version 2>&1 | Out-String
if ($v -match "Python 3\.(\d+)") {
    $minor = [int]$Matches[1]
    if ($minor -ge 8) { Say-OK "Python 版本 -> $($v.Trim())  （解释器：$pyExe）" }
    else { Say-Fail "Python 版本过旧（需要 3.8+，建议 3.12）：$($v.Trim())" }
} else {
    Say-Fail "无法确定 Python 版本：$($v.Trim())"
}

$pip = & $pyExe -m pip --version 2>&1 | Out-String
if ($LASTEXITCODE -eq 0 -and $pip -match "pip") { Say-OK "pip -> $($pip.Trim())" }
else { Say-Fail "python -m pip 不可用（用的解释器：$pyExe）" }

# ─────────────────────────────────────────────────────────────
Section "2. scons（RT-Thread 的构建工具）"

$sconsExe = "D:\Embedded\toolchain\python312\Scripts\scons.exe"
$scons = Get-Command scons -ErrorAction SilentlyContinue
if (-not $scons -and (Test-Path $sconsExe)) { $scons = Get-Item $sconsExe }

if ($scons) {
    $sconsPath = if ($scons.Source) { $scons.Source } else { $scons.FullName }
    $sv = & $sconsPath --version 2>&1 | Out-String
    Say-OK "scons -> $sconsPath"
    ($sv -split "`n" | Where-Object { $_ -match "SCons" } | Select-Object -First 1) | ForEach-Object { Write-Host "         $($_.Trim())" }
    if (-not (Get-Command scons -ErrorAction SilentlyContinue)) {
        Say-Warn "scons 不在 PATH 中，但存在于 $sconsExe —— 新终端里应该能用"
    }
} else {
    Say-Fail "未安装 scons。安装：$pyExe -m pip install -i https://pypi.tuna.tsinghua.edu.cn/simple scons"
}

# ─────────────────────────────────────────────────────────────
Section "3. ARM 交叉编译工具链（二选一即可）"

$gccKnown = "D:\Embedded\toolchain\arm-gcc\bin\arm-none-eabi-gcc.exe"
$gcc = Get-Command arm-none-eabi-gcc -ErrorAction SilentlyContinue
if (-not $gcc -and (Test-Path $gccKnown)) { $gcc = Get-Item $gccKnown }

if ($gcc) {
    $gccPath = if ($gcc.Source) { $gcc.Source } else { $gcc.FullName }
    $gv = & $gccPath --version 2>&1 | Select-Object -First 1
    Say-OK "arm-none-eabi-gcc -> $gccPath"
    Write-Host "         $gv"
    if (-not (Get-Command arm-none-eabi-gcc -ErrorAction SilentlyContinue)) {
        Say-Warn "arm-none-eabi-gcc 不在 PATH 中 —— 新终端里先跑 call D:\Embedded\scripts\env.cmd"
    }
} else {
    Say-Fail "未找到 arm-none-eabi-gcc（应位于 D:\Embedded\toolchain\arm-gcc\bin）"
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

# 命令行烧录工具（openocd 已归集到 D:\Embedded）
$pyocd  = Get-Command pyocd  -ErrorAction SilentlyContinue
$openocd = Get-Command openocd -ErrorAction SilentlyContinue
$stm32cp = Get-Command STM32_Programmer_CLI -ErrorAction SilentlyContinue

$openocdKnown = "D:\Embedded\debugger\openocd\bin\openocd.exe"
$openocdFound = $null
if ($openocd) { $openocdFound = $openocd.Source }
elseif (Test-Path $openocdKnown) { $openocdFound = $openocdKnown }

if ($pyocd)  { Say-OK "pyocd -> $($pyocd.Source)" }
if ($openocdFound) {
    Say-OK "openocd -> $openocdFound"
    $ocfg = "D:\Embedded\debugger\openocd\openocd\scripts\target\stm32f4x.cfg"
    if (Test-Path $ocfg) { Say-OK "F407 目标脚本 -> $ocfg" } else { Say-Warn "缺少 stm32f4x.cfg" }
    if (-not $openocd) { Say-Warn "openocd 不在当前 PATH —— 新终端里先跑 call D:\Embedded\scripts\env.cmd" }
}
if ($stm32cp) { Say-OK "STM32_Programmer_CLI -> $($stm32cp.Source)" }
if (-not ($pyocd -or $openocdFound -or $stm32cp)) {
    Say-Fail "没有任何命令行烧录工具"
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
