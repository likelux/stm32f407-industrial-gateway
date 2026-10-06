@echo off
:: ============================================================
::  RT-Thread BSP build script
::  Board: ALIENTEK Explorer STM32F407 V3.4
::
::  Usage:  build-rtthread.cmd [target]
::     build-rtthread.cmd            build (default)
::     build-rtthread.cmd clean      clean
::     build-rtthread.cmd menuconfig run menuconfig
::
::  [IMPORTANT] This file must stay PURE ASCII.
::  cmd.exe parses .cmd files using the system ANSI codepage.
::  On a Chinese Windows that is GBK(936). UTF-8 Chinese text is
::  mis-decoded, some byte pairs swallow the CR, two lines get
::  joined, and comment lines end up being executed as commands.
::  CRLF + no BOM is NOT enough - keep it ASCII-only.
::
::  Chinese technical notes live in: docs/lessons-learned.md
:: ============================================================

setlocal

:: ---- Toolchain paths (only these two lines change on upgrade) ----
set ARM_GCC_DIR=D:\Embedded\toolchain\arm-gcc-10.3\bin
set PYTHON_DIR=D:\Embedded\toolchain\python312

:: Project paths: derive from %~dp0 (directory of this script).
:: Layout: <root>\firmware  and  <root>\external\rt-thread
for %%I in ("%~dp0..") do set PROJECT_ROOT=%%~fI
set BSP_DIR=%PROJECT_ROOT%\firmware

:: ---- Environment -------------------------------------------
:: PYTHONUTF8=1 is MANDATORY.
::   Python on a Chinese Windows defaults to cp936 and cannot read
::   the UTF-8 Kconfig files of RT-Thread:
::     UnicodeDecodeError: 'gbk' codec can't decode byte 0xb1 ...
::   PYTHONUTF8=1 forces the UTF-8 mode and fixes it.
set PYTHONUTF8=1

:: NOTE: setting RTT_EXEC_PATH alone is NOT enough.
::   scons loads rtconfig.py twice in two separate processes and
::   the environment is lost on the second load. The real path must
::   be written into rtconfig.py (_DEFAULT_EXEC_PATH). We still set
::   it here as an explicit override, for clarity.
set RTT_EXEC_PATH=D:\Embedded\toolchain\arm-gcc-10.3
set PATH=%ARM_GCC_DIR%;%PYTHON_DIR%;%PYTHON_DIR%\Scripts;%PATH%

if not exist "%ARM_GCC_DIR%\arm-none-eabi-gcc.exe" (
    echo [ERROR] toolchain not found: %ARM_GCC_DIR%\arm-none-eabi-gcc.exe
    exit /b 1
)
if not exist "%BSP_DIR%\SConstruct" (
    echo [ERROR] BSP not found: %BSP_DIR%
    exit /b 1
)

cd /d "%BSP_DIR%"

set ACTION=%1
if "%ACTION%"=="" set ACTION=build

echo ============================================================
echo  BSP       : %BSP_DIR%
echo  Toolchain : %ARM_GCC_DIR%
echo  Action    : %ACTION%
echo ============================================================
echo.

if /i "%ACTION%"=="clean" (
    "%PYTHON_DIR%\python.exe" -m SCons -c
) else if /i "%ACTION%"=="menuconfig" (
    "%PYTHON_DIR%\python.exe" "%PROJECT_ROOT%\external\rt-thread\tools\menuconfig.py"
) else (
    :: Drop __pycache__ so stale bytecode from a different environment is not reused
    if exist __pycache__ rmdir /s /q __pycache__
    "%PYTHON_DIR%\python.exe" -m SCons -j8
)

echo.
if errorlevel 1 (
    echo [RESULT] BUILD FAILED
    exit /b 1
) else (
    echo [RESULT] BUILD OK
    if exist rt-thread.elf (
        "%ARM_GCC_DIR%\arm-none-eabi-size.exe" rt-thread.elf
    )
)

:: ============================================================
::  GOTCHAS (full write-up in docs/lessons-learned.md)
::
::  [NOTE] endlocal MUST be the last line of the file. Anything
::         after it is parsed as a command by cmd.exe.
::
::  1. "the toolchain path (C:\Users\XXYYZZ) is not exist"
::     -> EXEC_PATH in rtconfig.py is still the placeholder.
::     -> EXEC_PATH must point at the toolchain *bin* directory,
::        NOT the root. tools/gcc.py GetGccDefaultSearchDirs()
::        joins EXEC_PATH with CC; if that file does not exist it
::        returns an empty list, GetNewLibVersion() returns None,
::        the newlib backend is disabled, and you get
::        'O_DIRECTORY' / 'clock_t' / 'suseconds_t' errors.
::        Correct value: D:\Embedded\toolchain\arm-gcc-10.3\bin
::     -> Setting RTT_EXEC_PATH alone does NOT work (see above).
::
::  2. UnicodeDecodeError: 'gbk' codec can't decode ...
::     -> fixed by "set PYTHONUTF8=1" (already set above)
::
::  3. "Dependency packages missing, please running 'pkgs --update'"
::     -> need CMSIS-Core / stm32f4_cmsis_driver / stm32f4_hal_driver
::        under firmware\packages\<name>-latest\ (the -latest suffix matters)
::     -> packages\ also needs an aggregating SConscript
::     -> ghproxy mirror helps in China:
::        git clone --depth 1 https://ghproxy.net/https://github.com/RT-Thread-packages/<repo>.git
::
::  4. "invalid escape sequence '\l'" in rtconfig.py
::     -> harmless Python 3.12 warning, ignore
::
::  5. Enabling CAN
::     a) "conflicting types for 'CAN_HandleTypeDef'" etc.
::        -> HAL_CAN_MODULE_ENABLED and HAL_CAN_LEGACY_MODULE_ENABLED
::           were both on. They are mutually exclusive.
::     b) "unknown type name 'CAN_FilterTypeDef'"
::        -> only legacy was on, but the driver uses the NEW API.
::        -> correct combination:
::             #define HAL_CAN_MODULE_ENABLED              (on)
::             /* #define HAL_CAN_LEGACY_MODULE_ENABLED */ (off)
::        -> the SConscript tells you which one is compiled:
::             if GetDepend(['RT_USING_CAN']):
::                 src += [... 'stm32f4xx_hal_can.c']
::        -> lesson: a file existing in Src\Legacy\ does NOT mean it
::           gets compiled - check the src += in SConscript.
::
::  6. Keil file list rots independently of GCC
::     -> GCC collects sources via SConscript Glob(); Keil uses a
::        hand-maintained <File> list in project.uvprojx.
::     -> Every macro you switch on in rtconfig.h (RT_USING_CAN,
::        BSP_USING_SPI, BSP_USING_ONBOARD_LCD, ...) pulls in files
::        that GCC picks up automatically and Keil does NOT.
::     -> Symptoms after enabling a peripheral: silently nothing
::        happens, or "unknown type name", or L6218E undefined symbol.
::     -> Fix: re-generate instead of hand-editing:
::          python -m SCons --target=mdk5
::        then re-check Options for Target - Utilities - Use Debug Driver.
:: ============================================================

endlocal
