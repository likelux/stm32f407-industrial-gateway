# =============================================================================
#  STM32F407ZGT6 (Cortex-M4F) 交叉编译工具链配置
#  正点原子探索者 · 工业采集网关项目
#
#  用法：
#    cmake -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=cmake/arm-none-eabi-toolchain.cmake
#    cmake --build build
#
#  ⚠️ 两个关键变量缺一不可（本机实测验证，2026-09-13）：
#     见下方 has_required_flags 注释
# =============================================================================

set(CMAKE_SYSTEM_NAME      Generic)   # 必须！否则 CMake 按 Windows 主机链接 kernel32
set(CMAKE_SYSTEM_PROCESSOR arm)

# ── 关键：CMake 默认会编译并链接一个可执行测试程序，裸机环境缺 _exit/_close 等
#         syscall 桩，链接必失败（undefined reference to `_exit'）。
#         STATIC_LIBRARY 让探测只编译不链接，规避此问题。
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)

# ── 工具链路径 ──────────────────────────────────────────────────────────────
#  解析优先级：
#    1) -DARM_GCC_BIN=<path>          显式指定
#    2) 环境变量 EMBEDDED_ARM_GCC_BIN  显式指定
#    3) 环境变量 STM32_TOOLS           （D:\Embedded\scripts\env.cmd 会设置）
#    4) 自动探测常见位置
#    5) 交给 PATH 查找
#  工具链已于 2026-09-13 归集到 D:\Embedded\toolchain\arm-gcc

set(_arm_candidates "")

if(ARM_GCC_BIN)
    list(APPEND _arm_candidates "${ARM_GCC_BIN}")
endif()
if(DEFINED ENV{EMBEDDED_ARM_GCC_BIN})
    list(APPEND _arm_candidates "$ENV{EMBEDDED_ARM_GCC_BIN}")
endif()
if(DEFINED ENV{STM32_TOOLS})
    list(APPEND _arm_candidates "$ENV{STM32_TOOLS}/toolchain/arm-gcc/bin")
    list(APPEND _arm_candidates "$ENV{STM32_TOOLS}/arm-gcc/bin")
endif()
list(APPEND _arm_candidates
    "D:/Embedded/toolchain/arm-gcc/bin"
    "C:/Program Files (x86)/Arm GNU Toolchain arm-none-eabi/13.2 Rel1/bin"
    "C:/Program Files/GNU Arm Embedded Toolchain/10 2021.10/bin"
)

set(_arm_bin "")
foreach(_cand IN LISTS _arm_candidates)
    if(EXISTS "${_cand}/arm-none-eabi-gcc.exe")
        set(_arm_bin "${_cand}")
        break()
    endif()
endforeach()

if(NOT _arm_bin)
    # 都没有则只给文件名，交给 CMake 从 PATH 里找
    message(STATUS "arm-none-eabi-gcc 未在已知位置找到，将尝试从 PATH 查找")
    set(CMAKE_C_COMPILER   arm-none-eabi-gcc)
    set(CMAKE_ASM_COMPILER arm-none-eabi-gcc)
    set(CMAKE_OBJCOPY arm-none-eabi-objcopy CACHE FILEPATH "")
    set(CMAKE_SIZE    arm-none-eabi-size    CACHE FILEPATH "")
    set(CMAKE_AR      arm-none-eabi-ar      CACHE FILEPATH "")
    set(CMAKE_OBJDUMP arm-none-eabi-objdump CACHE FILEPATH "")
    return()
endif()

message(STATUS "使用 ARM 工具链: ${_arm_bin}")

set(CMAKE_C_COMPILER   "${_arm_bin}/arm-none-eabi-gcc.exe")
set(CMAKE_ASM_COMPILER "${_arm_bin}/arm-none-eabi-gcc.exe")
set(CMAKE_CXX_COMPILER "${_arm_bin}/arm-none-eabi-g++.exe")

set(CMAKE_OBJCOPY "${_arm_bin}/arm-none-eabi-objcopy.exe" CACHE FILEPATH "")
set(CMAKE_SIZE    "${_arm_bin}/arm-none-eabi-size.exe"    CACHE FILEPATH "")
set(CMAKE_AR      "${_arm_bin}/arm-none-eabi-ar.exe"      CACHE FILEPATH "")
set(CMAKE_OBJDUMP "${_arm_bin}/arm-none-eabi-objdump.exe" CACHE FILEPATH "")

# ── STM32F407ZGT6 目标架构 flags ────────────────────────────────────────────
#   Cortex-M4 + Thumb-2 + 单精度 FPU + 硬浮点 ABI（F407 有 FPU，必须开）
#  ⚠️ 必须写成单行字符串：多参数 set() 会生成分号分隔的 CMake 列表，
#     而分号会被原样传给 gcc，报错 "unrecognized -mcpu target: cortex-m4;-mthumb;..."
set(TARGET_CPU_FLAGS "-mcpu=cortex-m4 -mthumb -mfpu=fpv4-sp-d16 -mfloat-abi=hard")

# ── 内存布局（STM32F407ZGT6：1MB Flash / 192KB RAM）─────────────────────────
#   注意：RAM 起始 0x20000000，另有 64KB CCM RAM 在 0x10000000（本项目暂不使用）
set(TARGET_FLASH_ORIGIN 0x08000000)
set(TARGET_FLASH_LENGTH 0x00100000)
set(TARGET_RAM_ORIGIN   0x20000000)
set(TARGET_RAM_LENGTH   0x00030000)

# ── 编译选项 ────────────────────────────────────────────────────────────────
set(CMAKE_C_FLAGS_INIT
    "${TARGET_CPU_FLAGS} -Wall -Wextra -ffunction-sections -fdata-sections -fno-common"
)
set(CMAKE_ASM_FLAGS_INIT
    "${TARGET_CPU_FLAGS} -x assembler-with-cpp"
)
set(CMAKE_EXE_LINKER_FLAGS_INIT
    "${TARGET_CPU_FLAGS} -Wl,--gc-sections -Wl,-Map=output.map -nostartfiles -specs=nano.specs -specs=nosys.specs"
)

# ── 查找规则：只在工具链内找库和头文件 ──────────────────────────────────────
set(CMAKE_FIND_ROOT_PATH "${_arm_bin}/..")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)

# ── 自检：确认关键变量在生效（出错时报清晰原因，而不是诡异的链接错误）──────
if(NOT CMAKE_SYSTEM_NAME STREQUAL "Generic")
    message(FATAL_ERROR
        "CMAKE_SYSTEM_NAME 必须是 Generic。\n"
        "否则 CMake 会把 ARM 编译器当 Windows 编译器，尝试链接 kernel32/user32，\n"
        "报错 unrecognized option '--major-image-version'。")
endif()

if(NOT CMAKE_TRY_COMPILE_TARGET_TYPE STREQUAL "STATIC_LIBRARY")
    message(FATAL_ERROR
        "CMAKE_TRY_COMPILE_TARGET_TYPE 必须是 STATIC_LIBRARY。\n"
        "否则编译器探测阶段的测试程序会因缺少 _exit/_close/_read 等 syscall 桩而链接失败。")
endif()
