# W0 执行指南 · 让 RT-Thread 在探索者上跑起来

> 预计 22~26 小时，分 5 步。**每步都有验收门，没过不要进下一步。**
> 本指南中凡标注 `[待核对]` 的，是我在无网络环境下无法亲自验证的细节——你实测后把真实结果贴回来，我据此修正。

---

## 步骤总览

| 步 | 内容 | 预计 | 验收门 |
|---|---|---|---|
| 1 | 填硬件事实 + 装工具链 | 3~4 h | 自检脚本零阻塞项 |
| 2 | 克隆 RT-Thread，定位 BSP | 1 h | BSP 关键文件齐全 |
| 3 | 编译出第一个 .elf | 4~6 h | 编译通过，拿到 .map |
| 4 | 烧录并打通串口 shell | 4~6 h | 串口能敲命令 |
| 5 | 产出启动流程笔记（对照 CubeMX） | 8~10 h | 能画出复位→shell 调用链 |

**你的三件待办**（上一步已给你）：
1. 填 `docs/board-facts.md`
2. 装 Python + scons + arm-none-eabi-gcc
3. 跑克隆脚本

---

## 步骤 1 · 硬件事实与工具链

### 1.1 填 `docs/board-facts.md`（30 分钟，不用电脑）

翻过板子，**念出 PCB 边上的白色丝印**。重点四项：

| 看什么 | 在哪 | 为什么关键 |
|---|---|---|
| 板子版本丝印 | PCB 边缘，形如 `V2.2` / `V3.4` | BSP 外设引脚配置对不上会白折腾一整天 |
| SPI Flash 型号 | 8 脚小芯片，丝印 `W25Qxx` | 决定 `rtconfig` 里 SPI Flash 驱动选择 |
| NAND Flash 型号 | TSOP48 大芯片 | 决定 W7 日志分区与坏块管理方案 |
| 以太网 PHY 型号 | 靠近 RJ45 的方形芯片 | 决定 W9 以太网驱动配置 |

### 1.2 装 Python

从 https://www.python.org/downloads/windows/ 下 **3.12 Windows installer (64-bit)**，安装时：

> ⚠️ **必须勾选 `Add python.exe to PATH`**（默认不勾，这是新手第一大坑）

装完**新开一个** PowerShell（旧窗口不会刷新 PATH）。

### 1.3 装 scons 与 GCC

```powershell
# scons 走清华镜像，比默认源快很多
python -m pip install -i https://pypi.tuna.tsinghua.edu.cn/simple scons
```

GCC 二选一：

| 方案 | 下载 | 说明 |
|---|---|---|
| xPack arm-none-eabi-gcc | https://github.com/xpack-dev-tools/arm-none-eabi-gcc-xpack/releases | 带 Windows 安装向导，不需要管理员权限，推荐 |
| ARM 官方 GNU Toolchain | https://developer.arm.com/downloads/-/arm-gnu-toolchain-downloads | 更"正统"，安装稍麻烦 |

### 1.4 跑自检

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Users\13217\新建文件夹\项目\gateway\scripts\w0-check-toolchain.ps1"
```

**验收门**：输出里没有任何 `[缺失]` 红色条目。

---

## 步骤 2 · 克隆并定位 BSP

```powershell
powershell -ExecutionPolicy Bypass -File "C:\Users\13217\新建文件夹\项目\gateway\scripts\w0-clone-rtthread.ps1"
```

脚本会克隆 RT-Thread（GitHub 失败自动退 Gitee 镜像）、打印 commit、定位
`bsp/stm32/stm32f407-atk-explorer`，并检查 `Kconfig` / `SConstruct` / `SConscript` /
`rtconfig.py` / `board/` 是否齐全。

### 固定版本（重要，别跳过）

`--depth 1` 拿不到 tag。**工程上必须固定版本**，否则半年后你 clone 到的代码和你笔记里的对不上：

```powershell
$rt = "C:\Users\13217\新建文件夹\项目\gateway\external\rt-thread"
git -C $rt fetch --tags --depth 1
git -C $rt tag | Select-Object -Last 15      # 看有哪些稳定版本 tag
git -C $rt checkout <你选定的 tag>            # 例：v5.1.0
git -C $rt log -1 --format="%H %ci %s"        # 记下这个 commit
```

**把 tag + commit 写进 `README.md` 的「版本信息」表。**

**验收门**：`docs/board-facts.md` 四项关键型号填完 + BSP 关键文件齐全。

---

## 步骤 3 · 编译出第一个 .elf

```powershell
$bsp = "C:\Users\13217\新建文件夹\项目\gateway\external\rt-thread\bsp\stm32\stm32f407-atk-explorer"
cd $bsp
scons -j8
```

### `[待核对]` 编译前要确认的三件事

我无法联网确认这个 BSP 的确切配置形态，你打开文件后告诉我真实情况：

1. **`rtconfig.py`** —— 工具链前缀。默认应为 `arm-none-eabi-`。若你机器上 GCC 路径特殊，需要改 `EXEC_PATH`。
2. **`rtconfig.h`** —— 是否已有默认配置。若没有，需先用 `menuconfig` 生成 `.config` 再 `scons --useconfig=.config`。
3. **控制台串口** —— 探索者的 msh 控制台用哪个 UART，以及波特率。打开 `board/` 下的配置文件确认。

> 如果 `scons` 报错说找不到工具链，先确认 `arm-none-eabi-gcc` 在 PATH 里（步骤 1.4 已验证过）。

### 验收门

- 编译**零错误**（警告也记下来，别忽略）
- 产物目录里拿到 `.elf` 和 **`.map`**
- 记录：Flash 占用 / RAM 占用，写进笔记

`.map` 是后面 W7（内存预算）、crash 定位（`hardfault-triage`）的基础，现在就开始留意。

---

## 步骤 4 · 烧录并打通串口 shell

### 4.1 烧录方式

| 方式 | 前提 | 命令示例 |
|---|---|---|
| Keil MDK | 你已装 | 用 RT-Thread 导出的 Keil 工程，或 `scons --target=mdk5` 生成 |
| STM32CubeProgrammer | ST-Link 调试器 | `STM32_Programmer_CLI -c port=SWD -w rtthread.bin 0x08000000 -rst` |
| pyocd | DAPLink 调试器 | `pyocd flash -t stm32f407zg rtthread.hex` |
| openocd | 多种调试器 | 需配 interface/target 脚本 |

**先确认你的调试器是什么型号**（板载还是外接？丝印是什么？）——W0 用 Keil 烧录最省事，命令行工具链留到后面补。

### 4.2 串口终端设置

打开任意串口助手（Keil 自带的、Xshell、MobaXterm、或 VS Code 的 Serial Monitor 插件）：

```
波特率 115200 / 数据位 8 / 停止位 1 / 校验 无 / 流控 无
```

### 4.3 验收门：串口能敲命令

看到 RT-Thread 启动 banner 后，`msh />` 提示符下敲：

| 命令 | 你要能解释的东西 |
|---|---|
| `list_device` | 每一列分别是什么？为什么 LCD / CAN 都在里面？ |
| `free` | total / used / maximum 三者区别，`maximum` 说明什么 |
| `ps` | 每个线程的优先级、栈大小、栈使用率——谁在跑？ |
| `version` | 版本号记下来 |

**这四条命令每一条都要能讲清楚**，不是"敲出来有输出就算过"。讲不清就来问我。

---

## 步骤 5 · 启动流程笔记（W0 的重头戏）

这一步是**你和"只会点灯的初学者"拉开差距的地方**。

### 任务

1. 用 STM32CubeMX 生成一份**同一块板子的裸机工程**（只点灯 + 串口）
2. 对照两者，回答：

| 问题 | 裸机（CubeMX） | RT-Thread |
|---|---|---|
| 从复位到 `main()` 之间发生了什么？ | | |
| `main()` 之前有哪些初始化？谁调用它们？ | | |
| 中断向量表在哪定义？被谁用？ | | |
| 时钟树在哪配置？谁先配置？ | | |
| `main()` 之后进入什么循环？ | | |
| 外设驱动什么时候注册进系统的？ | | |

### 产出

写 `docs/notes-w0-boot.md`，必须包含：

- **一张调用链图**：复位 → 启动文件 → `SystemInit` → `entry`/`rtthread_startup` → … → msh 可用的完整路径
- 上面 6 个问题的答案
- 「RT-Thread 的自动初始化机制」是怎么做到"加了组件就自动跑"的

### 为什么必须做

`cortex-m-lowlevel` 这个技能专门讲这块。面试里问"你了解启动流程吗"，能画出这条链的人极少。这是你 W0 真正要拿下的东西，比点亮屏重要得多。

---

## 常见失败对照表

| 现象 | 最可能的原因 | 处理 |
|---|---|---|
| 敲 `python` 弹出应用商店 | Store 占位符 | 关掉「应用执行别名」里的 python.exe，或重装并勾 PATH |
| `scons: command not found` | pip 装的脚本不在 PATH | 用 `python -m scons`，或把 Python 的 `Scripts` 目录加进 PATH |
| `arm-none-eabi-gcc: not found` | GCC 未装或未进 PATH | 重跑自检脚本，看第 3 节 |
| `scons` 报找不到工具链 | `rtconfig.py` 的 `EXEC_PATH`/前缀不对 | 打开 `rtconfig.py` 看实际值，贴给我 |
| 编译报错缺 `rtconfig.h` | 未生成配置 | 跑 `menuconfig` 生成 `.config`，再 `scons --useconfig=.config` |
| 烧录后串口无输出 | 波特率/串口号/引脚不对；或没复位 | 确认 115200，按复位键，确认是哪个 UART |
| 串口是乱码 | 波特率不对，或 HSE 晶振配置错 | 先试常见波特率；再查 HSE 频率是否为 8MHz |
| 编译过但跑起来 HardFault | 时钟/内存配置与板子不匹配 | 走 `hardfault-triage` 流程，别猜着改代码 |

---

## 卡住了怎么办

**不要硬扛超过半天。** 按这个顺序：

1. 把**完整报错原文**（不要截图，要文字）贴给我
2. 附上你**已经试过什么**
3. 如果是硬件现象，说清板子上哪些灯在闪、串口助手原始输出是什么

我会按 `debug-methodology` 的流程带你排查，而不是直接丢答案——W0 阶段你要学的是**排查方法**，不是拿到能跑的代码。
