import os

# toolchains options
ARCH='arm'
CPU='cortex-m4'
CROSS_TOOL='gcc'

# bsp lib config
BSP_LIBRARY_TYPE = None

if os.getenv('RTT_CC'):
    CROSS_TOOL = os.getenv('RTT_CC')
if os.getenv('RTT_ROOT'):
    RTT_ROOT = os.getenv('RTT_ROOT')

# cross_tool provides the cross compiler
# EXEC_PATH is the compiler execute path, for example, CodeSourcery, Keil MDK, IAR
if  CROSS_TOOL == 'gcc':
    PLATFORM    = 'gcc'
    EXEC_PATH   = r'C:\Users\XXYYZZ'
elif CROSS_TOOL == 'keil':
    PLATFORM    = 'armcc'
    # 2026-09-14 修正：原值为 C:/Keil_v5（不存在），
    # 本机 Keil MDK 实际安装在 D:/keilv5（含 ARMCC 5.06u6 与 ARMCLANG V6.7）
    EXEC_PATH   = r'D:/keilv5'
elif CROSS_TOOL == 'iar':
    PLATFORM    = 'iccarm'
    EXEC_PATH   = r'C:/Program Files (x86)/IAR Systems/Embedded Workbench 8.3'

# ---------------------------------------------------------------------------
# EXEC_PATH：ARM GCC 工具链所在目录
#
# 【为什么必须写在这里，而不能只靠环境变量】
#   本项目实测（2026-09-14）：scons 会在**两个不同的进程中**各加载一次本文件。
#   第二次加载时环境变量 RTT_EXEC_PATH 已丢失（SCons 的 DefaultEnvironment
#   构造了干净环境），于是 EXEC_PATH 退回占位符 C:\Users\XXYYZZ，
#   报错 "the toolchain path (C:\Users\XXYYZZ) is not exist"。
#   因此必须把真实路径写在文件里。环境变量仍保留为可覆盖项，方便换机器。
#
# 【为什么用 10.3 而不是更新的版本】
#   工具链位置：D:\Embedded\toolchain\arm-gcc-10.3
#               GNU Arm Embedded Toolchain 10.3-2021.10 (GCC 10.3.1, newlib 4.1.0)
#
#   曾用 D:\Embedded\toolchain\arm-gcc（xPack GCC 15.2.1, newlib 4.5.0）编译失败：
#     error: 'O_DIRECTORY' undeclared          (devfs.c / dfs_file.c)
#     error: unknown type name 'clock_t'       (sys/time.h)
#     error: unknown type name 'suseconds_t'
#   根因是 newlib 4.5.0 与 RT-Thread v5.2.2 的 POSIX 兼容层存在版本代差，
#   不是配置错误。10.3-2021.10 是 RT-Thread 官方测试过的配套版本。
#   两套工具链并存，互不影响：
#     arm-gcc        GCC 15.2.1 / newlib 4.5.0   （其它项目可用）
#     arm-gcc-10.3   GCC 10.3.1 / newlib 4.1.0   ← 本项目使用
# ---------------------------------------------------------------------------
# ⚠️ 必须是 bin 目录，不能是工具链根目录！
#
# 【为什么】RT-Thread 用 tools/gcc.py 的 GetGccDefaultSearchDirs() 探测工具链：
#     gcc_cmd = os.path.join(rtconfig.EXEC_PATH, rtconfig.CC)   # CC='arm-none-eabi-gcc'
#     if not os.access(gcc_cmd, os.X_OK): return []             # 拼不出就返回空
#   若 EXEC_PATH 指向工具链根目录，拼出的是
#     <root>\arm-none-eabi-gcc        （不存在，实际在 <root>\bin\ 下）
#   → 探测返回空 → GetHeader 找不到 _newlib_version.h
#   → GetNewLibVersion() 返回 None → **newlib 后端不启用**
#   → CPPPATH 里没有 components/libc/compilers/newlib/（提供 O_DIRECTORY 等）
#   → <fcntl.h> / <time.h> 解析到裸工具链的头，于是报：
#       error: 'O_DIRECTORY' undeclared
#       error: unknown type name 'clock_t'
#       error: unknown type name 'suseconds_t'
#   （2026-09-14 本机实测：改指向 bin 后上述错误全部消失）
#
#   armcc / armclang 分支在 rtconfig.py 里自己补了 bin 目录
#   （EXEC_PATH += '/ARM/ARMCC/bin/'），GCC 分支没有，所以必须在这里写全。
# ---------------------------------------------------------------------------
_DEFAULT_EXEC_PATH = r'D:\Embedded\toolchain\arm-gcc-10.3\bin'

if os.getenv('RTT_EXEC_PATH'):
    EXEC_PATH = os.getenv('RTT_EXEC_PATH')
else:
    EXEC_PATH = _DEFAULT_EXEC_PATH

BUILD = 'debug'

if PLATFORM == 'gcc':
    # toolchains
    PREFIX = 'arm-none-eabi-'
    CC = PREFIX + 'gcc'
    AS = PREFIX + 'gcc'
    AR = PREFIX + 'ar'
    CXX = PREFIX + 'g++'
    LINK = PREFIX + 'gcc'
    TARGET_EXT = 'elf'
    SIZE = PREFIX + 'size'
    OBJDUMP = PREFIX + 'objdump'
    OBJCPY = PREFIX + 'objcopy'

    DEVICE = ' -mcpu=cortex-m4 -mthumb -mfpu=fpv4-sp-d16 -mfloat-abi=hard -ffunction-sections -fdata-sections'
    CFLAGS = DEVICE + ' -Dgcc'
    AFLAGS = ' -c' + DEVICE + ' -x assembler-with-cpp -Wa,-mimplicit-it=thumb '
    LFLAGS = DEVICE + ' -Wl,--gc-sections,-Map=rt-thread.map,-cref,-u,Reset_Handler -T board/linker_scripts/link.lds'

    CPATH = ''
    LPATH = ''

    if BUILD == 'debug':
        CFLAGS += ' -O0 -gdwarf-2 -g'
        AFLAGS += ' -gdwarf-2'
    else:
        CFLAGS += ' -O2'

    CXXFLAGS = CFLAGS 

    POST_ACTION = OBJCPY + ' -O binary $TARGET rtthread.bin\n' + SIZE + ' $TARGET \n'

elif PLATFORM == 'armcc':
    # toolchains
    CC = 'armcc'
    CXX = 'armcc'
    AS = 'armasm'
    AR = 'armar'
    LINK = 'armlink'
    TARGET_EXT = 'axf'

    DEVICE = ' --cpu Cortex-M4.fp '
    CFLAGS = '-c ' + DEVICE + ' --apcs=interwork --c99'
    AFLAGS = DEVICE + ' --apcs=interwork '
    # 2026-10-12: 前缀 r 修正 SyntaxWarning: invalid escape sequence '\l'
    # （'\l' 不是合法转义，Python 3.12 每次构建都会打印警告 —— 警告疲劳会掩盖真问题）
    LFLAGS = DEVICE + r' --scatter "board\linker_scripts\link.sct" --info sizes --info totals --info unused --info veneers --list rt-thread.map --strict'
    CFLAGS += ' -I' + EXEC_PATH + '/ARM/ARMCC/include'
    LFLAGS += ' --libpath=' + EXEC_PATH + '/ARM/ARMCC/lib'

    CFLAGS += ' -D__MICROLIB '
    AFLAGS += ' --pd "__MICROLIB SETA 1" '
    LFLAGS += ' --library_type=microlib '
    EXEC_PATH += '/ARM/ARMCC/bin/'

    if BUILD == 'debug':
        CFLAGS += ' -g -O0'
        AFLAGS += ' -g'
    else:
        CFLAGS += ' -O2'

    CXXFLAGS = CFLAGS 
    CFLAGS += ' -std=c99'

    POST_ACTION = 'fromelf --bin $TARGET --output rtthread.bin \nfromelf -z $TARGET'

elif PLATFORM == 'armclang':
    # toolchains
    CC = 'armclang'
    CXX = 'armclang'
    AS = 'armasm'
    AR = 'armar'
    LINK = 'armlink'
    TARGET_EXT = 'axf'

    DEVICE = ' --cpu Cortex-M4.fp '
    CFLAGS = ' --target=arm-arm-none-eabi -mcpu=cortex-m4 '
    CFLAGS += ' -mcpu=cortex-m4 -mfpu=fpv4-sp-d16 '
    CFLAGS += ' -mfloat-abi=hard -c -fno-rtti -funsigned-char -fshort-enums -fshort-wchar '
    CFLAGS += ' -gdwarf-3 -ffunction-sections '
    AFLAGS = DEVICE + ' --apcs=interwork '
    LFLAGS = DEVICE + ' --info sizes --info totals --info unused --info veneers '
    LFLAGS += ' --list rt-thread.map '
    LFLAGS += r' --strict --scatter "board\linker_scripts\link.sct" '
    CFLAGS += ' -I' + EXEC_PATH + '/ARM/ARMCLANG/include'
    LFLAGS += ' --libpath=' + EXEC_PATH + '/ARM/ARMCLANG/lib'

    EXEC_PATH += '/ARM/ARMCLANG/bin/'

    if BUILD == 'debug':
        CFLAGS += ' -g -O1' # armclang recommend
        AFLAGS += ' -g'
    else:
        CFLAGS += ' -O2'
        
    CXXFLAGS = CFLAGS
    CFLAGS += ' -std=c99'

    POST_ACTION = 'fromelf --bin $TARGET --output rtthread.bin \nfromelf -z $TARGET'

elif PLATFORM == 'iccarm':
    # toolchains
    CC = 'iccarm'
    CXX = 'iccarm'
    AS = 'iasmarm'
    AR = 'iarchive'
    LINK = 'ilinkarm'
    TARGET_EXT = 'out'

    DEVICE = '-Dewarm'

    CFLAGS = DEVICE
    CFLAGS += ' --diag_suppress Pa050'
    CFLAGS += ' --no_cse'
    CFLAGS += ' --no_unroll'
    CFLAGS += ' --no_inline'
    CFLAGS += ' --no_code_motion'
    CFLAGS += ' --no_tbaa'
    CFLAGS += ' --no_clustering'
    CFLAGS += ' --no_scheduling'
    CFLAGS += ' --endian=little'
    CFLAGS += ' --cpu=Cortex-M4'
    CFLAGS += ' -e'
    CFLAGS += ' --fpu=VFPv4_sp'
    CFLAGS += ' --dlib_config "' + EXEC_PATH + '/arm/INC/c/DLib_Config_Normal.h"'
    CFLAGS += ' --silent'

    AFLAGS = DEVICE
    AFLAGS += ' -s+'
    AFLAGS += ' -w+'
    AFLAGS += ' -r'
    AFLAGS += ' --cpu Cortex-M4'
    AFLAGS += ' --fpu VFPv4_sp'
    AFLAGS += ' -S'

    if BUILD == 'debug':
        CFLAGS += ' --debug'
        CFLAGS += ' -On'
    else:
        CFLAGS += ' -Oh'

    LFLAGS = ' --config "board/linker_scripts/link.icf"'
    LFLAGS += ' --entry __iar_program_start'

    CXXFLAGS = CFLAGS
    
    EXEC_PATH = EXEC_PATH + '/arm/bin/'
    POST_ACTION = 'ielftool --bin $TARGET rtthread.bin'

def dist_handle(BSP_ROOT, dist_dir):
    import sys
    cwd_path = os.getcwd()
    sys.path.append(os.path.join(os.path.dirname(BSP_ROOT), 'tools'))
    from sdk_dist import dist_do_building
    dist_do_building(BSP_ROOT, dist_dir)
