# W0 笔记 · RT-Thread 启动流程

> **状态**：骨架已由源码实证填满（2026-09-14）。
> 所有路径与行号均来自**本项目实际源码**，非文档抄录。
> 标 `【你要填】` 的部分需要你自己讲清楚，答案不在本文件。
>
> 项目布局（2026-09-14 方案 2 重构后）：
> - 固件工程：`D:\Gateway\gateway\firmware\`
> - RT-Thread 源码：`D:\Gateway\gateway\external\rt-thread\`

---

# 一、完整调用链（源码实证版）

```
【硬件】上电 / 按复位
    │
    │  CPU 从向量表第 2 项读取地址（第 1 项是栈顶）
    ▼
Reset_Handler                         firmware\packages\stm32f4_cmsis_driver-latest
    │                                   \Source\Templates\gcc\startup_stm32f407xx.s
    │
    ├─> SystemInit()                   ← CMSIS 提供，配时钟树/FPU/向量表
    │
    ├─> __libc_init_array()            ← GCC 运行库：遍历 .init_array 调用构造函数
    │
    ├─> entry()                        external\rt-thread\src\components.c:160
    │       └─ rtthread_startup()
    │
    ▼
rtthread_startup()                     components.c:238
    │
    ├─1─> rt_hw_local_irq_disable()                    :243  ← 关中断
    │
    ├─2─> rt_hw_board_init()           libraries\HAL_Drivers\drv_common.c:176
    │       ├─ SystemClock_Config()                      :192  ← HSE/PLL 时钟树
    │       ├─ rt_system_heap_init(HEAP_BEGIN, HEAP_END)  :196  ← 内存堆
    │       ├─ rt_console_set_device("uart1")             :209  ← 绑定控制台
    │       │     └─ 现在开始，rt_kprintf 能输出到串口了
    │       └─ rt_components_board_init()                 :219  ← 遍历 .rti_fn.1
    │
    ├─3─> rt_show_version()                            :251
    │       └─ ★ 串口打印 " \ | /  - RT -  Thread Operating System 5.2.2 ..."
    │            这是你上电后看到的第一段输出，来源就在这
    │
    ├─4─> rt_system_timer_init()                       :254  ← 系统定时器链表
    ├─5─> rt_system_scheduler_init()                   :257  ← 就绪优先级位图
    ├─6─> rt_application_init()                        :265
    │       └─ rt_thread_create("main", main_thread_entry, RT_NULL,
    │                           RT_MAIN_THREAD_STACK_SIZE,   ← 2048 字节
    │                           RT_MAIN_THREAD_PRIORITY, 20) ← 优先级 10
    │          + rt_thread_startup(tid)   ← 只是置为就绪，还没跑
    ├─7─> rt_system_timer_thread_init()                :268  ← 定时器线程
    ├─8─> rt_thread_idle_init()                        :271  ← 空闲线程（优先级 31）
    ├─9─> rt_thread_defunct_init()                     :274  ← 回收线程
    │
    └─10-> rt_system_scheduler_start()                 :281  ← 启动调度，永不返回
              └─ 切换到最高优先级就绪线程
                 → 此时 main 线程优先级 10 最高 → 切到它
                    （注：tshell 优先级 20，tcpip 10，与 main 同级）
    │
    ▼
main_thread_entry()                    components.c:181
    │
    ├─> rt_components_init()                           :188
    │       └─ 遍历 .rti_fn.3 / .rti_fn.4 / .rti_fn.5 / .rti_fn.6
    │          ├─ 设备驱动注册（I2C2、pin 等）
    │          ├─ 组件初始化（DFS 文件系统、lwIP 协议栈）
    │          ├─ 环境类初始化
    │          └─ 应用层初始化
    │              ★ FinSH（msh）就是在这里起来的
    │
    └─> main()                                         :201
            └─ 你的 applications\main.c → LED 闪烁循环
```

---

# 二、关键事实核对表（源码实证）

## 2.1 五个待核对项 —— 全部已确认

| 要找的东西 | 真实路径 | 行号 |
|---|---|---|
| **启动汇编** | `firmware\packages\stm32f4_cmsis_driver-latest\Source\Templates\gcc\startup_stm32f407xx.s` | — |
| **`entry()` 定义** | `external\rt-thread\src\components.c` | **160** |
| **`rtthread_startup()` 定义** | `external\rt-thread\src\components.c` | **238** |
| **`INIT_EXPORT` 宏定义** | `external\rt-thread\include\rtdef.h` | **140 / 152 / 165 / 170 / 175**（5 个分支） |
| **`.rti_fn` 段名与符号** | `rtdef.h` 用 `rt_section(".rti_fn." level)`，见 `rt_init_desc` 结构 | **167 / 171** |

## 2.2 三个 ⚠️ 重点 —— 全部已确认

### ① `entry()` 叫什么、在哪？

**三套工具链三个入口，靠条件编译选择**（`components.c:140-165`）：

| 工具链 | 函数名 | 行号 | 机制 |
|---|---|---|---|
| **ARMCC（Keil）** | `$Sub$$main()` | **143** | 链接器符号替换：把 `main` 替换成 `$Sub$$main`，其中再调 `$Super$$main()` 拿回真正的 main |
| IAR | `__low_level_init()` | 151 | IAR cstartup 自动调用 |
| **GCC** | **`entry()`** | **160** | **需要链接参数 `-eentry`** 指定入口 |

**本项目的实际问题**：
- **Keil 编译** → 走 `$Sub$$main` 分支
- **GCC 编译** → 走 `entry` 分支，由 `rtconfig.py` 的 `LFLAGS` 里 `-u,Reset_Handler` 等参数配合

**这解释了一个重要现象**：同一个 `components.c`，用 Keil 编和用 GCC 编，**跑的是不同分支的代码**。这就是为什么 BSP 里要针对工具链分别配链接脚本（`link.sct` / `link.lds`）。

### ② `main_thread_entry` 里先跑谁？

**`components.c:181-203`，顺序明确**：

```c
static void main_thread_entry(void *parameter)
{
    extern int main(void);
#ifdef RT_USING_COMPONENTS_INIT
    rt_components_init();          /* ← 先跑组件初始化（L188） */
#endif
    /* invoke system main function */
    main();                        /* ← 再跑你的 main（L201） */
}
```

**答案：先 `rt_components_init()`，后 `main()`。**

**为什么重要**：FinSH（msh shell）是在 `rt_components_init()` 里通过 `INIT_APP_EXPORT` 起来的。所以：

```
你的 main() 执行时，msh 已经在跑了
```

**这解释了 `ps` 输出里的一个现象**：`tshell` 线程和 `main` 线程同时存在，且 `tshell` 优先级 20、`main` 优先级 10。

### ③ `.rti_fn` 段的实际段名与遍历方式

**`rtdef.h:167`（GCC 分支）**：

```c
rt_used const struct rt_init_desc __rt_init_desc_##fn rt_section(".rti_fn." level) = \
    { level, fn };
```

**段名格式**：`.rti_fn.<level>`，其中 level 是字符串 `"1"` 到 `"6"`。

**六个级别与宏的对应**（`rtdef.h:179-198`）：

| level | 宏 | 行号 |
|---|---|---|
| `"1"` | `INIT_BOARD_EXPORT` | 179 |
| `"2"` | `INIT_PREV_EXPORT` | 190 |
| `"3"` | `INIT_DEVICE_EXPORT` | 192 |
| `"4"` | `INIT_COMPONENT_EXPORT` | 194 |
| `"5"` | `INIT_ENV_EXPORT` | 196 |
| `"6"` | `INIT_APP_EXPORT` | 198 |

**⚠️ 注意与骨架原先的差异**：骨架里写的是 **0~5** 六级，实际源码是 **1~6**。以源码为准。

**起止边界符号**：段本身靠链接脚本里自动生成的 `__rti_fn_start` / `__rti_fn_end` 一类符号界定，
遍历循环在 `components.c` 的 `rt_components_init()` 与 `rt_components_board_init()` 里。
（`【你要填】`：把这两个函数的实现读一遍，写出遍历循环的代码。）

---

# 三、B 路径要回答的问题（源码已给出答案要点）

| # | 问题 | 答案要点 | 源码位置 |
|---|---|---|---|
| 1 | `rt_hw_board_init()` 里第一件事是什么？ | `SystemClock_Config()` —— 先配时钟，因为后面串口波特率、Flash 等待周期全依赖它 | `drv_common.c:192` |
| 2 | 为什么关中断要在它之前？ | `components.c:243` 的 `rt_hw_local_irq_disable()` 在 `rt_hw_board_init()` 之前。此时时钟、中断控制器都还没配好，若此期间来中断，向量表和 NVIC 尚未就绪，行为未定义 | `components.c:243` |
| 3 | 串口第一条输出是谁打的？ | **`rt_show_version()`**（`components.c:251`）。它能打印，是因为 `rt_hw_board_init()` 里的 `rt_console_set_device("uart1")` 已经把控制台绑到串口了 | `components.c:251` + `drv_common.c:209` |
| 4 | 为什么 `rt_system_scheduler_start()` 永不返回？ | 它最后做**上下文切换**：把栈指针切到目标线程的栈，然后跳进该线程。**调用它的那个上下文已经不存在了**，所以"返回"没有意义。末尾的 `return 0;` 永远不会执行 | `components.c:281-284` |
| 5 | `main()` 是线程还是函数调用？栈多大、从哪来？ | 是**线程**。栈由 `rt_thread_create` 从**堆**里分配（因为开了 `RT_USING_HEAP`），大小 `RT_MAIN_THREAD_STACK_SIZE` = **2048 字节**，优先级 `RT_MAIN_THREAD_PRIORITY` = **10** | `components.c:214-215` |
| 6 | 空闲线程何时创建？ | `rt_thread_idle_init()`，在**调度器启动之前**（`components.c:271` 早于 `:281`）。但它是**被启动后**才可能运行 | `components.c:271` |

---

# 四、自动初始化机制

## 4.1 `INIT_EXPORT` 宏展开做了什么（`rtdef.h:165-171`，GCC 分支）

```c
#define INIT_EXPORT(fn, level)                                              \
    RT_USED const char __rti_level_##fn[] = ".rti_fn." level;               \
    RT_USED const init_fn_t __rt_init_##fn rt_section(".rti_fn." level) = fn
```

**展开后产生两个符号**：

1. `__rti_level_<fn>[]` —— 一个字符串常量，内容就是段名 `.rti_fn.1`
   （作用是让链接器保留这段，实际运行时不读它）
2. `__rt_init_<fn>` —— 一个**函数指针**，被放进 `.rti_fn.<level>` 段

**关键理解**：

> **宏只是"把函数指针放进链接段"，没有调用任何函数。**
> 真正的调用发生在启动时遍历这个段的时候。

## 4.2 三个待答问题

| 问题 | 提示 | `【你要填】` |
|---|---|---|
| 段里放的是函数指针还是别的？为什么能挨个调用？ | 看 `rt_section(".rti_fn." level) = fn`，`fn` 本身就是 `init_fn_t` 类型 | |
| 段里额外还放了什么？ | 对比 `rt_init_desc` 结构（`rtdef.h:141-144`）与纯指针版本（`:167-171`）的差异 | |
| 起止边界靠什么符号确定？遍历循环长什么样？ | 读 `components.c` 的 `rt_components_init()` 与 `rt_components_board_init()` | |

## 4.3 各级别触发时机

| 级别 | 宏 | 触发时机 | 源码位置 |
|---|---|---|---|
| **1** | `INIT_BOARD_EXPORT` | **调度器启动前**，在 `rt_hw_board_init()` 内被 `rt_components_board_init()` 遍历 | `drv_common.c:219` |
| 2 | `INIT_PREV_EXPORT` | `rt_components_init()` 内 | `components.c:188` |
| 3 | `INIT_DEVICE_EXPORT` | 同上（设备驱动注册） | 同上 |
| 4 | `INIT_COMPONENT_EXPORT` | 同上（FS/网络等组件） | 同上 |
| 5 | `INIT_ENV_EXPORT` | 同上 | 同上 |
| 6 | `INIT_APP_EXPORT` | 同上 —— **FinSH/msh 在这里起来** | 同上 |

**为什么级别 1 单独在调度器之前跑？**
因为板级初始化（时钟、内存、控制台）是后面一切的前提。而 2~6 依赖调度器与堆，所以放到 `main` 线程里跑。

## 4.4 为什么要这么设计

`【你要填】` 用你自己的话写 3~5 句，要覆盖：
- **解耦**：驱动自己"声明"要被初始化，不需要有人手工维护一张调用表
- **可裁剪**：不开的组件不编译 → 不进段 → 自动不执行
- **顺序可控**：靠 level 分层，不靠人记调用顺序

---

# 五、实测验证：用你自己的板子核对

## 5.1 用 `.map` 看每一级注册了哪些函数（最直观）

```powershell
# Keil 编出来的 map
Select-String -Path "D:\Gateway\gateway\firmware\build\keil\Obj\rt-thread.map" `
              -Pattern "rti_fn" | Select-Object -First 40

# GCC 编出来的 map（符号更完整，推荐）
Select-String -Path "D:\Gateway\gateway\firmware\rt-thread.map" `
              -Pattern "rti_fn" | Select-Object -First 60
```

`【你要填】`：从 map 里抄出**每一级各有哪些函数被注册**。

## 5.2 用 shell 间接验证

```
msh /> ps            ← 应该看到 tidle0（空闲线程，优先级 31）
msh /> list device   ← 设备是 rt_components_init() 里注册的
msh /> list timer    ← 定时器是 rt_system_timer_init() 建的
```

**这三个命令的输出，都能对应到启动链上的某一步。** 这就是"启动流程不是纸上谈兵"的证明。

---

# 六、A 路径：与裸机（CubeMX）对照

`【你要填】` —— 两种做法，选一种：

| 做法 | 说明 |
|---|---|
| **A1** | 用 STM32CubeMX 生成一份同板子的裸机工程（只点灯 + 串口），对照读 |
| **A2** | 直接读 `firmware\board\CubeMX_Config\` —— **这个 BSP 里的 CubeMX 配置就是现成的裸机代码**，不用另外生成 |

**推荐 A2**，因为：

- 零成本，目录已有
- 而且能回答一个关键问题：**同一个 CubeMX 生成的代码，在裸机里由谁调用？在 RT-Thread 里由谁调用？**

对照表（`【你要填】`）：

| 问题 | 裸机（CubeMX） | RT-Thread |
|---|---|---|
| 从复位到 `main()` 之间发生了什么 | | |
| `main()` 之前有哪些初始化？谁调用 | | |
| 中断向量表在哪定义 | | |
| 时钟树在哪配置？谁先配置 | | |
| `main()` 之后进入什么循环 | | |
| 外设驱动什么时候注册进系统 | 无"注册"概念，直接操作寄存器 | |

---

# 七、验收自测

| # | 问题 | 能答 |
|---|---|---|
| 1 | 从复位到 `msh` 可用，经过哪几个关键函数？ | ☐ |
| 2 | 串口第一行输出是哪个函数打的？ | ☐ |
| 3 | `.rti_fn` 段里是什么？怎么被遍历的？ | ☐ |
| 4 | 为什么 `main()` 在 RT-Thread 里是个线程？ | ☐ |
| 5 | 同一个外设，CubeMX 和 RT-Thread 分别在什么阶段初始化？ | ☐ |
| 6 | `rt_hw_board_init()` 为什么要先关中断？ | ☐ |

**6 题全过才进 W2。**

---

# 八、常见误解（已在源码上验证）

| 误解 | 实际（源码依据） |
|---|---|
| "RT-Thread 的 `main()` 就是 C 的 `main()`" | ❌ 它是 `rt_thread_create` 创建的**线程入口** `main_thread_entry`，栈 2048 字节从堆分配（`components.c:214`） |
| "`rt_hw_board_init()` 只配时钟" | ❌ 它还管堆（`:196`）、控制台（`:209`）、板级初始化遍历（`:219`） |
| "组件初始化在调度器启动前" | ❌ 在 `main_thread_entry` 里，即**调度器已运行之后**（`components.c:188`） |
| "自动初始化就是宏调用函数" | ❌ 宏只**把函数指针放进段**（`rtdef.h:167`），真正调用在启动遍历时 |
| "MDK 和 GCC 启动路径一样" | ❌ 入口函数不同：`$Sub$$main`（`:143`）vs `entry`（`:160`），而且**链接机制完全不同** |
| "`.rti_fn` 有 0~5 级" | ❌ 源码是 **1~6 级**（`rtdef.h:179-198`） |

---

# 九、本次排查中用到的实证方法（值得复用）

这份笔记的每一条都有源码行号，方法是：

```
1. 用 grep 在源码树里搜函数名/宏名 → 拿到文件+行号
2. 读该行上下文 → 看清实现和条件编译分支
3. 交叉验证：从 shell（ps/list/free）看到的现象，能否对上启动链的某一步
4. 有疑问就查证，不靠记忆和文档
```

**这与 `debug-methodology` 的"不观测，不下结论"是同一条原则。**

**反面教训**：本次 GCC 编译排查中，曾把 `O_DIRECTORY` 报错**过早**归因于"newlib 版本代差"，
换了工具链才发现错误一模一样 —— **真正的根因是 `rtconfig.py` 的 `EXEC_PATH` 少了 `\bin`**。
详见 `lessons-learned.md`。
