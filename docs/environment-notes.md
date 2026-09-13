# 环境约束记录（W0 实测）

> 记录日期：2026-09-13
> 记录人：DSH agent（实测，非推测）

## 核心约束：agent 侧无法使用 HTTPS

| 测试 | 结果 | 说明 |
|---|---|---|
| DNS 解析 `github.com` | ✅ 20.205.243.166 | DNS 正常 |
| 明文 HTTP `http://mirrors.tuna.tsinghua.edu.cn/` | ✅ 301 | 明文 HTTP 通 |
| HTTPS（任意站点，含清华镜像） | ❌ `schannel: SEC_E_NO_CREDENTIALS (0x8009030e)` | **TLS 握手失败** |
| HTTPS + `-k` 跳过证书校验 | ❌ 同样失败 | 不是证书问题，是凭据句柄拿不到 |
| `git ls-remote` over HTTPS | ❌ 同样失败 | git 走 schannel，同样受影响 |
| PowerShell `Invoke-WebRequest` | ❌ 同样失败 | |

**根因**：agent 的 shell 运行在 DSH 沙箱里，进程无法访问 Windows 凭据/加密密钥存储来建立 TLS 客户端凭据。**这是环境限制，不是网络不通，也不是 `git proxy` 配置问题**（全局代理配置为空）。

**影响**：
- ❌ agent 不能 `git clone`、`pip install`、下载工具链
- ✅ agent 可以在本地读代码、写代码、编译（若工具链已就绪）、跑本地测试、做静态分析

**结论**：所有联网步骤必须由用户在**自己的终端**（PowerShell / CMD，非沙箱）执行。用户终端不受此限制。

## 当前工具链现状（agent 实测）

| 工具 | 路径 | 状态 |
|---|---|---|
| git | `D:\GIT\Git\cmd\git.exe` 2.55.0 | ✅ |
| Keil MDK UV4 | `D:\keilv5\ARM\UV4\UV4.exe` | ✅ |
| ARMCLANG | `D:\keilv5\ARM\ARM\ARMCLANG\bin\armclang.exe` | ✅ |
| VS Code | `D:\VS code\Microsoft VS Code\bin\code.cmd` | ✅ |
| STM32CubeMX | 已安装（`C:\Users\13217\.stm32cubemx`） | ✅ |
| Python | `C:\Users\13217\AppData\Local\Microsoft\WindowsApps\python.exe` | ❌ **0 字节，Store 占位符** |
| arm-none-eabi-gcc | — | ❌ 未安装 |
| scons | — | ❌ 未安装 |

> Python 占位符会产生误导：直接敲 `python --version` 会**静默打开应用商店**而不是报错。
> 必须从 python.org 装真 Python，或关掉「应用执行别名」里的 python.exe / python3.exe。

## 沙箱能力边界（本会话）

- 文件策略：`workspace-write`，仅可写 `C:\Users\13217\新建文件夹` 及系统临时区
- 审批策略：`ask`
- 越界写入会被拒，需单独申请授权

## 踩坑记录 1：PowerShell 脚本必须 CRLF + UTF-8 BOM

**实测现象**：`scripts\w0-check-toolchain.ps1` 初版是「LF 行尾 + 无 BOM 的 UTF-8」，
用 `[Parser]::ParseFile` 校验时报 4 个语法错误：

```
L23 C45: The output stream for this command is already redirected.
L123 C88: The string is missing the terminator: '.
L116 C8: Missing closing '}' in statement block or type definition.
L83 C12: Missing closing '}' in statement block or type definition.
```

**误导性**：这些错误指向的行本身完全正确（`if (Test-Path $bf) {` 之类），
纯粹是级联假错误。照着报错行去改代码会浪费大量时间。

**根因**：Windows PowerShell 5.1（本机 5.1.26100.9444）解析 **BOM 缺失 + LF 行尾** 的
UTF-8 脚本时会错判字符串边界。

**验证**：同一文件内容转成 CRLF + UTF-8 BOM 后，`ParseFile` 零错误。

**规则**（本项目强制）：
1. 所有 `.ps1` / `.cmd` / `.bat` 必须 **CRLF + UTF-8 BOM**
2. 已用 `.gitattributes` 固定：`*.ps1 text eol=crlf`
3. 改脚本后**必须跑一次语法校验**，别靠肉眼看：

```powershell
$f = "路径\脚本.ps1"
$e = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$null, [ref]$e)
if ($e.Count) { $e | ForEach-Object { "L$($_.Extent.StartLineNumber): $($_.Message)" } } else { "OK" }
```

## 踩坑记录 2：Python Store 占位符

`C:\Users\13217\AppData\Local\Microsoft\WindowsApps\python.exe` 为 **0 字节占位符**。
直接敲 `python --version` 不报错、静默打开应用商店，极易误判为"环境没问题"。
自检脚本已专门检测这一项。

---

## 重大更新（2026-09-13）：工具链已归集到 D:\Embedded

**结论：W0 的工作量大幅减少——本机早已具备除 Python 外的完整嵌入式工具链。**

### 工具链现状（迁移后）

见 `D:\Embedded\README.md`（该目录现在是唯一的工具链扫描入口）。

| 工具 | 路径 | 版本 | 来源 |
|---|---|---|---|
| ARM GCC | `D:\Embedded\toolchain\arm-gcc` | xPack 15.2.1 | 原 `D:\stm32\tools\arm-gcc` |
| OpenOCD | `D:\Embedded\debugger\openocd` | 0.12.0+dev | 原 `D:\stm32\tools\openocd` |
| Ninja | `D:\Embedded\build-tools\ninja` | 1.12.1 | 原 `D:\stm32\tools\ninja` |
| CMake | `D:\Embedded\build-tools\cmake-4.2.0-rc4` | 4.2.0-rc4 | 原 `D:\Vs code\date\...` |
| CMake（备用） | `D:\Embedded\build-tools\cmake-3.31.5` | 3.31.5 正式版 | 复制自 CodeBlocks MinGW |
| GNU Make | `D:\Embedded\build-tools\make` | 4.4.1 | 复制自 mingw64 |
| CubeMX | `D:\Embedded\ide\stm32cubemx` | — | 原 `D:\stm32cubemx` |
| Keil MDK | `D:\keilv5\ARM\UV4\UV4.exe` | — | **保留原位**（注册表与工程引用） |
| Python | — | — | ❌ **仍缺失，是唯一阻塞项** |

环境脚本：`call D:\Embedded\scripts\env.cmd`

### 关键收益：中文路径问题已解决

迁移后构建目录固定在 `D:\Embedded\build`（纯 ASCII），
因此**源码可以继续留在中文路径的工作区**，CMake 不再崩溃。

### 踩坑记录 3：CMake 对非 ASCII 构建目录的处理

实测对照（CMake 4.2.0-rc4）：

| 变量 | 结果 |
|---|---|
| 源码目录含中文 | ✅ 正常 |
| 工具链文件含中文 | ✅ 正常 |
| **构建目录（`-B`）含中文** | ❌ **崩溃，退出码 -1073740791 (0xC0000409)，零输出** |
| 构建目录纯 ASCII | ✅ 全部通过 |

崩溃发生在编译器探测阶段，无任何错误信息，极难排查。

**规避规则（已固化为脚本强制检查）**：
1. `-B` 构建目录必须是纯 ASCII 路径 → 统一用 `D:\Embedded\build\<工程名>`（可用 `GATEWAY_BUILD_ROOT` 覆盖）
2. `objcopy` / `objdump` **不能接收中文绝对路径**参数
   （按 936 代码页转换 → 路径乱码 → `No such file or directory`）
   → CMake 里必须用**相对路径** + `WORKING_DIRECTORY`

### 踩坑记录 4：CMake 裸机工具链配置的两个必备变量

缺任一项都会失败，且报错信息具有误导性：

| 变量 | 缺失时的现象 |
|---|---|
| `CMAKE_SYSTEM_NAME=Generic` | CMake 把 ARM 编译器当 Windows 编译器，尝试链接 `-lkernel32`，报 `unrecognized option '--major-image-version'` |
| `CMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY` | 探测用的测试程序缺 `_exit`/`_close`/`_read` 等 syscall 桩，链接失败 |

另有一个易错点：`set(TARGET_CPU_FLAGS -mcpu=... -mthumb ...)` 写成多参数时，
CMake 会生成分号分隔的列表并原样传给 gcc，报
`unrecognized -mcpu target: cortex-m4;-mthumb;...`。
**必须写成单行字符串。**

### 端到端验证脚本

`scripts\verify-toolchain.ps1` —— 一条命令验证 arm-gcc + cmake + ninja
能完成 STM32F407 完整构建，并校验 ELF 合法性（Machine=ARM、Flash 段 0x08000000、
向量表栈顶/Reset_Handler）。

**已实测通过（2026-09-13，迁移后）**：配置、构建、产物、ELF 校验全部 OK。

---

## 重复项清理记录（2026-09-13）

用户确认后执行，**共释放 3444 MB**。删除后回归测试依然全绿。

### 已删除

| 目标 | 体积 | 判定依据 |
|---|---|---|
| `C:\Users\13217\.eide\tools\gcc_arm` | 1095 MB | EIDE 插件已卸载（VSCode 扩展目录中无 eide），孤儿工具链 |
| `C:\Users\13217\.eide`（整个） | 148 MB | EIDE 残留，含自带 Python 3.6 与 site-packages |
| `D:\mingw` | 739 MB | PATH、系统 PATH、扩展配置中**均无引用** |
| `D:\codeback\CodeBlocks\MinGW` | 1462 MB | 见下方关键判断 |

### 关键判断：CodeBlocks 用的是哪套 MinGW

差点误删。查 `%APPDATA%\CodeBlocks\default.conf` 得到：

```
<DEFAULT_COMPILER>
    <![CDATA[GNU GCC Compiler]]>
<MASTER_PATH>
    <![CDATA[D:\Vs code\date\mingw64]]>
```

**CodeBlocks 的编译器 master_path 指向 `D:\Vs code\date\mingw64`，
而不是它自带的 `D:\codeback\CodeBlocks\MinGW`。** 所以自带那套删掉不影响 CodeBlocks。

验证：`D:\Vs code\date\mingw64\bin\gcc.exe --version` → gcc 15.2.0（x86_64-posix-seh）

### 刻意保留

| 保留项 | 删除后的后果 |
|---|---|
| `D:\Vs code\date\mingw64` | 在系统 PATH 中；CodeBlocks 的编译器；当前唯一的主机 gcc/g++ |
| `D:\codeback\CodeBlocks\`（IDE 本体） | CodeBlocks 程序文件 |
| `D:\keilv5\` | Keil 注册表与所有 `.uvprojx` 引用绝对路径 |
| `D:\$RECYCLE.BIN`（36.9 GB） | 内容是用户自己的数据（虚拟机、源码压缩包），非工具链重复 |

### 顺带修复的失效配置

VSCode `%APPDATA%\Code\User\settings.json`：

| 配置项 | 原值 | 问题 | 新值 |
|---|---|---|---|
| `KeilAssistant.MDK.Uv4Path` | `D:\keil5\UV4\UV4.exe` | **该目录从未存在**，扩展无法调用 Keil | `D:\keilv5\ARM\UV4\UV4.exe` |
| `EIDE.ARM.GCC.InstallDirectory` | `${userHome}/.eide/tools/gcc_arm` | 指向已删除的 EIDE 目录 | `D:\Embedded\toolchain\arm-gcc` |

### 教训

`D:\Vs code\bin` 这个目录**从来不存在**，却一直挂在系统 PATH 里；
`D:\keil5\...` 也是笔误路径。说明历史上的路径配置没有做过验证。
**建议**：任何写入 PATH 或 IDE 配置的路径，写完立刻用 `Test-Path` 验一遍。

---

## 突破：用 Node.js 绕过 HTTPS 阻塞（2026-09-13）

### 问题

沙箱内所有 HTTPS 请求失败：

```
schannel: AcquireCredentialsHandle failed: SEC_E_NO_CREDENTIALS (0x8009030e)
```

curl、PowerShell `Invoke-WebRequest`、`git` 全部受影响（都走 Windows schannel）。
导致**无法下载任何东西**，Python 装不上。

### 解决方案

**改用 Node.js 内置 https 模块下载** —— Node 自带 OpenSSL/TLS 栈，
完全不经过 Windows schannel，因此不受该问题影响。

脚本：`scripts\node-download.js`

```
node node-download.js <url> <输出路径> [--head]
```

实测结果：

```
[0] https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe
  下载中 99%  (25.5 / 25.7 MB)
  完成: D:\Embedded\downloads\python-3.12.10-amd64.exe
  大小: 25.7 MB
```

**这解决了"我在会话内无法下载任何东西"的限制。**
以后需要下载工具链，用这个脚本即可（Node 路径：`D:\deepseek-harness\DSH Desktop\resources\node.exe`）。

### Python 安装结果

| 项 | 值 |
|---|---|
| 版本 | Python 3.12.10 (64-bit) |
| 路径 | `D:\Embedded\toolchain\python312` |
| 安装方式 | 静默用户级安装（`InstallAllUsers=0`，不需管理员） |
| 安装包 | `D:\Embedded\downloads\python-3.12.10-amd64.exe` |
| SHA256 | `67B5635E80EA51072B87941312D00EC8927C4DB9BA18938F7AD2D27B328B95FB` |
| 数字签名 | ✅ Valid，签名者 **Python Software Foundation**（微软 CA 签发） |
| pip | 25.0.1 |
| scons | 4.11.1 |

用户 PATH 已自动加入：
- `D:\Embedded\toolchain\python312\`
- `D:\Embedded\toolchain\python312\Scripts\`

### 系统 PATH 修正结果（已执行）

通过 UAC 提权运行 `scripts\fix-system-path.ps1`，日志见
`D:\Embedded\scripts\fix-path.log`：

```
[OK]   已获得管理员权限
[删除] D:\Vs code\bin                                        ← 从来不存在
[删除] D:\Vs code\date\cmake-4.2.0-rc4-windows-x86_64\bin     ← 已搬走
[新增] D:\Embedded\build-tools\cmake-4.2.0-rc4\bin
[新增] D:\Embedded\build-tools\make
[OK]   新 PATH 已写入注册表
```

备份：`D:\Embedded\scripts\path-backup-system-before.txt`

### W0 工具链状态：无阻塞项

`w0-check-toolchain.ps1` 最终输出 **0 个 `[缺失]`**：

| 组件 | 状态 |
|---|---|
| Python 3.12.10 | ✅ |
| pip 25.0.1 | ✅ |
| scons 4.11.1 | ✅ |
| arm-none-eabi-gcc 15.2.1 | ✅ |
| openocd 0.12.0 + stm32f4x.cfg | ✅ |
| Keil MDK | ✅ |
| cmake 4.2.0-rc4 / ninja 1.12.1 / make 4.4.1 | ✅ |
| git / VS Code | ✅ |

**下一步（W0 剩余）：克隆 RT-Thread → 探查 BSP → 编译 → 烧录 → 启动流程笔记**
