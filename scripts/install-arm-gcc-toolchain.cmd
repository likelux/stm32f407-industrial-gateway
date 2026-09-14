@echo off
:: ============================================================
::  安装 ARM GCC 10.3-2021.10 工具链到 D:\Embedded
::
::  用法：把 zip 放到 D:\Embedded\downloads\ 后运行本脚本
::        install-arm-gcc-toolchain.cmd
::
::  也可指定 zip 路径：
::        install-arm-gcc-toolchain.cmd "C:\某处\gcc-arm-none-eabi-10.3-2021.10-win32.zip"
:: ============================================================

setlocal EnableDelayedExpansion

set EMBED_ROOT=D:\Embedded
set DL_DIR=%EMBED_ROOT%\downloads
set DEST=%EMBED_ROOT%\toolchain\arm-gcc-10.3
set ZIPNAME=gcc-arm-none-eabi-10.3-2021.10-win32.zip
set EXPECTED_SIZE=200578763

if not "%~1"=="" (
    set ZIP=%~1
) else (
    set ZIP=%DL_DIR%\%ZIPNAME%
)

echo ============================================================
echo  安装 ARM GCC 10.3-2021.10
echo  zip   : %ZIP%
echo  目标  : %DEST%
echo ============================================================
echo.

:: ---- 检查 zip -----------------------------------------------
if not exist "%ZIP%" (
    echo [错误] 找不到 zip 文件：%ZIP%
    echo.
    echo 请先下载：
    echo   https://developer.arm.com/-/media/Files/downloads/gnu-rm/10.3-2021.10/%ZIPNAME%
    echo 或备用镜像：
    echo   https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu-rm/10.3-2021.10/%ZIPNAME%
    echo.
    exit /b 1
)

for %%A in ("%ZIP%") do set ACTUAL_SIZE=%%~zA
echo  zip 大小: %ACTUAL_SIZE% 字节
if not "%ACTUAL_SIZE%"=="%EXPECTED_SIZE%" (
    echo  [警告] 与预期大小 %EXPECTED_SIZE% 不符，可能下载不完整。
    echo         若解压失败，请重新下载。
    echo.
) else (
    echo  [OK] 大小与预期一致
)
echo.

:: ---- 检查是否已安装 -----------------------------------------
if exist "%DEST%\bin\arm-none-eabi-gcc.exe" (
    echo [跳过] 已存在：%DEST%
    "%DEST%\bin\arm-none-eabi-gcc.exe" --version 2>nul | findstr /C:"10.3" >nul
    if not errorlevel 1 (
        echo [OK] 版本已是 10.3
        goto :verify
    )
    echo [注意] 目录已存在但版本不是 10.3，将覆盖解压
)

:: ---- 解压 ---------------------------------------------------
echo [1/2] 解压中（约 1 GB，需要几分钟）...
if not exist "%DEST%" mkdir "%DEST%"

:: 先解压到临时目录（zip 内顶层是 gcc-arm-none-eabi-10.3-2021.10\）
set TMPDIR=%EMBED_ROOT%\toolchain\_extract_tmp
if exist "%TMPDIR%" rmdir /s /q "%TMPDIR%"
mkdir "%TMPDIR%"

powershell -NoProfile -Command "Expand-Archive -LiteralPath '%ZIP%' -DestinationPath '%TMPDIR%' -Force"
if errorlevel 1 (
    echo [错误] 解压失败
    exit /b 1
)

:: 把内层目录内容搬到 DEST
for /d %%D in ("%TMPDIR%\*") do (
    echo     搬迁 %%~nxD ...
    xcopy /E /I /Y /Q "%%D\*" "%DEST%\" >nul
)
rmdir /s /q "%TMPDIR%"
echo [OK] 解压完成
echo.

:verify
:: ---- 验证 ---------------------------------------------------
echo [2/2] 验证...
if not exist "%DEST%\bin\arm-none-eabi-gcc.exe" (
    echo [错误] 未找到 %DEST%\bin\arm-none-eabi-gcc.exe
    exit /b 1
)

echo.
echo  GCC 版本：
"%DEST%\bin\arm-none-eabi-gcc.exe" --version 2>&1 | findstr /C:"arm-none-eabi-gcc"
echo.
echo  newlib 版本（应为 4.1.x，这是与 RT-Thread 兼容的关键）：
for /f "tokens=3" %%V in ('findstr /C:"_NEWLIB_VERSION " "%DEST%\arm-none-eabi\include\_newlib_version.h"') do echo    %%V
echo.
echo ============================================================
echo  安装完成
echo.
echo  下一步：把 BSP 的 rtconfig.py 里 _DEFAULT_EXEC_PATH 改为
echo    %DEST%
echo  或直接运行 scripts\build-rtthread.cmd（已指向该路径）
echo ============================================================
endlocal
