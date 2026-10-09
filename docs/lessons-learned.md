# 踩坑记录与工程经验

> 项目：探索者 STM32F407 工业采集网关（RT-Thread + CANopenNode）
> 记录期：2026-09-13 ~ 2026-09-14（W0 阶段）
>
> **每条格式**：现象 → 根因 → 解法 → **下个项目怎么避免**
>
> 最后一条类别（§12）是**判断失误复盘**，包括 AI 助手自己的两次错误判断。
> 这部分比技术细节更值钱 —— **技术细节会过时，判断方法不会。**

---

## 1. 中文路径导致的工具链故障

### 现象

| 工具 | 现象 |
|---|---|
| CMake | 构建目录含中文 → **直接崩溃**，退出码 `-1073740791` (`0xC0000409`)，**零报错输出** |
| `arm-none-eabi-objcopy` / `objdump` | 传入中文**绝对路径** → 按 936 代码页转字节 → 路径乱码 `No such file or directory` |
| GCC / scons | ✅ 正常，能工作 |

### 根因

- CMake 崩溃点在**编译器探测阶段**的临时文件路径处理
- `objcopy` 家族对非 ASCII 绝对路径的处理按系统代码页转换，字符丢失

### 解法

| 对策 | 说明 |
|---|---|
| **构建目录必须纯 ASCII** | 统一用 `D:\Embedded\build\<工程名>` |
| objcopy 用**相对路径** + `WORKING_DIRECTORY` | 不传中文绝对路径 |
| **根解：整个项目移到纯 ASCII 路径** | 最终把项目从 `C:\Users\13217\新建文件夹\项目\gateway` 移到 `D:\Gateway\gateway` |

### 下个项目怎么避免

> **项目一开始就建在纯 ASCII 路径下。** 不要用中文目录名，哪怕只是"新建文件夹"。
> 这不是洁癖 —— 是 CMake、objcopy 这类工具的真实限制，而且**报错信息为 0**，排查成本极高。

---

## 2. Windows PowerShell 5.1 解析 UTF-8 脚本的假错误

### 现象

`.ps1` 脚本校验时报 4 个语法错误，**但报错行本身完全正确**：

```
L23  C45: The output stream for this command is already redirected.
L123 C88: The string is missing the terminator: '.
L116 C8:  Missing closing '}' in statement block or type definition.
L83  C12: Missing closing '}' in statement block or type definition.
```

报告的行 `L123` 实际内容是 `if (Test-Path $bf) {` —— 完全合法。**照着报错行改会浪费大量时间。**

### 根因

Windows PowerShell 5.1（本机 5.1.26100.9444）**无法正确解析「LF 行尾 + 无 BOM 的 UTF-8」脚本**。

对照实验（同一份内容）：

| 条件 | 解析结果 |
|---|---|
| LF 行尾 + 无 BOM | ❌ 4 个假错误 |
| **CRLF + UTF-8 BOM** | ✅ 零错误 |

### 解法

```powershell
# 写脚本时必须这样
[System.IO.File]::WriteAllText($path, $text, [System.Text.UTF8Encoding]::new($true))  # BOM=true
$text = $text -replace "`r`n","`n" -replace "(?<!`r)`n","`r`n"                          # 统一 CRLF

# 改完必须校验，不能靠肉眼
$e = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$e)
if ($e.Count) { $e | ForEach-Object { "L$($_.Extent.StartLineNumber): $($_.Message)" } } else { "OK" }
```

### 下个项目怎么避免

> **规则**：`.ps1` 必须 **CRLF + UTF-8 BOM**；`.cmd` 必须 **CRLF 但无 BOM**（BOM 会被当命令字符）。
> 用 `.gitattributes` 固定：`*.ps1 text eol=crlf`。
> **任何编辑器/工具改写脚本后，都要重跑一次 `ParseFile` 校验。**

**本项目踩了两次** —— 第二次是编辑脚本时被工具自动去掉了 BOM。

---

## 3. Python 3.12 的 GBK 默认编码破坏 scons

### 现象

```
UnicodeDecodeError: 'gbk' codec can't decode byte 0xb1 in position 1082: illegal multibyte sequence
    objs = PrepareBuilding(env, RTT_ROOT, has_libcpu=False)
```

### 根因

中文 Windows 下 Python 3.12 的默认文件编码是 **GBK (cp936)**：

```
stdout: gbk
getpreferredencoding: cp936
filesystem: utf-8
```

而 RT-Thread 的 `Kconfig` 等文件含 **UTF-8 中文注释** → 读取失败。

### 解法

```powershell
$env:PYTHONUTF8 = "1"      # 强制 Python 用 UTF-8 模式
```

验证：`getpreferredencoding` 从 `cp936` 变成 `utf-8`，错误消失。

### 下个项目怎么避免

> **在任何中文 Windows 上跑 Python 脚本（尤其 scons/CMake 生成器），先 `set PYTHONUTF8=1`。**
> 更好的做法是写进 `env.cmd`，让所有会话默认带上。

---

## 4. SCons 不提供 `__file__`

### 现象

在 `SConstruct` 里用 `os.path.dirname(os.path.abspath(__file__))` 推导路径：

```
NameError: name '__file__' is not defined
```

### 根因

**SCons 执行 `SConstruct` 的方式与普通 Python 脚本不同，不注入 `__file__`。**

### 解法

```python
_here = os.getcwd()        # scons 在工程目录下执行，等价于 SConstruct 所在目录
```

或用 `ARGUMENTS.get('...')` 从命令行传入。

### 下个项目怎么避免

> 写 `SConstruct` / `SConscript` 时，**只能用 `os.getcwd()`、`GetCurrentDir()` 或环境变量**，
> 不要用 `__file__`。

---

## 5. SCons 分两个进程加载 `rtconfig.py`，环境变量会丢

### 现象

```
Error: the toolchain path (C:\Users\XXYYZZ) is not exist, please check 'EXEC_PATH' in path or rtconfig.py.
```

设置了 `RTT_EXEC_PATH` 环境变量，`rtconfig.py` 里也写了 `os.getenv('RTT_EXEC_PATH')` 覆盖逻辑，
**但报错仍是占位符路径**。

### 定位过程

在 `rtconfig.py` 里插临时打印，跑一次 scons：

```
[rtconfig probe] RTT_EXEC_PATH = 'D:\\Embedded\\toolchain\\arm-gcc'   ← 第一次加载，正常
[rtconfig probe] EXEC_PATH     = 'D:\\Embedded\\toolchain\\arm-gcc'
[rtconfig probe] RTT_EXEC_PATH = None                                  ← 第二次加载，丢了！
[rtconfig probe] EXEC_PATH     = 'C:\\Users\\XXYYZZ'
```

**同一个文件被加载了两次，第二次环境变量已丢失**（SCons 的 `DefaultEnvironment(tools=[])` 构造了干净环境）。

### 解法

**把真实路径直接写进 `rtconfig.py`**，环境变量只作为可选覆盖：

```python
_DEFAULT_EXEC_PATH = r'D:\Embedded\toolchain\arm-gcc-10.3\bin'

if os.getenv('RTT_EXEC_PATH'):
    EXEC_PATH = os.getenv('RTT_EXEC_PATH')
else:
    EXEC_PATH = _DEFAULT_EXEC_PATH
```

### 下个项目怎么避免

> **RT-Thread 的 GCC 工具链路径必须写在 `rtconfig.py` 里**，不要指望环境变量。
> 环境变量可作为换机器时的覆盖手段，但不能是唯一来源。

---

## 6. `EXEC_PATH` 少了 `\bin` —— 本阶段**最隐蔽**的坑

### 现象

```
error: 'O_DIRECTORY' undeclared (first use in this function); did you mean 'FT_DIRECTORY'?
error: unknown type name 'clock_t'; did you mean '_flock_t'?
error: unknown type name 'suseconds_t'
```

出现在 `devfs.c`、`dfs_file.c`、`dfs_fs.c`、`dfs_posix.c`、`sys/time.h` 等处。

### 根因链（7 层）

```
rtconfig.py: EXEC_PATH = 'D:\...\arm-gcc-10.3'          ← 少了 \bin
        ↓
tools/gcc.py GetGccDefaultSearchDirs():
    gcc_cmd = os.path.join(EXEC_PATH, CC)
            = 'D:\...\arm-gcc-10.3\arm-none-eabi-gcc'   ← 该文件不存在
    if not os.access(gcc_cmd, os.X_OK): return []        ← 返回空列表
        ↓
GetHeader() 搜不到 _newlib_version.h
        ↓
GetNewLibVersion() 返回 None
        ↓
newlib 后端【不启用】→ CPPPATH 里没有 components/libc/compilers/newlib/
        ↓
<fcntl.h> / <time.h> 解析到【裸工具链的头】（缺 O_DIRECTORY、clock_t 等）
        ↓
编译报错
```

### 关键证据

修复前 vs 修复后：

| | `EXEC_PATH` | `GetNewLibVersion()` |
|---|---|---|
| 修复前 | `...\arm-gcc-10.3` | `None` |
| **修复后** | `...\arm-gcc-10.3\bin` | **`'4.1.0'`** |

### 解法

```python
# rtconfig.py
_DEFAULT_EXEC_PATH = r'D:\Embedded\toolchain\arm-gcc-10.3\bin'   # 必须带 \bin
```

**注意 `armcc` / `armclang` 分支在 `rtconfig.py` 里自己补了 bin 目录**
（`EXEC_PATH += '/ARM/ARMCC/bin/'`），**GCC 分支没有**，所以必须写全。

### 下个项目怎么避免

> **`EXEC_PATH` 指向工具链的 `bin` 目录，不是根目录。**
> 判断方法：`EXEC_PATH + rtconfig.PREFIX + 'gcc'` 必须是一个**真实存在的可执行文件**。
> 配置完立刻验证：
> ```
> python -c "import rtconfig; import os; print(os.path.exists(os.path.join(rtconfig.EXEC_PATH, rtconfig.CC)))"
> ```

---

## 7. RT-Thread 依赖包必须手动补齐（含聚合脚本）

### 现象

```
===============================================================================
Dependency packages missing, please running 'pkgs --update'...
===============================================================================
```

### 根因

`SConstruct` 里有 `bsp_pkg_check()`，检查三个目录存在：

```
packages/CMSIS-Core-latest
packages/stm32f4_cmsis_driver-latest
packages/stm32f4_hal_driver-latest
```

这些包由 RT-Thread 特有的 `pkgs` 工具管理（`env` 工具的一部分），**我们没有装**。

### 解法

**手动拉包**（国内 GitHub 慢时用 ghproxy 代理）：

```powershell
git clone --depth 1 https://ghproxy.net/https://github.com/RT-Thread-packages/CMSIS-Core.git `
    "firmware\packages\CMSIS-Core-latest"
# 同理 stm32f4_cmsis_driver / stm32f4_hal_driver
```

**但光拉包不够** —— `packages\` 目录下**还需要一个聚合 `SConscript`**，否则 BSP 的
`SConscript` 遍历到 `packages/` 找不到 `SConscript`，三个包不会被加入编译：

```python
# firmware/packages/SConscript
import os
from building import *

cwd = GetCurrentDir()
objs = []
list = os.listdir(cwd)

for d in list:
    path = os.path.join(cwd, d)
    if os.path.isfile(os.path.join(path, 'SConscript')):
        objs = objs + SConscript(os.path.join(d, 'SConscript'))

Return('objs')
```

**包的实际地址**从 RT-Thread 官方包索引查（不要猜仓库名）：

```
https://github.com/RT-Thread/packages.git    →  peripherals/hal-sdk/stm32/*/package.json
```

### 下个项目怎么避免

> 用 RT-Thread 官方 `env` 工具跑 `pkgs --update` 最省事。
> 若要手动拉，记住三件事：
> 1. 目录名带 `-latest` 后缀
> 2. `packages/` 下必须有聚合 `SConscript`
> 3. 包地址从官方索引 `packages.git` 里查，**别猜**

---

## 8. 手工维护的 Keil 工程必然会腐烂

### 现象

Keil 编译报大量文件找不到：

```
error: cannot open source input file "..\..\..\components\libc\compilers\common\cwchar.c"
error: cannot open source input file "..\..\..\src\components.c"
error: cannot open source input file "stm32f4xx.h"
error: cannot open source input file "stm32f4xx_hal.h"
```

### 三个叠加的根因

| # | 问题 | 说明 |
|---|---|---|
| 1 | **目录移动导致路径断裂** | 工程里 104 个文件用 `..\..\..\` 相对路径，从 `firmware\` 往上跳 3 层直接跳出仓库到 `D:\` |
| 2 | **上游结构变了但工程没跟** | v5.2.2 把 HAL/CMSIS 改成从 `packages/` 提供，工程 include 路径里还只有 `libraries\HAL_Drivers\*` |
| 3 | **上游遗留的失效项** | 工程引用 `lwip-2.0.3\src\include\ipv4`，该目录在仓库里**不存在** |

### 解法：不要手工修，重新生成

```powershell
# 在 firmware 目录下
$env:PYTHONUTF8="1"
python -m SCons --target=mdk5
```

**效果对比**：

| 项 | 手工维护的工程 | 重新生成 |
|---|---|---|
| 编译器版本 | V5.06 update **5** | V5.06 update **6**（匹配本机） |
| 文件分组 | 12 组 | **14 组**（多了 `STM32F4-CMSIS`、`STM32F4-HAL`） |
| 纳入文件 | 111 | **131** |
| `USE_HAL_DRIVER` 宏 | ❌ 缺 | ✅ 有 |
| include 路径 | 缺 3 个包目录 | 全部自动算对 |

### 下个项目怎么避免

> **把 `project.uvprojx` 当成生成物，不要手工维护。**
> - 加入仓库时：**不跟踪**（用 `.gitignore` 排除，或只跟踪 `template.uvprojx`）
> - 需要时：`scons --target=mdk5` 重新生成
> - **新增源文件后不要手工往 Keil 里加**，重新生成一次即可
>
> **判据**：如果一个文件可以"由别的文件推导出来"，它就不该被手工编辑。

---

## 9. `scons --target=mdk5` 生成的工程默认用 ULINK2 下载

### 现象

Keil 编译成功，点 Download 报：

```
Flash Download failed - Cortex-M4
```

### 根因

生成的工程里 `<Utilities>` 段：

```xml
<UseTargetDll>1</UseTargetDll>
<Flash2>BIN\UL2CM3.DLL</Flash2>       ← ULINK2 的下载驱动
```

而 `.uvoptx` 里调试器是 ST-Link（`nTsel=5`、`pMon=STLink\ST-LINKIII-KEIL_SWO.dll`）。

**Debug 配置和 Flash 下载配置是两套独立设置**，生成器只设了后者为默认值 ULINK2。

### 解法

```
Keil → Options for Target → Utilities 页
  ☑ Use Debug Driver                    ← 让下载也走 Debug 页选的 ST-Link
     或
  ○ Use Target Driver for Flash Programming
     下拉框选：ST-Link Debugger
  ☑ Update Target before Debugging

  同页点 Settings → Flash Download 标签
     ☑ Program  ☑ Verify  ☑ Reset and Run
     Programming Algorithm 里确认有 STM32F4xx Flash 1024k @ 0x08000000
```

### 下个项目怎么避免

> **`scons --target=mdk5` 之后，必须手工改一次 Utilities 页**，指定实际调试器。
> 这是生成器的默认值与实际硬件的差异，不是 bug。

---

## 10. `RT_NAME_MAX=12` 太小导致启动断言挂死

### 现象

固件烧录成功，但**LED 不闪、串口无 shell**，串口打印：

```
[E/kernel.obj] Object name i2c_bus_lock exceeds RT_NAME_MAX=12, consider increasing RT_NAME_MAX.
(obj_name_len <= RT_NAME_MAX - 1) assertion failed at function:rt_object_init, line number:402
```

### 根因

`components/drivers/i2c/dev_i2c_core.c:27`：

```c
rt_mutex_init(&bus->lock, "i2c_bus_lock", RT_IPC_FLAG_PRIO);
```

互斥量名 `i2c_bus_lock` 是 **13 字符**，超过 `RT_NAME_MAX=12`。
`rt_object_init()` 的断言检查 `obj_name_len <= RT_NAME_MAX - 1`，失败即中止启动。

**启动在 `rt_components_init()` 注册 I2C 设备时就挂了，所以 `main()` 从未执行。**

### 解法

改**配置**而不是改上游代码：

```c
// rtconfig.h
#define RT_NAME_MAX 16      // 原为 12
```

**代价**：每个内核对象多占 4 字节。本工程约 33 个对象 → **约 +132 字节 RAM**（可忽略）。

### 排查方法（值得复用）

**不要只改撞到的这一个名字**。先扫全量：

```powershell
# 扫描所有内核对象创建函数的名字长度
$pat = 'rt_(mutex|sem|event|thread|timer|mailbox|msgqueue|device|mempool)_(init|create)\s*\([^,)]*,\s*"([^"]+)"'
# 逐个检查 $name.Length > RT_NAME_MAX
```

本项目扫描结果：**只有 `i2c_bus_lock` 一处超长**（另两处在未编译的文件里），所以改配置能一次解决。

### 下个项目怎么避免

> **`RT_NAME_MAX` 建议直接设 16。** 12 太小，RT-Thread 自己的驱动就会撞上。
> **更重要的是排查方法**：撞到断言时，先扫全量同类问题，再定方案 ——
> 否则改一个冒一个，浪费时间。

---

## 11. 串口助手"发送新行"没勾，命令发出去了但没反应

### 现象

串口能看到 RT-Thread 启动 banner 和 `msh />` 提示符，**但敲 `help` 后什么反应都没有**。

### 根因

msh 是**按行解析**的 —— 要收到换行符（`\r` 或 `\n`）才执行命令。
串口助手的"发送新行"没勾，`help` 四个字符发出去了，**但没带回车，msh 一直在等**。

### 解法

| 串口助手 | 在哪里开 |
|---|---|
| XCOM（正点原子） | 勾 **"发送新行"** |
| **sscom32** | 勾 **"加回车换行"** |
| MobaXterm / PuTTY | 终端模式，默认即可 |

**兜底办法**：HEX 发送 `68 65 6C 70 0D 0A`（`help\r\n`），绕开所有选项歧义。

### 下个项目怎么避免

> **串口终端"命令无反应"时，第一件事查"新行/回车"选项，而不是怀疑硬件或固件。**
> 这是唯一一个"命令确实发出去了但对方不认"的常见原因。

---

## 12. 判断失误复盘（本文件最有价值的部分）

### 失误 1：把符号缺失误判为"工具链版本代差"

**当时的推理**：

```
看到 O_DIRECTORY / clock_t / suseconds_t 找不到
  → 想到 GCC 15 带的是 newlib 4.5.0，RT-Thread v5.2.2 是照 4.1.x 写的
  → 断定"版本代差"
  → 建议换 10.3-2021.10 工具链
  → 下载 191 MB、安装 696 MB
  → 重新编译
  → ❌ 错误一模一样
```

**真实根因**：`rtconfig.py` 的 `EXEC_PATH` 少了 `\bin`（见 §6）。

**为什么错**：

1. **在现象层就下了结论**。看到"符号找不到"，直接跳到"库版本不匹配"，**没有先问"这个宏谁应该定义它？为什么没进 include 路径？"**
2. **改动成本太高才回头验证**。换工具链花了 40 分钟下载安装，代价是我自己付的，但没有一个**廉价的验证步骤**先排除简单可能。
3. **忽略了"两套工具链报同样的错"这个反证**。如果真是版本差异，换版本就该有变化 —— 至少错误应该不同。**错误的完全相同本身就是强证据，说明与版本无关。**

**正确做法**：

```
看到"符号 X 找不到"
  → 问：X 应该由哪个头文件定义？
  → 那个头文件在哪个目录？（本项目：components/libc/compilers/newlib/fcntl.h）
  → 那个目录为什么不在编译的 include 路径里？  ← 【关键一步，我跳过了】
  → 追到构建系统的路径推导逻辑 → 找到 EXEC_PATH 缺 \bin
```

**成本对比**：

| 路径 | 耗时 | 结果 |
|---|---|---|
| 我走的（换工具链） | ~40 分钟下载 + 安装 | ❌ 无效 |
| 正确的（追 include 路径） | ~10 分钟读构建脚本 | ✅ 一次命中 |

### 失误 2：在 35,000 文件的仓库上跑 `git status`

**现象**：命令超时中断，导致我误以为"操作卡住了"。

**根因**：RT-Thread 仓库有 35,000+ 文件，且因为把 `libraries/` 搬走，git 认为**几千个文件被删除**，`git status` 要逐个比对，在沙箱环境下超时。

**正确做法**：

```powershell
# 大幅加前缀，或用 pathspec 限定范围
git -C $repo status --porcelain -- "components/dfs/dfs_v1/include/dfs_file.h"

# 或只看单个文件的差异
git -C $repo diff --stat -- <具体路径>
```

**教训**：**在大仓库上执行"全量扫描"类命令前，先估算规模。**

### 失误 3：编辑脚本时丢失 UTF-8 BOM

**现象**：编辑 `.ps1` 后，PowerShell 5.1 又开始报假语法错误。

**根因**：编辑工具写文件时默认用 **UTF-8 无 BOM**，而去掉了原有的 BOM。

**正确做法**：**任何工具改写 `.ps1` 之后，都重跑一次 `ParseFile` 校验**，发现错误时第一步查编码：

```powershell
$b = [System.IO.File]::ReadAllBytes($path)
"BOM: " + ($b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
```

### 三条失误的共同模式

| 失误 | 共同点 |
|---|---|
| 1 | **在现象层下结论，跳过了"为什么"的追问** |
| 2 | **没有先估算规模就执行** |
| 3 | **改变了文件却没验证不变量** |

**归纳成三条可执行的原则**：

> **① 报错信息指向的现象，和根因可以隔很远。先追"为什么"，再决定"改什么"。**
> **② 执行任何"全量"操作前，先估算规模。**
> **③ 改动之后立即验证已知不变量（编码、路径存在性、符号可解析）。**

---

## 13. 本阶段建立的工程规范（可直接复用到新项目）

| 规范 | 具体做法 |
|---|---|
| **路径** | 项目建在纯 ASCII 路径；构建目录单独放 `D:\Embedded\build\` |
| **工具链归集** | 所有工具集中在 `D:\Embedded\`，一个目录就能扫完 |
| **脚本编码** | `.ps1` = CRLF + BOM；`.cmd` = CRLF 无 BOM；用 `.gitattributes` 固定 |
| **脚本路径** | 用相对推导（`$PSScriptRoot` / `%~dp0`），不写死绝对路径 |
| **Python 环境** | 中文 Windows 上 `PYTHONUTF8=1` |
| **生成物不入库** | Keil 工程、构建产物、依赖包目录都排除 |
| **配置与代码分离** | 优先改配置宏（如 `RT_NAME_MAX`），不改上游源码 |
| **改上游前的检查** | 先扫全量同类问题，再定方案 |
| **基线归档** | 每个阶段结束记录基线（内存/线程/设备/命令），便于后续对比 |
| **不变量校验** | 每步操作后立即验证（文件存在性、编码、符号解析） |

---

## 14. 【补充 2026-09-15】§8 的后续：Keil 文件列表腐烂，连续踩了 4 次

> 这一节是 §8 的**实证补充**。§8 当时只是"推测这个坑会发生"，
> 这里记录了它**实际连续发生了 4 次**的过程，以及归纳出的一条通用规律。

### 现象（4 次，表面各不相同）

| # | 表面现象 | 实际缺的东西 |
|---|---|---|
| 1 | 写了 `can_config.c`（`HAL_CAN_MspInit`），编译后毫无反应 | 文件不在 Keil 列表 |
| 2 | `list device` 里没有 `can1` | `drv_can.c` 不在 Keil 列表 |
| 3 | 修完 #2 后仍报 `unknown type name 'CAN_FilterTypeDef'` 之类 | `Src\stm32f4xx_hal_can.c` 不在 Keil 列表 |
| 4 | `L6218E: Undefined symbol rt_hw_can_isr (referred from drv_can.o)` | `dev_can.c` 不在 Keil 列表 |

### 根因（唯一，但表现多样）

```
firmware/rtconfig.h 里开了一个新宏（如 #define RT_USING_CAN）
        ↓
GCC 路径：SConscript 里 Glob('*.c') 自动把新文件收进编译    ✅ 自动
        ↓
Keil 路径：project.uvprojx 是【手工维护的文件清单】，
           当初用 scons --target=mdk5 生成时该宏还没开，
           scons 自然不会把相关文件写进去                    ❌ 不自动
        ↓
文件在磁盘上有、在 GCC 里编了，但 Keil 根本不知道它存在
```

**关键点：这不是"文件丢了"，而是"两套构建系统的文件来源机制不同"。**
- GCC：**文件系统即事实** —— 目录里有什么就编什么
- Keil：**清单即事实** —— 清单里写什么才编什么

### 为什么现象千奇百怪

因为缺的**层级不同**，报错位置就不同：

| 缺的层级 | 报错/现象 |
|---|---|
| BSP 的 `MspInit` 实现 | **静默失败**，什么都没有（最坑） |
| HAL 驱动的 `.c` | 编译期 `unknown type name` |
| 驱动层 `drv_xxx.c` | 设备不注册，运行期才发现（`list device` 少一项） |
| 框架层 `dev_xxx.c` | **链接期** `L6218E Undefined symbol` |

> **静默失败 > 编译报错 > 链接报错**，按排查难度排序。
> 第 1 次（静默）最耗时间，第 4 次（链接报错）反而最好定位。

### 通用规律（本项目最重要的一条）

> **凡是"在 `rtconfig.h` 里用宏开关控制是否参与编译"的文件，GCC 会自动收，Keil 必须手工加。**

这条规律的适用范围是**全部 RT-Thread 组件**，不止 CAN：

| 以后你每开一个新宏 | Keil 要手加的文件 |
|---|---|
| `BSP_USING_SPI` | `drv_spi.c`、`drv_spi_flash.c`、`stm32f4xx_hal_spi.c`… |
| `RT_USING_SFUD` / `BSP_USING_FS` | `dev_spi_flash.c`、`dfs_*.c`、`elmfat`… |
| `BSP_USING_ONBOARD_LCD` | `drv_lcd.c`、`drv_lcd_panel.c`… |
| `BSP_USING_LVGL` | LVGL 全部源文件 |
| `RT_USING_RTC` | `drv_rtc.c`、`stm32f4xx_hal_rtc.c`… |

### 正确的应对流程

```
在 rtconfig.h 里开一个新宏
    ↓
① 先跑 GCC 编译（build-rtthread.cmd），确认代码本身没问题
    ↓
② 重新生成 Keil 工程（不要手改 XML）：
      cd firmware
      set PYTHONUTF8=1
      python -m SCons --target=mdk5
    ↓
③ ⚠️ 重新生成后必须重新检查两处（生成器会重置）：
      · Options for Target → Utilities 页 → Use Debug Driver（见 §9）
      · 新增文件的编译选项
    ↓
④ Keil Rebuild，确认输出里有新文件的 compiling 行数
```

### 判据

> **看到"设备不注册"、"符号未定义"、"类型不认识" 这类错误，
> 第一件事不是读报错，而是先问：这个文件在 Keil 的文件列表里吗？**
>
> 因为在 RT-Thread + Keil 组合下，**报错内容和真正缺失的文件往往不在同一层**
> （`rt_hw_can_isr` 报在 `drv_can.o`，缺的却是 `dev_can.c`）。

### 与前文的关系

§8 的结论是"**把 `project.uvprojx` 当成生成物，不要手工维护**" —— 这次得到了验证：
手工往 XML 里插文件（`dev_can.c` 那次）虽然能编译通过，
但**下一个宏一开，同样的问题会以另一种形式再来一次**。
根解始终是 `scons --target=mdk5` 重新生成。

---

## 附：本阶段的问题时间线

| 顺序 | 问题 | 根因类别 | 耗时 |
|---|---|---|---|
| 1 | GitHub HTTPS 全部失败（`SEC_E_NO_CREDENTIALS`） | 沙箱 TLS 凭据 | 长 |
| 2 | 用 Node.js 内置 TLS 绕过 schannel | — | 短（关键突破） |
| 3 | Python 是 Store 0 字节占位符 | 环境 | 短 |
| 4 | PowerShell 脚本假语法错误 | LF + 无 BOM | 中 |
| 5 | CMake 中文路径崩溃 | 非 ASCII 路径 | 中 |
| 6 | RT-Thread 克隆中断（GitHub 不稳） | 网络 | 长 |
| 7 | 改用 Gitee 镜像成功 | — | 短 |
| 8 | `pkgs` 依赖包缺失 | 缺包 | 中 |
| 9 | `packages/SConscript` 聚合脚本缺失 | 缺文件 | 中 |
| 10 | `rtconfig.py` 的 `EXEC_PATH` 是占位符 | 配置 | 中 |
| 11 | 环境变量 `RTT_EXEC_PATH` 失效（两进程加载） | SCons 机制 | 长 |
| 12 | **误判为 newlib 版本代差，换工具链** | **判断失误** | **长（无效）** |
| 13 | **真因：`EXEC_PATH` 少 `\bin`** | **配置** | 中 |
| 14 | Python GBK 编码破坏 scons | 编码 | 短 |
| 15 | Keil 工程路径全断（104 个文件） | 手工维护的生成物 | 中 |
| 16 | 重新生成 Keil 工程解决 | — | 短 |
| 17 | `scons --target=mdk5` 默认 ULINK2 下载 | 默认值 | 中 |
| 18 | `RT_NAME_MAX=12` 断言挂死 | 配置上限 | 中 |
| 19 | 串口"发送新行"没勾 | 工具选项 | 短 |
| 20 | OpenOCD 打不开 ST-Link（驱动冲突） | 驱动 | 短（选择不修） |

### W1 阶段（2026-09-15，CAN 外设打通）

| 顺序 | 问题 | 根因类别 | 耗时 |
|---|---|---|---|
| 21 | 同时开 `HAL_CAN_MODULE_ENABLED` + `HAL_CAN_LEGACY_MODULE_ENABLED` → 类型冲突 | 配置互斥 | 中 |
| 22 | 只留 Legacy → `unknown type name 'CAN_FilterTypeDef'` | **方向错误**（AI 的错建议） | 中 |
| 23 | `can_config.c` 写了但无反应 | **不在 Keil 列表（静默）** | 长 |
| 24 | `can1` 不出现 | **`drv_can.c` 不在 Keil 列表** | 中 |
| 25 | 仍报类型不认识 | **`Src\stm32f4xx_hal_can.c` 不在 Keil 列表** | 中 |
| 26 | `L6218E: Undefined symbol rt_hw_can_isr` | **`dev_can.c` 不在 Keil 列表** | 短 |

**W1 补充结论**：问题 23~26 是**同一个根因的 4 次不同表现**（见 §14）。
真正的教训不是"漏加了哪个文件"，而是**没有先建立"GCC 自动 / Keil 手工"这条认知**，
所以在现象层反复排查了 4 轮。

**贯穿 W0+W1 的总结论（2026-10-08 修订）**：W0~W1 的 26 个问题里，
**25 个是环境/配置/路径/工具链/构建系统问题**，只有 1 个是真正的**代码缺陷**
（`rt_strtoul`，见 §15）—— 但那个缺陷**藏了半个多月没被发现**，
因为它只有在"全量编译 + 真机调用"时才会暴露。

**这才是真正的教训**：环境问题多，说明还在起步，不可怕；
**可怕的是"看起来能跑"**。所以 W2 起的验收门必须包含三步：
**全量编译 → 真机调用 → 留下原始数据**。
如果 W2~W18 仍然全是环境问题（在回避技术难点），
或者反过来变成"编译过就算完成"（在用假进度安慰自己），两种都要警惕。

---

## 15. 【补充 2026-10-08】R0：全量编译第一次挖出"非环境类"缺陷 + 一条符号验证方法

> §14 结尾的总结论是"到目前为止没有一个问题是算法/逻辑写错"。
> 这一节记录它**第一次被打破**，以及由此固化的验证方法。

### 现象：两条缺陷，一次全量编译全挖出来

| # | 位置 | 暴露阶段 | 现象 |
|---|---|---|---|
| 1 | `applications/can_test.c:123` | **链接期** | `undefined reference to 'rt_strtoul'` |
| 2 | `applications/can_test.c:115` | **运行期** | `int *argc` 把参数**值**当地址解引用（读 `0x00000002`）→ 敲 `can_burst` 必 HardFault |

### 根因

两条都是**接口误用**，不是环境问题：

- **`rt_strtoul` 不存在。** RT-Thread 内核只提供 `rt_strlen` / `rt_strncpy` / `rt_memset`
  这类**内存与字符串**操作，**不提供数值转换**；数值转换要用 C 标准库
  （`strtoul` / `atoi`，`<stdlib.h>`）。猜函数名时被"`rt_` 前缀"带偏了。
- **`int *argc` 是笔误。** 命令入口的 `argc` 本身就是整数，写成指针后 `*argc` 会去解引用地址 `0x00000002`。

### 为什么之前一直没发现（关键）

`rt_strtoul` 连**链接**都过不去 —— 说明 W1 的 `can_test.c` **从未被完整编译过**，
当时"回环收发已验证"用的是更早的一版代码。

> **"设备注册成功"（`list device` 里有 `can1`）≠ "代码能跑"。**

### 【通用方法】怎么确认一个符号是否真的存在

本条教训的直接来源：**给出的搜索命令不够严谨**，没排除文档，
结果被自己写进 `TODO.md` 的说明文字"骗"了一次 —— 搜出 3 处命中，**没有一处是定义**。

| 步骤 | 命令 / 判据 | 关键点 |
|---|---|---|
| ① 只在代码里搜 | `git grep -n "<符号>" -- "*.c" "*.h"` | **排除 `.md`**：文档提到这个名字 ≠ 它被定义 |
| ② 搜"定义形态" | `git grep -nE "<符号>[[:space:]]*\(" -- "*.c" "*.h"` | 调用长这样 `名字(`；定义长这样 `类型 名字(` |
| ③ 查权威头文件 | RT-Thread 的 API 在 `include/rtthread.h` + `include/rtdef.h` | 这两个文件里没有 → 不是内核 API |
| ④ 查符号表 | `arm-none-eabi-nm --defined-only libc.a` | **`T` = 已定义；`U` = 未定义**（等外部提供） |
| ⑤ 最终裁判 | **链接器** | 一切争论以 `LINK` 是否通过为准 |

本次实测（可复现）：

```
① git grep -n "rt_strtoul" -- "*.c" "*.h"
     -> 只有 1 处：can_test.c:123 的调用，无任何定义
③ rtthread.h / rtdef.h 里 rt_strto* 一个都没有
④ arm-none-eabi-nm --defined-only libc.a
     -> 00000000 T atoi
     -> 00000000 T strtoul
⑤ arm-none-eabi-nm firmware/build/applications/can_test.o
     -> U rt_strtoul          （U = 未定义，需要外部提供）
```

### 下个项目怎么避免

> **① 用 RT-Thread API 前，先在 `include/rtthread.h` 里确认它存在** —— 不要按 `rt_` 前缀猜。
> **② 外设"注册成功"之后必须再走一步：把命令真的敲一遍。**
> 编译过、设备出现，都不等于能跑。
> **③ 每开一个宏 / 每加一个外设，跑一次全量编译**（GCC 路径最便宜）——
> 链接期与运行期的缺陷只有这样才会浮出来。
> **④ grep 符号名时永远先限制文件类型**，否则会被自己的文档误导。

---

## 16. 【补充 2026-10-08】`.txt` 后缀让 `SConscript` 完全失效（静默漏编）

### 现象

在 `firmware/applications/logic/` 下放好了 `can_stats.c`，并新建了构建脚本，
但编译输出是：

```
scons: `.' is up to date.
[RESULT] BUILD OK
```

**编译成功、零报错**，但 `can_stats.o` 根本没生成，ELF 大小一个字节没变。

### 根因

编辑器新建文件时给文件名**自动加了 `.txt`** → 实际文件叫 **`SConscript.txt`**。
而 SCons 只认**精确文件名 `SConscript`**：名字不对，它当这个子目录不存在，
`Glob('*.c')` 自然不会收 `can_stats.c`。

`applications/SConscript` 的递归逻辑（第 10~13 行）判断的就是这个精确名字：

```python
if os.path.isfile(os.path.join(cwd, item, 'SConscript')):   # 必须是 SConscript，不能有后缀
```

### 解法

```powershell
Rename-Item 'SConscript.txt' 'SConscript'
```

改完立刻出现 `CC build\applications\logic\can_stats.o`。

### 一个必须记住的推论（很有用）

`can_stats.c` 编进去了，但 `arm-none-eabi-nm rt-thread.elf | grep can_stats` **搜不到符号** ——
这是**正常的**：此时还没有任何代码调用它，`--gc-sections` 把没被引用的段丢掉了。

> 所以判据要分清：
> - **"有没有被编译"** → 看编译输出里有没有 `xxx.o`
> - **"有没有被链接进固件"** → 看 ELF 里有没有符号（`nm`）
>
> 等 `can_test.c` 真的调用 `can_stats_*`，符号才会出现在 ELF 里 ——
> **这正好可以作为"接线成功"的判据。**

### 下个项目怎么避免

> **① 约定名字的文件（`SConscript` / `Makefile` / `.gitignore` / `SConstruct`）建完立刻核对全名**，
> 尤其是用编辑器"新建文件"或资源管理器改名时 —— 它们很容易被加上 `.txt`。
> 资源管理器里改名要输入带引号的 `"SConscript"`（或末尾加点的 `SConscript.`）。
> **② 这类错误不报错、只静默**，所以判断依据只能是"**我预期的那个产物出现了吗**"
> （编译日志里的 `xxx.o`、ELF 里的符号、`list device` 里的设备名）。
> 这与 §14（Keil 文件列表）、§15（`rt_strtoul`）是**同一类失败**：**没有报错 ≠ 生效了**。

---

## 17. 【补充 2026-10-08】装好了却"命令找不到"：用户安装 vs 系统安装 + 死链接

> 背景：在 WSL 的 Ubuntu 里装 Ceedling（W2 单元测试框架）。`gem list` 明明显示装好了 1.1.10，
> 但敲 `ceedling` 永远 `command not found`。**连续踩了两个坑。** 两个都属于"环境类"，但根因完全不同。

### 坑 1：`gem environment gemdir` 报的是**系统**目录，不是**你实际装的**目录

```
$ gem list ceedling
ceedling (1.1.10)                      ← 装好了

$ gem environment gemdir
/var/lib/gems/3.3.0                    ← 系统目录（需要 sudo 才能写）

$ ls -l ~/.local/share/gem/ruby/*/bin/ceedling
/home/wpc/.local/share/gem/ruby/3.3.0/bin/ceedling   ← 实际在这
```

**根因**：没用 `sudo` 装时，RubyGems 会自动改成**用户安装**，
落到 `~/.local/share/gem/ruby/<版本>/bin/`（即 `Gem.user_dir`）。
但 `gem environment gemdir` 仍然报告配置里的**系统**路径 —— 两者不是一个地方。
照着 `gemdir` 去改 PATH，改的是**错的目录**。

**解法**：用 `Gem.user_dir` 而不是 `gemdir` 推导路径：

```bash
ruby -e 'print Gem.user_dir'                       # 看真实位置
echo 'export PATH="'"$(ruby -e 'print Gem.user_dir')"'/bin:$PATH"' >> ~/.bashrc
```

### 坑 2：死链接 —— `ls` 看得到，敲命令却 `command not found`

中间试过一次错误的软链接（指向上面那个不存在的系统路径）：

```
$ ls -l /usr/local/bin/ceedling
lrwxrwxrwx ... /usr/local/bin/ceedling -> /var/lib/gems/3.3.0/bin/ceedling   ← 目标不存在
$ ceedling version
ceedling: command not found            ← 不是 "No such file"，是 "command not found"
```

**关键**：**悬空软链接（dangling symlink）在 bash 里的报错就是 `command not found`** ——
因为命令查找时会 stat 目标，stat 失败就当这个命令不存在。
所以"命令找不到"**不等于**"没装"，也不等于"PATH 没配"。

**解法**：`ln -sf`（`-f` 强制覆盖）指到**确认存在的**真实文件：

```bash
sudo ln -sf "$(ruby -e 'print Gem.user_dir')/bin/ceedling" /usr/local/bin/ceedling
```

### 排查顺序（下次照这个走，别乱猜）

| 步骤 | 命令 | 判断 |
|---|---|---|
| ① 装了吗 | `gem list <名字>` | 有版本号 = 装了 |
| ② 文件在哪 | `ls -l $(ruby -e 'print Gem.user_dir')/bin/<名字>` | 确认**真实存在** |
| ③ 链接对不对 | `ls -l /usr/local/bin/<名字>` | 看箭头右边是否存在（悬空会显示成红色/目标缺失） |
| ④ 找不到是谁的错 | `which <名字>` / `echo $PATH` | 区分"PATH 里没有"和"文件本身是死的" |

### 下个项目怎么避免

> **① 装命令行工具后，第一件事是"用完整路径跑一次"**：
> `"$(ruby -e 'print Gem.user_dir')/bin/ceedling" version`
> 能跑 = 装好了，剩下的只是"怎么找到它"的问题 —— 一步就把两类问题分开。
> **② 改 PATH 前先确认那个目录**里真有你要的可执行文件（`ls` 一下，别照文档抄路径）。
> **③ 看到 `command not found` 时，别默认是"没装"**：先 `ls -l` 看一眼是不是**死链接**。
> **④ 用户的 `~/.local/bin` 和 `/usr/local/bin` 都在默认 PATH 里**，把软链接放进去比改 PATH 稳。
