# ============================================================
#  修正系统 PATH（以管理员身份运行）
#
#  作用：
#    1. 删除失效项 D:\Vs code\bin
#       （该目录从来不存在，一直挂在 PATH 里）
#    2. 删除已搬走的 D:\Vs code\date\cmake-4.2.0-rc4-windows-x86_64\bin
#       （CMake 已归集到 D:\Embedded\build-tools\cmake-4.2.0-rc4）
#    3. 加入 D:\Embedded\build-tools\cmake-4.2.0-rc4\bin
#    4. 加入 D:\Embedded\build-tools\make
#
#  安全措施：修改前把原 PATH 备份
# ============================================================

$ErrorActionPreference = 'Stop'

$log = "D:\Embedded\scripts\fix-path.log"
function Log($m) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $m"
    Write-Host $line
    Add-Content -Path $log -Value $line -Encoding UTF8
}
Set-Content -Path $log -Value "=== 系统 PATH 修正日志 ===" -Encoding UTF8

try {
    # ── 确认是管理员 ──────────────────────────────────────────
    $isAdmin = ([Security.Principal.WindowsPrincipal] `
                [Security.Principal.WindowsIdentity]::GetCurrent()
               ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        Log "[错误] 不是以管理员身份运行，退出。"
        exit 1
    }
    Log "[OK] 已获得管理员权限"

    $key = "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment"
    $old = (Get-ItemProperty $key -Name Path).Path
    Log "[信息] 当前系统 PATH 共 $((($old -split ';') | Where-Object { $_ }).Count) 项"

    # ── 备份 ──────────────────────────────────────────────────
    $bakDir = "D:\Embedded\scripts"
    New-Item -ItemType Directory -Force -Path $bakDir | Out-Null
    $bak = Join-Path $bakDir "path-backup-system-before.txt"
    Set-Content -Path $bak -Value $old -Encoding UTF8
    Log "[OK] 已备份到 $bak"

    # ── 要删除 / 要新增 ───────────────────────────────────────
    $drop = @(
        'D:\Vs code\bin',
        'D:\Vs code\date\cmake-4.2.0-rc4-windows-x86_64\bin'
    )
    $add = @(
        'D:\Embedded\build-tools\cmake-4.2.0-rc4\bin',
        'D:\Embedded\build-tools\make'
    )

    # ── 重建 PATH ─────────────────────────────────────────────
    $parts = $old -split ';' | Where-Object { $_ -ne '' }
    $kept  = @()
    foreach ($p in $parts) {
        $norm = $p.TrimEnd('\')
        if ($drop -contains $norm) {
            Log "[删除] $p"
        } elseif ($kept -contains $p) {
            Log "[去重] $p"
        } else {
            $kept += $p
        }
    }

    $final = @($kept)
    foreach ($a in $add) {
        if ($final -notcontains $a) {
            if (Test-Path $a) {
                $final += $a
                Log "[新增] $a"
            } else {
                Log "[跳过] $a 不存在，未加入"
            }
        } else {
            Log "[已存在] $a"
        }
    }

    $new = ($final -join ';')
    Set-ItemProperty $key -Name Path -Value $new
    Log "[OK] 新 PATH 已写入注册表"

    # ── 结果 ──────────────────────────────────────────────────
    Log ""
    Log "=== 新 PATH 中的开发工具相关项 ==="
    foreach ($p in $final) {
        if ($p -match 'Embedded|Vs code|GIT|AI|Kits|mingw|cmake') {
            $mark = if (Test-Path $p) { "[存在]" } else { "[失效]" }
            Log "  $mark $p"
        }
    }

    Log ""
    Log "[完成] 请关闭所有终端窗口后重新打开，PATH 才会生效。"
    exit 0

} catch {
    Log "[异常] $($_.Exception.Message)"
    exit 2
}
