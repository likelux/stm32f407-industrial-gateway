@echo off
:: ============================================================
::  RT-Thread BSP 编译脚本（正点原子探索者 STM32F407，V3.4）
::
::  用法：  build-rtthread.cmd [目标]
::     build-rtthread.cmd           编译
::     build-rtthread.cmd clean     清理
::     build-rtthread.cmd menuconfig 配置
::
::  本脚本固化了首次编译踩过的全部坑，见文件末尾「踩坑记录」
:: ============================================================

setlocal

:: ---- 工具链配置（换版本只改这两行）------------------------
set ARM_GCC_DIR=D:\Embedded\toolchain\arm-gcc-10.3\bin
set PYTHON_DIR=D:\Embedded\toolchain\python312

:: 工程路径：用 %~dp0 推导（%~dp0 = 本脚本所在目录）
:: 2026-09-14 方案 2 重构：固件工程已由
::   external\rt-thread\bsp\stm32\stm32f407-atk-explorer
:: 上移到 project\firmware\，便于代码纳入 git 管理
for %%I in ("%~dp0..") do set PROJECT_ROOT=%%~fI
set BSP_DIR=%PROJECT_ROOT%\firmware

:: ---- 环境变量 ----------------------------------------------
:: 注意：RTT_EXEC_PATH 单独设置**不足以**生效！
::   scons 会在两个进程中各加载一次 rtconfig.py，第二次时环境变量已丢失。
::   因此真实路径必须写进 rtconfig.py 的 _DEFAULT_EXEC_PATH。
::   这里设置它只是作为显式覆盖，图个清楚。
set RTT_EXEC_PATH=D:\Embedded\toolchain\arm-gcc-10.3
set PATH=%ARM_GCC_DIR%;%PYTHON_DIR%;%PYTHON_DIR%\Scripts;%PATH%

if not exist "%ARM_GCC_DIR%\arm-none-eabi-gcc.exe" (
    echo [错误] 未找到工具链：%ARM_GCC_DIR%\arm-none-eabi-gcc.exe
    exit /b 1
)
if not exist "%BSP_DIR%\SConstruct" (
    echo [错误] 未找到 BSP：%BSP_DIR%
    exit /b 1
)

cd /d "%BSP_DIR%"

set ACTION=%1
if "%ACTION%"=="" set ACTION=build

echo ============================================================
echo  BSP    : %BSP_DIR%
echo  工具链 : %ARM_GCC_DIR%
echo  动作   : %ACTION%
echo ============================================================
echo.

if /i "%ACTION%"=="clean" (
    "%PYTHON_DIR%\python.exe" -m SCons -c
) else if /i "%ACTION%"=="menuconfig" (
    "%PYTHON_DIR%\python.exe" ..\..\..\tools\menuconfig.py
) else (
    :: 清掉 __pycache__，避免加载到环境变量不同的旧字节码
    if exist __pycache__ rmdir /s /q __pycache__
    "%PYTHON_DIR%\python.exe" -m SCons -j8
)

echo.
if errorlevel 1 (
    echo [结果] 编译失败
    exit /b 1
) else (
    echo [结果] 编译成功
    if exist rt-thread.elf (
        "%ARM_GCC_DIR%\arm-none-eabi-size.exe" rt-thread.elf
    )
)
endlocal

:: ============================================================
::  踩坑记录（2026-09-14 首次编译实录）
::
:: 1. 工具链路径报错 "the toolchain path (C:\Users\XXYYZZ) is not exist"
::    → rtconfig.py 里的 EXEC_PATH 是占位符。
::    → 只设 RTT_EXEC_PATH 环境变量无效：scons 分两个进程加载 rtconfig.py，
::      第二次环境变量丢失。必须写进 rtconfig.py。
::
:: 2. "Dependency packages missing, please running 'pkgs --update'"
::    → 缺 3 个包：CMSIS-Core / stm32f4_cmsis_driver / stm32f4_hal_driver
::    → 需放在 bsp\packages\<名字>-latest\ 下（目录名必须带 -latest 后缀）
::    → 且 packages\ 目录下必须有聚合 SConscript，否则包不会被加入编译
::    → 国内可用 ghproxy 代理拉取：
::       git clone --depth 1 https://ghproxy.net/https://github.com/RT-Thread-packages/<repo>.git
::
:: 3. "error: 'O_DIRECTORY' undeclared"（devfs.c / dfs_file.c）
::    → GCC 15 的 newlib 4.5.0 不定义 O_DIRECTORY，
::      而 RT-Thread v5.2.2 的 POSIX 层依赖它。
::    → 根因是工具链版本代差，不是配置错误。
::    → 正解：用 RT-Thread 官方测试过的 GCC 10.3-2021.10（newlib 4.1.x）。
::
:: 4. "error: unknown type name 'clock_t'" / 'suseconds_t'
::    → 同上，newlib 版本代差。换工具链即解决。
::
:: 5. warning: invalid escape sequence '\l'（rtconfig.py:92）
::    → Python 3.12 更严格的转义警告，无害，可忽略。
:: ============================================================
