# 待办与阻塞项

> 建立：2026-09-14
> 用途：记录**做了一半**或**被外部条件阻塞**的事，避免几周后遗忘。
> 规则：解锁后把条目移到"已完成"，并注明完成日期与验证方式。

---

## 一、被硬件阻塞（需要买东西或外部条件）

| # | 待办 | 当前状态 | 阻塞原因 | 解锁条件 | 关联阶段 |
|---|---|---|---|---|---|
| 1 | **以太网 ping / DHCP 验证** | **配置已于 2026-10-12 补回**（三处对齐；补回前是"文档写已验证、代码实际已关闭"的不一致状态）。仍需实机确认 `list device` 有 `e0`、`ifconfig` 能出 IP | 无网线；且本机无 RJ45 网口（Redmi Book Pro 16 是轻薄本） | **买 USB 转以太网适配器（约 40 元）+ 一根网线** | W1 / W9 |
| 2 | **Modbus TCP 从站实测**（上位机读取） | 未开始 | 依赖 #1 | 同 #1 | W9~W10 |
| 3 | **MQTT 上报实测**（连 broker） | 未开始 | 依赖 #1 | 同 #1 | W9~W10 |
| 4 | **以太网 24 小时压测** | 未开始 | 依赖 #1 | 同 #1 | W12 |

### 关于 #1 的技术备注

**网线直连电脑即可，不需要路由器** —— 而且这更接近真实场景（网关当 Modbus TCP 从站，PC 当上位机/client）。

**但有两处需要注意**（联网测试时优先排查）：

| 注意点 | 详情 |
|---|---|
| **驱动强制了固定速率** | `drv_eth.c:96-98`：`AutoNegotiation = ETH_AUTONEGOTIATION_DISABLE`，强制 `100M / 全双工`。若对端是千兆设备且不接受强制模式，可能协商不上。**ping 不通时优先怀疑这条。** |
| **PC 侧要配静态 IP** | 板子默认 `192.168.1.30`（`rtconfig.h:233`）。PC 侧网卡要设成同网段，如 `192.168.1.100`。**不要两边都是 192.168.1.30。** |

---

## 二、待实机确认的硬件信息

| # | 待办 | 为什么需要 | 怎么查 |
|---|---|---|---|
| 5 | **SPI Flash 型号** | 决定 W7~W8 日志分区的驱动配置 | 看板上 8 脚小芯片丝印（`W25Qxx`） |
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
| 11 | **SPI Flash / NAND** | ❌ 未启用 | `BSP_USING_SPI` + `BSP_USING_SPI_FLASH`、`BSP_USING_FS` 等 | W7~W8 |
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

## 七、R0 发现的代码缺陷（2026-10-12，待修 —— 属 W3 范围）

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

---

## 优先级建议

**近期可做（不需要买东西）**：

1. **#5~#8 硬件信息**（翻板子 10 分钟，填 `board-facts.md`）
2. **#10 CAN 启用**（W3 的基础，硬件现成）
3. **#14~#16 文档收尾**
4. **#17 装虚拟机**（为 W2 单元测试铺路）

**需要花钱才能推进的**：只有 #1（USB 转网卡，约 40 元）。
