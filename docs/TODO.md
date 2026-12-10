# 待办与阻塞项

> 建立：2026-09-14
> 用途：记录**做了一半**或**被外部条件阻塞**的事，避免几周后遗忘。
> 规则：解锁后把条目移到"已完成"，并注明完成日期与验证方式。

---

## 一、被硬件阻塞（需要买东西或外部条件）

| # | 待办 | 当前状态 | 阻塞原因 | 解锁条件 | 关联阶段 |
|---|---|---|---|---|---|
| 1 | **以太网 ping / DHCP 验证** | ✅ **配置已补回并上板验证（2026-10-08）**：`list device` 出现 `e0`（ref count 1），`ifconfig` 能读出 MAC 与 FLAGS。**IP 仍是 `0.0.0.0`，这是预期的** —— DHCP 开着但没有服务器（见下方修正后的备注） | 无网线；且本机无 RJ45 网口（Redmi Book Pro 16 是轻薄本） | **买 USB 转以太网适配器（约 40 元）+ 一根网线**，之后才能做 ping / Modbus / MQTT | W1 / W9 |
| 2 | **Modbus TCP 从站实测**（上位机读取） | 未开始 | 依赖 #1 | 同 #1 | W9~W10 |
| 3 | **MQTT 上报实测**（连 broker） | 未开始 | 依赖 #1 | 同 #1 | W9~W10 |
| 4 | **以太网 24 小时压测** | 未开始 | 依赖 #1 | 同 #1 | W12 |

### 关于 #1 的技术备注

**网线直连电脑即可，不需要路由器** —— 而且这更接近真实场景（网关当 Modbus TCP 从站，PC 当上位机/client）。

**但有两处需要注意**（联网测试时优先排查）：

| 注意点 | 详情 |
|---|---|
| **驱动强制了固定速率** | `drv_eth.c:96-98`：`AutoNegotiation = ETH_AUTONEGOTIATION_DISABLE`，强制 `100M / 全双工`。若对端是千兆设备且不接受强制模式，可能协商不上。**ping 不通时优先怀疑这条。** |
| **PC 侧要配静态 IP** | ⚠️ **2026-10-08 修正（原来这条是误导的）**：`rtconfig.h:227` 虽然写了 `192.168.1.30`，但 `RT_LWIP_DHCP`（`:221`）**是开着的** —— lwIP 在 DHCP 开启时**不使用静态地址**，实测就是 `0.0.0.0`。要用固定 IP，**先把 DHCP 关掉**；或者由 PC 侧提供 DHCP 服务。PC 侧网卡设同网段（如 `192.168.1.100`），**不要两边都是 192.168.1.30。** |

---

## 二、待实机确认的硬件信息

| # | 待办 | 为什么需要 | 怎么查 |
|---|---|---|---|
| 5 | **SPI Flash 型号** | ✅ **已确认：W25Q128（16 MB / 4KB 扇区 / 256B 页）**，见 `board-facts.md`；驱动已打通（SFUD 识别 + 读写 + 掉电保持） | — |
| 6 | **NAND Flash 型号** | 决定 W7~W8 坏块管理与分区方案 | 看板上 TSOP48 大芯片丝印 |
| 7 | **以太网 PHY 型号** | 已按 Kconfig 配置为 `LAN8720A`，需实机核对 | 看 RJ45 网口旁的方形芯片丝印 |
| 8 | **CAN 收发器型号** | 决定 CAN 电平与接线方式（W3~W5 要用） | 看板上 CAN 附近的 8 脚芯片（常见 TJA1050 / SN65HVD230） |
| 9 | **调试器类型** | 已确认是 ST-Link（Keil 能烧录） | ✅ 已确认 |

> 填写位置：`docs/board-facts.md`
> 板子丝印版本已确认：`ALIENTEK EXPLORER STM32F407 V3.4`

---

## 三、功能未启用（后续阶段需要，按计划启用）

| # | 外设 | 当前 | 需要的配置 | 关联阶段 |
|---|---|---|---|---|
| 10 | **CAN** | ✅ 已启用（`RT_USING_CAN` + `BSP_USING_CAN` + `BSP_USING_CAN1` + `can_config.c` 的 `HAL_CAN_MspInit`）；回环收发已验证 | ~~缺 HAL 模块使能与 GPIO 配置~~（已补）；**尚未接真实总线**（需 USB-CAN 分析仪或第二节点） | W3~W5 |
| 11 | **SPI Flash / NAND** | 🔶 **SPI NOR 已启用**（`BSP_USING_SPI_FLASH` + SFUD，W25Q128 可读可写、掉电保持已验证）；NAND 与文件系统仍未启用（当前方案不需要） | NAND 需坏块管理，暂缓 | W8 |
| 12 | **LCD** | ❌ 未启用 | `BSP_USING_ONBOARD_LCD` + `BSP_USING_LVGL`（建议压到 6h 以内，求职性价比低） | W11 |
| 13 | **RTC** | ❌ 未启用 | `BSP_USING_ONCHIP_RTC`（掉电后时间戳用） | W7~W8 可选 |
| 14 | **以太网（补回后）** | ✅ 配置已恢复（`BSP_USING_ETH` + `PHY_USING_LAN8720A` + `BSP_ETH_LEGACY_MODULE_ENABLED`），Keil `ETH` 分组已建 | 未烧录验证 | 下次上板时 `list device` 应出现 `e0` | W1 / W9 |

### 关于 #10 CAN 的重要备注

**这个 BSP 的 CAN 支持是"半成品"** —— 驱动和 Kconfig 齐全，但缺板级配置：

| 缺什么 | 详情 |
|---|---|
| **`config\f4\can_config.h`** | `libraries\HAL_Drivers\drivers\config\f4\` 下有 uart/i2c/spi/tim 等配置头，**唯独没有 can** |
| **`HAL_CAN_MspInit()`** | 全项目搜不到实现（只有 HAL 库里的空定义）→ **CAN 引脚（PD0/PD1）的复用功能配置没人做** |
| **`HAL_CAN_MODULE_ENABLED`** | `board\CubeMX_Config\Inc\stm32f4xx_hal_conf.h:41` 里被注释掉了 |

**这三处需要自己补** —— 这正是 W3 的学习重点（一个外设从零启用的完整流程）。

> 对比：以太网只改 3 个宏就成功了，因为 BSP 已提供引脚配置（`board\ports\phy_reset.c` 等）。

---

## 四、文档待补充（学习产出）

| # | 待办 | 状态 | 说明 |
|---|---|---|---|
| 14 | `notes-w0-boot.md` 里剩余的 `【你要填】` | 部分完成 | 骨架已由源码实证填满；剩几处需用**自己的话**总结（面试口径） |
| 15 | `quiz-w1.md` 的 9 道验收题 | 未完成 | 已降级：只需能说出启动流程的 5 个关键动作；ISR 安全题（题 6）保留 |
| 16 | `lessons-learned.md` 补充新坑 | 待补 | 本轮新增：镜像防盗链误判、`.ps1` 编码第三次踩坑、**编译失败但 Download 仍烧旧固件**、`srgv` 拼写错误 |

---

## 五、环境待办

| # | 待办 | 状态 | 说明 |
|---|---|---|---|
| 17 | **装 Linux 虚拟机** | 安装包已备齐，未安装 | `D:\Embedded\downloads\` 下有 VirtualBox 7.2.16 + 扩展包 + Ubuntu 24.04.4 ISO（**SHA256 已校验通过**）。流程：跑 WSL 卸载脚本 → 重启 → 装 VirtualBox → 建虚拟机 → 装 Ubuntu |
| 18 | **OpenOCD 驱动 ST-Link** | ❌ 不可用（`Error: open failed`） | OpenOCD 需要 WinUSB/libusb，而 ST-Link 装的是 ST 官方驱动。**决定：不动这个驱动**（改了会破坏 Keil 烧录）。用 Keil 烧录即可。若以后需要命令行烧录，买一个 DAPLink（天生用 WinUSB） |
| 19 | **系统 PATH 遗留项** | 已修正 | `D:\Vs code\bin`（不存在）和旧 CMake 路径已删除；备份在 `D:\Embedded\scripts\path-backup-system-before.txt` |

---

## 六、已完成（留档备查）

| 完成日期 | 项 | 验证方式 |
|---|---|---|
| 2026-09-14 | 工具链归集到 `D:\Embedded` | 回归测试脚本全绿 |
| 2026-09-14 | Python 3.12.10 + scons 4.11.1 | `python -m pip --version` / `scons --version` |
| 2026-09-14 | GCC 10.3-2021.10（newlib 4.1.0） | 完整编译 0 错误 |
| 2026-09-14 | RT-Thread v5.2.2 编译 + 烧录 + 运行 | 串口出 `msh />`，LED 闪 |
| 2026-09-14 | 修复 `RT_NAME_MAX` 断言导致启动挂死 | 改 12→16，启动正常 |
| 2026-09-14 | 启用以太网 | `list device` 出现 `e0`；`ifconfig` 输出完整 |
| 2026-09-14 | 第一个自写 shell 命令上板 | 串口敲 `hello` 有输出 |
| 2026-09-14 | Keil 工程由 `scons --target=mdk5` 重新生成 | 131 文件、40 include 路径全部有效 |

---

## 七、R0 发现的代码缺陷（✅ 2026-10-08 均已修复并上板验证）

> 来源：接入**配置漂移检测** + 跑**GCC 全量编译**后暴露。
> 这两条**都不是环境问题，是代码问题** —— 本项目第一次出现"接口/逻辑错误"类缺陷，值得单独记一笔。

| # | 位置 | 现象 | 根因 | 修法与判据 |
|---|---|---|---|---|
| 15 | `firmware/applications/can_test.c:123` | GCC **链接失败**：`undefined reference to 'rt_strtoul'` | `rt_strtoul` **不存在**（全仓库与 RT-Thread 都没有这个函数；RT-Thread 只提供 `rt_strlen`/`rt_strncpy` 这类，数值转换要用标准库） | 改用标准 C 的 `strtoul(argv[1], NULL, 10)`（Keil 与 GCC 两条路径都有）。判据：`python -m SCons -j8` 能 LINK 出 `rt-thread.elf` |
| 16 | `firmware/applications/can_test.c:115` | 敲 `can_burst 5` 会触发 HardFault/BusFault | 参数签名写成 `int *argc`，`*argc` 把参数**值**（如 2）当地址解引用 → 读地址 `0x00000002` | 改成 `int argc` 并直接用 `argc`。判据：`can_burst 5` 正常发出 5 帧，并把 fault 寄存器/`backtrace` 留档 |

**这两条揭示的事实**：W1 的 `can_test.c` **从未被完整编译 + 运行过** ——
`rt_strtoul` 连链接都过不去，说明当时"回环收发已验证"用的是更早的一版代码。

> **教训（要写进面试口径）**：**"设备注册成功" ≠ "代码能跑"**。
> 验收必须包含一次**全量编译**（两条工具链）+ 一次**真实调用**（把命令敲一遍）。
> 这也是 `scripts/check-config-sync.py` 之外，第二个"防静默失败"的机制。

**状态（2026-10-08）：两条均已修复**（commit `73811aa`，由本人独立完成）。

| 判据 | 结果 |
|---|---|
| GCC 全量编译 | ✅ `LINK rt-thread.elf` + `[RESULT] BUILD OK` |
| Keil 烧录后 `can_burst 5` | ✅ 5 次 `write ret : 16`（16 是字节数，非帧数）+ `cam_brust done` |
| 回环收到帧 | ✅ `RX id :123 IDE:0 LEN:8 data: 00 01 02 03 04 05 06 07` |

原始输出见 `w0-firmware-inventory.md` §10。

---

## 八、2026-10-08 上板实测新发现（都不急，各有归属）

| # | 现象 | 性质 | 什么时候处理 |
|---|---|---|---|
| 21 | 多线程同时 `rt_kprintf` 导致**输出交错**（实测 `wRX id :123 … 0X id :123 IDE22`），日志不可信 | 并发 / 日志设计问题 | **W7**：单独日志线程 + 消息队列（这正是日志模块的正式课题） |
| 22 | **没插网线却报 `LINK_UP`** —— 物理上不该出现 | 疑似 PHY 状态读取问题（LAN8720A 的 link 位"读一次即清零"，而 `drv_eth.c:415` 只读了一次） | 有网线后：若"LINK_UP 但 ping 不通"，从这条查 |
| 23 | `can_test.c` 两处输出问题：提示信息 `cam_brust done` 拼错；`"data: 02%x"` 应为 `"%02x"`（现在打印的 `020` 里前两位是字面量 `02`，真实数据是 `00`） | 可读性 / 误导性 | ✅ **2026-10-21 已修**（commit `3c65f49`，Keil 重编 0 Error） |
| 24 | 静态 IP `192.168.1.30` 不生效 | 配置理解（DHCP 开着时静态地址无效） | **W9** 前关掉 DHCP；同时修正 #1 的技术备注 |

---

## 九、2026-10-21 CANopenNode 上板验证发现

> 背景：CANopenNode 从站在 `INIT_APP_EXPORT` 阶段自动初始化（nodeID=1 / `can1` / 1000 kbit/s），
> 烧录后 PCAN-View 收到 `0x701 LEN=1 DATA=00`（boot-up），从站确认上线。

| # | 现象 | 性质 | 什么时候处理 |
|---|---|---|---|
| 25 | **从站上电直接进入 Operational**，未等主站 NMT Start。根因是 `CO_app_RTT.c:50` 的 `CO_APP_RTT_NMT_CONTROL` 带了 `CO_NMT_STARTUP_TO_OPERATIONAL`（`0x0100`）。后果：主站来不及用 SDO 下发 PDO 映射/心跳周期，**上电瞬态的无效数据会被当成有效测量值采信**，真实现场可能造成联锁误判 | **协议行为缺陷**（面试可讲） | ✅ **2026-10-21 已修**。包被 gitignore 且是独立仓库，所以改动以补丁形式入库：`firmware/patches/canopennode-rtt__no-startup-operational.patch`，由 `scripts/apply-vendor-patches.py` 在包同步后应用（幂等）。**验证**：烧录后 `181h` 不再自动发送，手动发 `0x000 01 01` 后才开始计数 |
| 26 | **`can_test.c` 与 CANopenNode 抢同一个 `can1`**：CANopenNode 在跑时不能再敲 `can_test_init`（会改回回环模式并抢占设备），因此 #23 的格式修复**无法在硬件上验证** | 资源归属冲突 | 二选一：给 `can_test` 加互斥/编译开关，或把它从产品固件里摘除 |
| 27 | `can_test.c` 数据打印**固定输出 8 字节**，不按 `msg.len` 截断（`LEN: 2` 时会印出 6 个垃圾字节） | 输出欺骗（历史 E 类） | W7 日志模块统一处理；短期至少按 `msg.len` 循环打印 |

### 本次上板验证证据（2026-10-21）

```
串口 list device : can1   ref count 1
串口 ps          : co_rx(pri 2) / co_rt(pri 3) / co_main(pri 10) 三个线程均在
PCAN-View @1Mbps : 701h 1 00                              <- boot-up
                   181h 8 00 00 00 00 00 00 00 00  999.9ms <- TPDO1（0x1800.5 event timer = 0x03E8 = 1000ms）
                   081h 8 00 00 00 14 00 00 00 00         <- EMCY，错误码 0x0000 = 无故障
```

> ⚠️ **`RT_USING_ULOG` 与 `PKG_CANOPENNODE_USING_DEBUG` 均未开启**，`CO_RTT_LOG_*` 展开为 `do {} while (0)`，
> **串口不会有任何 CANopenNode 输出**。判断它是否真的跑起来，只能看 `ps` 里的 `co_rx` / `co_main` / `co_rt`。

---

## 十、2026-11-01 W6 业务状态机（`gateway_fsm`）收尾遗留

> 背景：`gateway_fsm` 接入后，RPDO 到达改走 `CO_RPDO_initCallbackPre`，
> 状态迁移为 待机 / 采集中 / 故障 / 恢复，`181h` 数据来自 `OD_RAM.x2100_status_value`。
>
> ⚠️ **本次验收只有口头确认，没有归档 `181h` 原始报文与带 tick 的串口日志。**
> 因此 tag `v0.0.7` 只代表"代码与设计一致"，**不代表三条路径已有可复核的实机证据**。

| # | 现象 | 性质 | 什么时候处理 |
|---|---|---|---|
| 28 | **协议栈重建期间"读不到"被误判成"有错"**（2026-11-02 修正：原写的命令与源码位置**都是错的**）：触发命令是 **`0x000 82 01`（Reset Communication）**，不是 `0x000 81 01`——`0x81` 走 `CO_RESET_APP` → `CO_app_RTT.c:963` `rt_hw_cpu_reset()`，那是**整机硬复位**，压根不存在"栈空窗"。真正产生空窗的是 `0x82` → `CO_RESET_COMM` → `CO_app_RTT.c:928` `co_app_rtt_recreate_stack()` → **`CO_app_RTT.c:770-771` 先 `CO_delete()` 再 `canOpenStack = NULL`**，下一行 `co_app_rtt_new_stack()` 重建。空窗期内 `fsm_can_err()` 返回哨兵值 `0xFFFF`（"读不到"），旧代码 `if(err != 0)` 把它当成错误码 ⇒ 误报故障。`0xFFFF` 在协议上不可能合法（`CANerrorStatus` 合法位只到 `CO_CAN_ERRTX_PDO_LATE 0x0080`，见 `CO_driver.h:441-445`） | 未就绪被误判成故障（三态缺失） | **✅ 2026-11-16 上板验收通过**（证据：`学习日志/证据/2026-11-16-上板验收/serial-C-50x-reset.txt`；冷启动不发 NMT Start → `0x82` 连发 50+ 次 → **零 FAULT** → 发 `01 01` → `WAIT to OK`）。原实现记录：`fsm_stack_ready()` + `fsm_link_judge()` 三态（WAIT/OK/FAULT）。**严重性已下调**：`g_nmt_was_op` 是"曾经"的记忆、一旦 TRUE 永不回退 ⇒ `0x82` 之后节点回 Pre-operational ⇒ **旧代码最终也是 FAULT，两版本终态相同**，差异只在瞬态。唯一有实质差异的场景：**节点从未进过 Operational（`g_nmt_was_op == FALSE`）时发生栈重建** ⇒ 旧代码误报并**永久卡在 FAULT**（只能 `fsm_reset` 救），新代码不会。**判据（验终态，不抓微秒瞬态）**：上电后**不发 NMT Start**（`g_nmt_was_op` 保持 FALSE）→ `0x000 82 01` 连发 50 次 → 节点**一次都不进 FAULT** → 再发 `0x000 01 01` → 进 OK。旧代码单次命中空窗概率约 10~20%（窗口百微秒 vs FSM 1ms 轮询），50 次内几乎必然误报一次 |
| 29 | **状态切换打印位置在"会改状态的代码"之前**（`gateway_fsm.c`：打印块在统一故障门与超时判断之上）⇒ 日志**滞后一拍**，若同一拍内状态变两次（恢复成功回 IDLE、同拍被故障门判故障）会显示成两条独立迁移，**时序会被误读** | 可观测性缺陷 | W7 日志模块时一并处理；短期把打印块挪到 `gateway_fsm_process()` 末尾。**另**：帧到达/事件投递全程**没有任何日志** ⇒ 串口上"没显示"无法区分"帧没来 / 被 CANopen 按 DLC 拒收 / 被状态机丢弃"三种情况 |
| 30 | `if (g_ever_link_ok)` 门：未进过 Operational 之前**事件被丢弃**（`rt_event_recv` 已清除标志，无法补发）。这是**有意的设计约束**（未就绪前状态机不工作），但代价是调试期 `fsm_tick` 无效，容易被误判成"帧没进来" | 设计约束需显式化 | 已在代码加注释；建议再补一行"gate dropped event"打印，让丢弃可见 |
| 31 | **FSM 进 FAULT 后没有自动恢复路径**（2026-11-02 实测发现）：故障门只置位——`if (g_state != FSM_RECOVERING && fsm_link_fault()) g_state = FSM_FAULT;` **从不写回 IDLE**；FAULT 态的唯一出边是 `FSM_EV_CMD_RESET`（人工敲 `fsm_reset`）。⇒ **链路已恢复（主站重新 NMT Start，link 由 FAULT 回到 OK），业务状态机却仍停在 FAULT** ⇒ 上位机看到的是假故障，设备实际是活的。实测：发 `0x000 82 01` 后 link 由 OK→FAULT，再发 `0x000 01 01` 后 link 由 FAULT→OK，FSM 状态未回。**这是"只会掉下去、不会自己爬上来"** | 设计缺陷（产品级） | **✅ 2026-11-17 已实现并上板验收**（证据：`学习日志/证据/2026-11-17-W7-2-FG/`）。实现：`link_ok_seen` + `t_link_ok`，链路连续 OK ≥ 3000ms 才自愈；人工 `fsm_reset` 保持优先（switch 先迁移到 RECOVERING，自愈门因 `g_state != FAULT` 自然跳过）；两条恢复路径统一读 `s_pending_frame`，故障期间来过帧 → `COLLECTING`，没来过 → `IDLE`；计数器收敛为单点结算，满足 `recv == used + drop`。原设计记录：| **W7-2** 单独设计"故障自愈"路径：link 连续 OK 达 N ms → 自动回 IDLE，`fsm_reset` 降级为人工兜底。**动手前必须先定死"什么算恢复"**（以 link OK 持续时间为准，还是以心跳/NMT 状态为准，N 取多少），再写代码。**另有两处实测发现**：① `rt_event_recv(..., RT_EVENT_FLAG_CLEAR)` 会**清掉**所有 pending 位，而 RECOVERING 分支不消费 `evt` ⇒ **恢复期间到达的 RPDO 帧被永久丢弃**（2026-11-02 实测：恢复后停在 IDLE 而不是 COLLECTING）；② `x2100 = x2200` 只在 COLLECTING 分支里做 ⇒ 停在 IDLE 时 **TPDO 报的是旧值** |

---

## 优先级建议（2026-10-08 更新）

**R0 已完成**：以太网恢复并上板验证、配置漂移检测、Keil 工程改为生成物、基线入库（tag `v0.0.1` / `v0.0.2`）。

**现在做（不需要买东西）**：

1. **R1 单元测试底座** —— 把丢帧统计抽成纯函数 + 手写三用例 → 再上 Ceedling
2. **#17 装 Linux 虚拟机** —— Ceedling 需要 Ruby，装在 VM 里更省事（ISO 已备好）
3. **#23 修 `can_test.c` 两处输出问题** —— 1 分钟
4. **#5~#8 硬件信息** —— 翻板子 10 分钟，填 `board-facts.md`

**需要花钱才能推进的**：只有 #1~#4（USB 转网卡约 40 元 + USB-CAN 分析仪 100~200 元）。
