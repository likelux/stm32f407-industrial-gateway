# W0 笔记 · RT-Thread 启动流程（待你实机核对后完成）

> **本文件是骨架 + 核对清单，不是成品笔记。**
> 凡标 `[待核对]` 的，我无法在离线环境读到你的 BSP 真实代码，必须你用实机 + 源码确认后填写。
> 凡标 `[已核对来源]` 的，结构来自 RT-Thread 官方文档与社区分析，但仍需与**你的那份源码**对上。

参考来源：
- [RT-Thread 官方 API 参考手册 · 系统初始化](https://www.rt-thread.org/document/api/group___system_init.html)
- [RT-Thread 自动初始化原理详解](https://blog.csdn.net/qq_36310253/article/details/125233779)
- [RT-Thread 是如何启动的（启动流程分析）](https://developer.aliyun.com/article/1315947)
- [RT-Thread API 手册 · System Initialization（英文版）](http://rt-thread.github.io/rt-thread/group__group__system__init.html)

---

## 一、任务说明

用两条路径做**对照实验**，产出这张图：

```
正点原子探索者 STM32F407，从按下复位 到 msh 提示符可用，完整调用链
```

两条路径：
- **A 路径**：STM32CubeMX 生成的裸机工程（只点灯 + 串口）
- **B 路径**：RT-Thread 的 `stm32f407-atk-explorer` BSP

**目标不是抄一张图，而是能回答：同一件事，两边分别在哪一步做的、谁调用的。**

---

## 二、A 路径：裸机（先建立基准）

### 需要读的文件

| 文件 | 作用 | 位置 |
|---|---|---|
| 启动汇编 | 复位入口、向量表、栈顶 | `startup_stm32f407xx.s` |
| 系统初始化 | 时钟树、FPU、向量表重定位 | `system_stm32f4xx.c` |
| 主函数 | 用户入口 | `main.c` |

### 呼叫链（你填）

```
复位
 └─> Reset_Handler                    # 在 ______ 文件
      ├─> ______                       # 关看门狗？(F4 无 IWDG 默认关闭? 核对)
      ├─> ______                       # 数据段/ BSS 段拷贝清零（谁做的？）
      ├─> SystemInit()                 # 在 ______ 文件，做了 ______
      └─> __main  (ARMCLANG/GCC 分别叫什么？ ______)
           └─> main()                  # 用户代码
                └─> ______ 循环         # 裸机的"调度器"是什么
```

### A 路径要回答的问题

1. **向量表**在哪个文件定义？第一项是什么？第二项是什么？
2. `SystemInit()` 里配了哪些东西？**HSE 频率是多少**（与板子晶振核对）？
3. `.data` 段从哪搬到哪？`.bss` 段谁清零？**这段代码在汇编里还是 C 里**？
4. `main()` 返回之后会发生什么？
5. 为什么裸机能"自动"跑 `main()`，但没人写代码调用它？

---

## 三、B 路径：RT-Thread（`[待核对]` 项最多，重点在这里）

### 3.1 先定位你 BSP 里的真实文件

在 BSP 目录下跑这些命令，把**真实路径和行号**填进下表：

```powershell
$bsp = "C:\Users\13217\新建文件夹\项目\gateway\external\rt-thread\bsp\stm32\stm32f407-atk-explorer"

# 找启动汇编
Get-ChildItem $bsp -Recurse -Filter "startup_*.s" | Select-Object FullName

# 找 entry 函数（GCC 路径）
Get-ChildItem "$bsp\..\..\..\components","$bsp\..\..\..\src" -Recurse -Include *.c,*.h |
    Select-String -Pattern "int entry\s*\(" -List | Select-Object Path, LineNumber

# 找 rtthread_startup —— 启动流程的核心
Get-ChildItem "$bsp\..\..\..\src" -Recurse -Include *.c |
    Select-String -Pattern "rtthread_startup" -List | Select-Object Path, LineNumber

# 找自动初始化的宏定义
Get-ChildItem "$bsp\..\..\..\include" -Recurse -Include *.h |
    Select-String -Pattern "INIT_EXPORT|rti_fn" -List | Select-Object Path, LineNumber
```

| 要找的东西 | 你查到的真实路径 | 行号 |
|---|---|---|
| 启动汇编文件 | | |
| `entry()` 定义处 | | |
| `rtthread_startup()` 定义处 | | |
| `INIT_EXPORT` 宏定义处 | | |
| `rti_fn` 段名 / 起止符号 | | |

### 3.2 核对调用链

`[已核对来源]` 的整体结构（**用你的源码逐行核对，标出不一致处**）：

```
复位
 └─> Reset_Handler                      # 启动汇编
      ├─> SystemInit()                  # 时钟树 / FPU
      └─> entry()                       # ← RT-Thread 从这里接管（GCC 路径）
           └─> rtthread_startup()       # 内核总入口
                ├─> rt_hw_interrupt_disable()          # 关中断
                ├─> rt_hw_board_init()                 # 板级初始化
                │    ├─> 系统时钟配置
                │    ├─> 堆内存初始化
                │    │    └─> 若开了组件，会在这里挂载内存堆
                │    ├─> 串口/控制台初始化 ← 串口第一条输出从这来
                │    └─> rt_components_board_init()
                │         └─> 遍历 .rti_fn.1 段（板级初始化）
                ├─> rt_show_version()
                ├─> rt_system_timer_init()             # 系统定时器
                ├─> rt_system_scheduler_init()         # 调度器初始化
                ├─> rt_application_init()              # 创建 main 线程
                │    └─> 创建线程 main_thread_entry
                ├─> rt_system_timer_thread_init()      # 定时器线程
                ├─> rt_thread_idle_init()              # 空闲线程
                └─> rt_system_scheduler_start()        # 启动调度，永不返回
                     └─> 切到 main 线程
                          └─> main_thread_entry()
                               ├─> rt_components_init()      ← 遍历 .rti_fn.3 / .rti_fn.6
                               └─> main()                    ← 你的 main 终于跑了
```

**⚠️ 三个必须核对的点（我无法离线确认，最容易出错的地方）**：

1. **`entry()` 到底叫什么、在哪**
   GCC 路径通常叫 `entry`，MDK(ARMCLANG) 路径用 `$Sub$$main`。
   你的 BSP 用哪个工具链、函数名实际是什么？`______`

2. **`main_thread_entry` 里先跑 `rt_components_init()` 还是先跑 `main()`？**
   这决定了"组件初始化"和"你的代码"谁先执行。填：`______`

3. **`.rti_fn` 段的实际段名和起止符号**
   不同工具链下段名可能带点号前缀（`rti_fn.0` vs `.rti_fn.0`）。
   你的 `.map` 里实际叫什么？`______`

### 3.3 B 路径要回答的问题

1. `rt_hw_board_init()` 里**第一件**做的事是什么？为什么关中断要在它之前？
2. 串口的**第一条输出**是哪个函数打出来的？（提示：不是你的 `main`）
3. 为什么 `rt_system_scheduler_start()` **永不返回**？它最后一句干了什么？
4. `main()` 在 RT-Thread 里是一个**线程**还是一个函数调用？它的栈多大、从哪来？
5. 空闲线程是什么时候创建的？在调度器启动之前还是之后？

---

## 四、自动初始化机制（W0 最值钱的知识点）

### 4.1 核心思想

`[已核对来源]` RT-Thread 用**自定义链接段（链接器符号段）**装一堆初始化函数指针，
启动时遍历这个段挨个调用 —— 这就是"加了组件就自动跑"的实现方式。

### 4.2 你需要自己讲清楚的三件事

| 问题 | 你的答案 |
|---|---|
| `INIT_EXPORT(fn, level)` 宏展开后到底做了什么？ | |
| 段里放的是**函数指针**还是别的？为什么能挨个调用？ | |
| 段的**起止边界**靠什么符号确定？遍历的循环长什么样？ | |

### 4.3 初始化级别顺序

`[已核对来源]` 标准 6 级，**逐级核对顺序与触发时机**：

| 级别 | 宏 | 用途 | 在哪一步被触发 |
|---|---|---|---|
| 0 | `INIT_BOARD_EXPORT` | 板级初始化 | `rt_hw_board_init()` 内 |
| 1 | `INIT_PREV_EXPORT` | 纯软件前置 | |
| 2 | `INIT_DEVICE_EXPORT` | 设备驱动注册 | |
| 3 | `INIT_COMPONENT_EXPORT` | 组件（FS/网络等） | |
| 4 | `INIT_ENV_EXPORT` | 环境类 | |
| 5 | `INIT_APP_EXPORT` | 应用层 | |

**核对任务**：在你的 BSP 里找出**每一级各有哪些函数被注册**（用 `.map` 里的 `.rti_fn.*` 段看，
一目了然）。这比读代码快得多。

```powershell
# 编译出 .map 后，搜初始化段
Select-String -Path "<你的>.map" -Pattern "rti_fn" | Select-Object -First 40
```

### 4.4 为什么要设计成这样（面试会问）

用你自己的话写 3~5 句，关键词要考虑进去：

- 解耦（驱动不需要知道谁调用自己）
- 可裁剪（不编译就不在段里）
- 顺序可控（级别划分）

---

## 五、产出与验收

### 必须交付

**本文件填完**，且包含：
1. A / B 两条完整调用链（带**真实文件路径 + 行号**）
2. §3.1 表格里 5 个 `[待核对]` 项的真实值
3. §3.2 里三个 ⚠️ 重点的确切答案
4. §4.2 三个问题的答案
5. §4.3 每级初始化函数的实例（从 `.map` 里抄）
6. §4.4 的面试口径总结

### 验收标准（自测，答不出就不算过）

| # | 问题 | 能答 |
|---|---|---|
| 1 | 从复位到 `msh` 可用，经过哪几个关键函数？ | ☐ |
| 2 | 串口第一行输出是哪个函数打的？ | ☐ |
| 3 | `.rti_fn` 段里是什么？怎么被遍历的？ | ☐ |
| 4 | 为什么 `main()` 在 RT-Thread 里是个线程？ | ☐ |
| 5 | 同一个外设，CubeMX 和 RT-Thread 分别在什么阶段初始化？ | ☐ |
| 6 | `rt_hw_board_init()` 为什么要先关中断？ | ☐ |

**6 题全过才进 W2。** 有答不出的，把问题编号发我，我按 `embedded-tutor` 的方式带你推，
不直接给答案。

---

## 六、常见误解（先看一遍，避免踩）

| 误解 | 实际 |
|---|---|
| "RT-Thread 的 `main()` 就是 C 的 `main()`" | 它是被创建出来的**线程入口**，栈是独立的 |
| "`rt_hw_board_init()` 只配时钟" | 它还管堆内存、控制台、板级初始化遍历 |
| "组件初始化在调度器启动前" | 多数在 `main_thread_entry` 里，即**调度器已运行之后** |
| "自动初始化就是宏调用函数" | 宏只是**把函数指针放进段**；真正调用发生在启动遍历时 |
| "MDK 和 GCC 启动路径一样" | 函数名和入口机制不同（`$Sub$$main` vs `entry`），必须核对 |
