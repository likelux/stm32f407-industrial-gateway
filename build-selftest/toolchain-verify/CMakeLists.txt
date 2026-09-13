# 工具链验证工程：证明 arm-gcc + cmake + ninja 在本机可完成 STM32F407 完整构建
# 这**不是**固件，只是链路验证。真正的固件在 firmware\ 下（W1 起）。

cmake_minimum_required(VERSION 3.20)

project(toolchain_verify C ASM)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

add_executable(toolchain_verify.elf
    src/main.c
    src/startup.s
)

target_link_options(toolchain_verify.elf PRIVATE
    -T${CMAKE_CURRENT_SOURCE_DIR}/stm32f407zg.ld
)

# 产物：elf / bin / hex + 尺寸报告 + 反汇编（供核对）
#
# ⚠️ 必须用**相对路径** + WORKING_DIRECTORY（本机实测，2026-09-13）：
#     若把含中文的绝对路径传给 objcopy/objdump，会报
#       objcopy: C:/.../????Ŀ¼/...: No such file or directory
#     原因：objcopy 按 936 代码页把路径转字节，非 ASCII 字符丢失。
#     相对路径不经过该转换，可正常工作。
add_custom_command(TARGET toolchain_verify.elf POST_BUILD
    COMMAND ${CMAKE_OBJCOPY} -O binary toolchain_verify.elf toolchain_verify.bin
    COMMAND ${CMAKE_OBJCOPY} -O ihex   toolchain_verify.elf toolchain_verify.hex
    COMMAND ${CMAKE_SIZE}   toolchain_verify.elf
    COMMAND ${CMAKE_OBJDUMP} -h toolchain_verify.elf > sections.txt
    WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}
    COMMENT "生成 bin/hex/sections.txt 并打印尺寸（相对路径）"
)
