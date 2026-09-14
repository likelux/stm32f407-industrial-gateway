@echo off
:: OpenOCD ?????ST-Link + STM32F407?
setlocal
set OCD=D:\Embedded\debugger\openocd\bin\openocd.exe
set SCRIPTS=D:\Embedded\debugger\openocd\openocd\scripts
for %%I in ("%~dp0..") do set PROJ=%%~fI
set ELF=%PROJ%\firmware\rt-thread.elf

if not exist "%ELF%" ( echo [??] ??? %ELF% & exit /b 1 )

echo ?? %ELF% ...
"%OCD%" -f "%SCRIPTS%\interface\stlink-dap.cfg" -f "%SCRIPTS%\target\stm32f4x.cfg" ^
  -c "program %ELF% verify reset exit"
echo ???: %errorlevel%
endlocal
