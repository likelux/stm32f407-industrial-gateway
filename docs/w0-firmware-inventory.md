# W0 固件基线快照

> **归档日期**：2026-09-14
> **用途**：这是项目的"出厂状态快照"。以后任何改动都要跟这份基线对比 ——
> **没有基线，就无法判断"变化是好是坏"。**
>
> 生成方式：Keil Rebuild + ST-Link 烧录 + 串口 COM4 @115200

---

## 1. 固件版本

```
 \ | /
- RT -     Thread Operating System
 / | \     5.2.2 build Sep 14 2026 15:30:37
 2006 - 2024 Copyright by RT-Thread team
```

| 项 | 值 |
|---|---|
| RT-Thread 版本 | **v5.2.2**（tag，commit `ddf52e2c`，2025-10-31） |
| 编译时间戳 | `Sep 14 2026 15:30:37` |
| 编译器 | ARMCC V5.06 update 5 (build 528) |
| 工具链路径 | `D:\keilv5\ARM\ARM\ARMCC\Bin` |
| 调试器 | ST-Link（`STLink\ST-LINKIII-KEIL_SWO.dll`） |

## 2. 固件体积基线

```
Program Size: Code=134570  RO-data=12766  RW-data=1608  ZI-data=47504
```

| 段 | 字节 | 占 1MB Flash / 128KB RAM |
|---|---|---|
| Code | 134,570 | — |
| RO-data | 12,766 | — |
| **Code + RO（Flash）** | **147,336** | **14.0%** |
| RW-data | 1,608 | — |
| ZI-data | 47,504 | — |
| **RW + ZI（RAM）** | **49,112** | **37.4%** |

> ⚠️ 注意：`RT_NAME_MAX` 已由 12 改为 16（见第 7 节），
> 这会使 ZI-data 略微增加（约 +130 字节）。上表是改动**之前**的数据。

## 3. 内存基线（`free`）

```
total    : 81800
used     : 11048
maximum  : 11112
available: 70752
```

| 项 | 值 | 占比 |
|---|---|---|
| 堆总大小 | 81,800 字节 | — |
| 当前使用 | 11,048 字节 | 13.5% |
| **历史峰值** | **11,112 字节** | **13.6%** |
| 剩余可用 | 70,752 字节 | — |

**怎么用这份基线**：
- 只要 `used` 持续上涨且不回落 → **内存泄漏**
- `maximum` 接近 `total` → 存在内存使用尖峰，高负载下会 `malloc` 失败
- 每加一个功能模块，对比 `used` 涨了多少

## 4. 线程基线（`ps`）

```
thread           pri  status      sp     stack size max used left tick   error    tcb addr
tshell            20  running 0x000000a4 0x00001000    10%   0x00000006 OK       0x2000da68
tcpip             10  suspend 0x000000d4 0x00000400    20%   0x00000014 EINTRPT  0x2000d350
etx               12  suspend 0x000000a4 0x00000400    16%   0x00000010 EINTRPT  0x2000b038
erx               12  suspend 0x000000a4 0x00000400    16%   0x00000010 EINTRPT  0x2000b540
sys workq         23  suspend 0x000000ac 0x00000800    08%   0x0000000a OK       0x2000c998
tidle0            31  ready   0x00000064 0x00000400    11%   0x0000000f OK       0x20000e70
main              10  suspend 0x000000a4 0x00000800    16%   0x00000009 EINTRPT  0x2000c068
```

| 线程 | 优先级 | 栈大小 | **栈使用率** | 谁创建的 | 职责 |
|---|---|---|---|---|---|
| `tshell` | 20 | 4096 | **10%** | FinSH | 串口 shell（你敲命令的地方） |
| `tcpip` | 10 | 1024 | **20%** | lwIP | TCP/IP 协议栈主线程 |
| `etx` | 12 | 1024 | **16%** | lwIP | 以太网发送 |
| `erx` | 12 | 1024 | **16%** | lwIP | 以太网接收 |
| `sys workq` | 23 | 2048 | **8%** | 内核 | 系统工作队列 |
| `tidle0` | **31** | 1024 | **11%** | 内核 | **空闲线程（优先级最低）** |
| `main` | 10 | 2048 | **16%** | 内核 | 用户 main |

**关键观察**：

1. **优先级数字越小越高**。`tidle0` 是 31（最低），`tcpip`/`main` 是 10（最高）
2. **所有栈使用率都在 20% 以下**，余量充足
3. `main` 显示 `suspend` 是**正常的** —— 它在 `rt_thread_mdelay()` 里主动挂起
4. `EINTRPT` = 被中断唤醒，正常状态

**怎么用这份基线**：
- 加新线程后，如果某个 `max used` 超过 **80%** → 加大该线程栈
- 出现随机崩溃 → 先看是不是某个线程栈溢出

## 5. 设备基线（`list device`）

```
device                   type         ref count
---------------- -------------------- ----------
i2c2             I2C Bus              0
uart1            Character Device     2
pin              Pin Device          0
```

| 设备 | 类型 | ref count | 说明 |
|---|---|---|---|
| `uart1` | Character Device | 2 | 串口1；console + FinSH 各打开一次 |
| `i2c2` | I2C Bus | 0 | 已注册未打开 |
| `pin` | Pin Device | 0 | GPIO，`main.c` 的 `rt_pin_mode` 用它 |

> `ref count` = 引用计数，`open()` +1、`close()` -1。

### ⚠️ 当前未启用的外设（后续阶段需要）

对照 `rtconfig.h` 里启用的开关：

```
BSP_USING_USB_TO_USART      ✅
BSP_USING_GPIO              ✅
BSP_USING_UART / UART1      ✅
BSP_USING_I2C2              ✅
```

| 项目阶段需要 | 当前状态 | 需要增加的配置 |
|---|---|---|
| **W4~W5 CANopen** | ❌ CAN 未启用 | `RT_USING_CAN` + `BSP_USING_CAN` |
| **W7~W8 掉电存储** | ❌ NAND/SPI Flash 未启用 | `BSP_USING_SPI` + `BSP_USING_FS` 等 |
| **W9~W10 Modbus TCP / MQTT** | ❌ 以太网设备未启用 | `BSP_USING_ETH`（lwIP 已编译但无网卡） |
| **W11 LVGL** | ❌ LCD 未启用 | `BSP_USING_LCD` / `BSP_USING_LTDC` |

**这是 RT-Thread 的"可裁剪性"**：默认精简，按需开启。**不是错误，是设计。**

## 6. shell 命令基线（`help`）

```
pin              - pin [option]
reboot           - Reboot System
clear            - clear the terminal screen
version          - show RT-Thread version information
list             - list objects
ls               - List information about the FILEs.
cp               - Copy SOURCE to DEST.
mv               - Rename SOURCE to DEST.
cat              - Concatenate FILE(s)
rm               - Remove(unlink) the FILE(s).
cd               - Change the shell working directory.
pwd              - Print the name of the current working directory.
mkdir            - Create the DIRECTORY.
mkfs             - format disk with file system
mount            - mount <device> <mountpoint> <fstype>
umount           - Unmount the mountpoint
df               - disk free
echo             - echo string to file
tail             - print the last N - lines data of the given file
help             - RT-Thread shell help
ps               - List threads in the system
free             - Show the memory usage in the system
backtrace        - print backtrace of a thread
ifconfig         - list the information of all network interfaces
ping             - ping network host
dns              - list and set the information of dns
netstat          - list the information of TCP / IP
```

**按功能分组**：

| 组 | 命令 | 说明 |
|---|---|---|
| 文件系统 | `ls cp mv cat rm cd pwd mkdir mkfs mount umount df echo tail`（14 条） | DFS 框架完整启用 |
| 网络 | `ifconfig ping dns netstat`（4 条） | lwIP 启用 |
| 调试 | `ps free backtrace list` | 最常用 |
| GPIO | `pin` | 直接操作引脚，调外设很方便 |
| 系统 | `reboot clear version help` | |

**`list` 的 10 个子命令**（= RT-Thread 内核对象全貌）：

```
list thread     线程          list mailbox    邮箱
list timer      定时器        list msgqueue   消息队列
list sem        信号量        list mempool    内存池
list event      事件集        list device     设备      ← 最常用
list mutex      互斥量        list fd         文件描述符
```

**注意**：`list_device` 这种写法在 v5.2.2 里已不存在，改为 `list device`。

## 7. 本次为启动成功所做的修改

### ① `rtconfig.h`：`RT_NAME_MAX` 12 → 16

**现象**：固件启动时断言失败，LED 不闪、无 shell。

```
[E/kernel.obj] Object name i2c_bus_lock exceeds RT_NAME_MAX=12, consider increasing RT_NAME_MAX.
(obj_name_len <= RT_NAME_MAX - 1) assertion failed at function:rt_object_init, line number:402
```

**根因**：`components/drivers/i2c/dev_i2c_core.c:27`

```c
rt_mutex_init(&bus->lock, "i2c_bus_lock", RT_IPC_FLAG_PRIO);
```

互斥量名 `i2c_bus_lock` 是 **13 字符**，超过 `RT_NAME_MAX=12`。
`rt_object_init()` 里的断言检查 `obj_name_len <= RT_NAME_MAX - 1` 失败并中止启动。

**修法**：改配置而非改上游代码

```c
#define RT_NAME_MAX 16
```

**代价**：每个内核对象多占 4 字节；本工程约 33 个对象 → **约 +132 字节 RAM**。

**为什么选改配置**：
- `RT_NAME_MAX` 本来就是给人调的（报错信息也这么建议）
- 不动 RT-Thread 上游代码，升级不受影响
- 一次改完，后续不会再被这类问题卡住

**排查时做过的事**：全量扫描了 `components/`、`libcpu/`、`src/` 里所有
`rt_*_init/create` 的名字长度，确认**只有 `i2c_bus_lock` 一处超长**
（另两处 `sdhci_data_timer`、`_timeout_mutex` 在未编译的文件里），所以改配置能一次解决。

### ② Keil 工程由 `scons --target=mdk5` 重新生成

原 `project.uvprojx` 是手工维护的，存在三处路径问题（详见 `lessons-learned.md`）。

### ③ Keil Utilities 页改用 ST-Link 下载

生成的工程默认 `Flash2=BIN\UL2CM3.DLL`（ULINK2），需改为
`Use Debug Driver`（ST-Link Debugger），否则报 `Flash Download failed - Cortex-M4`。

---

## 8. 硬件与连接基线

| 项 | 值 |
|---|---|
| 开发板 | 正点原子探索者 STM32F407，丝印 `ALIENTEK EXPLORER STM32F407 V3.4` |
| 主控 | STM32F407ZGTx（Keil 工程里确认） |
| 调试器 | ST-Link（系统识别为 `STM32 STLink`） |
| 串口 | **COM4**，`USB-SERIAL CH340`，**115200 8N1** |
| 串口工具 | sscom32（`D:\51\HC6800-ES V2.0\常用辅助开发软件\串口调试助手\sscom32.exe`） |
| 串口要点 | **必须勾"加回车换行"**，否则命令发出但 msh 一直等换行 |
| LED | `main.c` 点 **PF9**，1 秒周期闪烁（亮 0.5s / 灭 0.5s） |

**串口设备注意**：系统里另有一个 `USB 串行设备 (COM3)` 状态为 `Unknown`（驱动异常），
**不要用它**，用 `COM4`。

---

## 9. 对比思考：FreeRTOS 有这些吗

| 能力 | RT-Thread | FreeRTOS |
|---|---|---|
| `list thread/sem/mutex/timer/msgqueue` | ✅ | ⚠️ 有对应机制，但无统一运行时查询命令 |
| **`list device`（设备框架）** | ✅ | ❌ **没有设备概念** |
| `list fd`（文件描述符） | ✅ | ❌ |
| 串口 shell | ✅ 内置 msh | ❌ 需自行集成 CLI |
| 内存/线程运行时自省 | ✅ `free` / `ps` / `backtrace` | ⚠️ 需自行实现 |

**这是"RT-Thread 给一个操作系统，FreeRTOS 给一个调度器"的具体体现。**

---

## 10. 【补充 2026-10-08】GCC 路径基线（启用 CAN + 以太网之后）

> **为什么要单列一节**：第 2 节的数字是 **Keil / ARMCC** 编出来的，
> 而 GCC（scons）的优化等级、调试信息、库实现都不同 ——
> **两套工具链的数字不能直接比**。基线必须按工具链分开记，否则"变化"会被误读成"代码变胖了"。

**构建方式**：`scripts\build-rtthread.cmd`
（GCC 10.3-2021.10 / newlib 4.1.0 / `rtconfig.py` 的 `BUILD='debug'` → `-O0 -g`）

```
Memory region         Used Size  Region Size  %age Used
            CODE:      245640 B         1 MB     23.43%
            RAM1:       51192 B       128 KB     39.06%
   text    data     bss     dec     hex filename
 245640    2820   48368  296828   4877c rt-thread.elf
```

| 项 | GCC（本节，**含 CAN + 以太网**） | Keil（第 2 节，**两者都还没有**） | 可比性 |
|---|---|---|---|
| Flash（text） | 245,640 B | 134,570 + 12,766 = 147,336 B | ❌ **不可比**：GCC 是 `-O0 -g`（带调试信息），ARMCC 走了优化 |
| RAM（data + bss） | **51,188 B（39.06%）** | **49,112 B（37.4%）** | ✅ 可比 → **+2,076 B** |
| RAM 增量来源 | —— | —— | CAN 设备 + 以太网（netdev / PHY / lwIP 以太网缓冲）+ 新增应用代码 |

**怎么用这份基线**

- 以后每加一个模块，**只看 RAM 增量**（`data + bss`）—— 它与优化等级基本无关；
- **Flash 必须在同一工具链、同一优化等级下比**。想公平比较 Flash 占用，
  把 `rtconfig.py` 的 `BUILD` 改成 `'release'`（→ `-O2`）再编一次，两者同时记。

### ✅ 上板验证记录（2026-10-08 13:2x，Keil 烧录，串口 COM4）

```
msh />list device
device                   type         ref count
---------------- -------------------- ----------
e0               Network Interface    1        <- 以太网真正生效的证据
i2c2             I2C Bus              0
can1             CAN Device           0
uart1            Character Device     2
pin              Pin Device           0

msh />ifconfig
network interface device: e0 (Default)
MTU: 1500
MAC: 00 80 e1 18 32 34
FLAGS: UP LINK_UP INTERNET_DOWN DHCP_ENABLE ETHARP BROADCAST IGMP
ip address: 0.0.0.0      <- 预期：DHCP 开着且无服务器
gw address: 0.0.0.0
net mask  : 0.0.0.0

msh />can_test_init
CAN1 gpio ready : PD0/PD1 as AF9
can1 found
can1 opened
set loopback : 0
canrx thread starup!

msh />can_burst 5
write ret : 16      ×5        <- 16 是【字节数】不是帧数（sizeof(rt_can_msg)）
RX id :123  IDE : 0 LEN: 8 data: 020 021 022 023 024 025 026 027
cam_brust done                <- 提示信息本身有错别字（待修）

msh />free
total    : 80576     used     : 26952
maximum  : 27352     available: 53624
```

| 项 | W0 基线（无 ETH/CAN） | 本次实测 | 判读 |
|---|---|---|---|
| `free` total | 81,800 | 80,576 | −1,224（静态占用变大 → 堆变小） |
| `free` used | 11,048 | 26,952 | **+15,904**（以太网驱动+lwIP+CAN 线程栈） |
| `free` maximum | 11,112 | 27,352 | 占总量 34%，余量充足 |
| `list device` | 无 `e0` | **有 `e0`** | ✅ 以太网配置恢复成功 |
| CAN 回环 | 未跑通（命令会崩） | 收到 0x123 / 8 字节 / 数据 00~07 正确 | ✅ `#15`/`#16` 修复生效 |

**记录下来的两个待查现象**（不要现在动，等有条件时再查）：

1. **没插网线却报了 `LINK_UP`** —— 物理上不该出现。怀疑与 LAN8720A 的 link 状态位
   "读一次即清零"（latching）特性有关，而 `drv_eth.c:415` 只读了一次
   `PHY_BASIC_STATUS_REG`。等有网线时验证：若"显示 LINK_UP 但 ping 不通"，就从这条查。
2. **静态 IP `192.168.1.30` 不生效** —— 因为 `RT_LWIP_DHCP`（`rtconfig.h:221`）是开着的。
   lwIP 在 DHCP 开启时不使用静态地址。W9 要用固定 IP 时，先关 DHCP。
   （`docs/TODO.md` 里"板子默认 192.168.1.30"那条备注也要同步修正。）

**顺带发现的两个"输出会骗人"**（属于代码可读性问题，已记入 `TODO.md`）：

- `"data: 02%x"` 写法反了，正确是 `"%02x"`。所以打印出的 `020 021 022` 里，
  前两个字符是字面量 `02`，真实数据是 `00 01 02 … 07`。
- 多线程同时 `rt_kprintf` 会造成**输出交错**（本次实测：`wRX id :123 … 0X id :123 IDE22`），
  日志不可信 —— 这是 W7 日志模块要解决的正式课题。
