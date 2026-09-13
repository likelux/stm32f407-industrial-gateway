@echo off
setlocal EnableDelayedExpansion

:: ============================================================
::  更新系统 PATH：指向 D:\Embedded
::  【必须以管理员身份运行】
::    右键本文件 -> 以管理员身份运行
::    或在管理员 CMD 中执行本文件
::
::  作用：
::    1. 删除失效项 D:\Vs code\bin            （该目录不存在）
::    2. 删除已搬走的 D:\Vs code\date\cmake-4.2.0-rc4-windows-x86_64\bin
::    3. 加入 D:\Embedded\build-tools\cmake-4.2.0-rc4\bin
::    4. 加入 D:\Embedded\build-tools\make
::
::  安全措施：修改前把原 PATH 备份到 D:\Embedded\scripts\path-backup-*.txt
:: ============================================================

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo.
    echo [错误] 需要管理员权限。
    echo        请右键本文件，选择「以管理员身份运行」。
    echo.
    pause
    exit /b 1
)

set BACKUP_DIR=D:\Embedded\scripts
if not exist "%BACKUP_DIR%" mkdir "%BACKUP_DIR%"

echo.
echo === 1. 备份当前系统 PATH ===
for /f "tokens=2,*" %%a in ('reg query "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Environment" /v Path 2^>nul ^| findstr /i "Path"') do set "OLDPATH=%%b"
echo %OLDPATH% > "%BACKUP_DIR%\path-backup-system-before.txt"
echo     已备份到 %BACKUP_DIR%\path-backup-system-before.txt
echo.
echo     原 PATH 内容：
echo     %OLDPATH%
echo.

echo === 2. 用 PowerShell 精确替换（避免批处理字符串陷阱） ===
powershell -NoProfile -Command ^
  "$k='HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment';" ^
  "$old=(Get-ItemProperty $k -Name Path).Path;" ^
  "$sep=';';" ^
  "$parts=$old -split [regex]::Escape($sep);" ^
  "$drop=@('D:\Vs code\bin','D:\Vs code\date\cmake-4.2.0-rc4-windows-x86_64\bin');" ^
  "$kept=$parts | Where-Object { $_ -ne '' -and ($drop -notcontains $_.TrimEnd('\')) };" ^
  "$add=@('D:\Embedded\build-tools\cmake-4.2.0-rc4\bin','D:\Embedded\build-tools\make');" ^
  "$final=@(); foreach($p in $kept){ $final += $p };" ^
  "foreach($a in $add){ if($final -notcontains $a){ $final += $a } };" ^
  "$newv=($final -join $sep);" ^
  "Set-ItemProperty $k -Name Path -Value $newv;" ^
  "Write-Host '    新 PATH 已写入'"

if %errorlevel% neq 0 (
    echo.
    echo [错误] PATH 写入失败。原备份在 %BACKUP_DIR%\path-backup-system-before.txt
    echo        可用它恢复。
    pause
    exit /b 1
)

echo.
echo === 3. 结果 ===
powershell -NoProfile -Command ^
  "(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' -Name Path).Path -split ';' | Where-Object { $_ -match 'Embedded|Vs code|GIT|AI|Kits' } | ForEach-Object { '    ' + $_ }"

echo.
echo ============================================================
echo  完成。请【关闭所有终端窗口并重新打开】，PATH 才会生效。
echo.
echo  验证命令：
echo    cmake --version
echo    ninja --version
echo    call D:\Embedded\scripts\env.cmd ^&^& arm-none-eabi-gcc --version
echo ============================================================
echo.
pause
