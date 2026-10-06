@echo off
:: ============================================================
::  Generate compile_commands.json for VSCode IntelliSense
::
::  Usage:  gen-compiledb.cmd
::
::  Why: VSCode's C/C++ extension cannot guess this project's 39
::       include paths and compile defines. Without them, rtthread.h,
::       rtdevice.h, drv_gpio.h all show errors and completion fails.
::       compile_commands.json contains the exact compile command of
::       every .c file, so IntelliSense works with zero manual setup.
::
::  Output: firmware\build\compile_commands.json
::          (build\ is gitignored)
::
::  Re-run this after enabling a new peripheral in rtconfig.h
::  (SPI / LCD / FS ...) so IntelliSense picks up new paths.
::
::  [IMPORTANT] Keep this file PURE ASCII. cmd.exe parses .cmd with
::  the system ANSI codepage; UTF-8 Chinese text breaks line handling.
:: ============================================================

setlocal

set ARM_GCC_DIR=D:\Embedded\toolchain\arm-gcc-10.3\bin
set PYTHON_DIR=D:\Embedded\toolchain\python312

for %%I in ("%~dp0..") do set PROJECT_ROOT=%%~fI
set BSP_DIR=%PROJECT_ROOT%\firmware

set PYTHONUTF8=1
set RTT_EXEC_PATH=D:\Embedded\toolchain\arm-gcc-10.3
set PATH=%ARM_GCC_DIR%;%PYTHON_DIR%;%PYTHON_DIR%\Scripts;%PATH%

:: This is what makes SConstruct register the compilation_db tool
set RTT_GEN_COMPILEDB=1

if not exist "%BSP_DIR%\SConstruct" (
    echo [ERROR] BSP not found: %BSP_DIR%
    exit /b 1
)

cd /d "%BSP_DIR%"

echo ============================================================
echo  BSP    : %BSP_DIR%
echo  Output : build\compile_commands.json
echo ============================================================
echo.

"%PYTHON_DIR%\python.exe" -m SCons -j8

echo.
if errorlevel 1 (
    echo [RESULT] FAILED
    exit /b 1
)

if exist "build\compile_commands.json" (
    echo [RESULT] OK  compile_commands.json generated
    "%PYTHON_DIR%\python.exe" -c "import json,os; d=json.load(open(r'build/compile_commands.json',encoding='utf-8')); print('  entries :', len(d)); print('  size    :', os.path.getsize(r'build/compile_commands.json'), 'bytes')"
) else (
    echo [RESULT] file NOT found - check SConstruct RTT_GEN_COMPILEDB block
    exit /b 1
)

endlocal
