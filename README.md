# Industrial Gateway · 探索者 STM32F407 工业采集网关

RT-Thread + CANopenNode 工业数据采集网关。完整学习路径见 `../学习日志/学习计划.md`。

## 项目目标

一块基于正点原子探索者（STM32F407ZGT6）的工业数据采集网关：

```
                    ┌──────────────────────────────────────────┐
  CAN 从站 ×N ──CAN─┤  CANopen 主/从  →  业务状态机            │
                    │                        ↓                 │
                    │  掉电存储(Flash) ← 数据管道 → lwIP       │──以太网──> Modbus TCP 上位机
                    │                        ↓                 │──以太网──> MQTT Broker
                    │                    LVGL 界面             │
                    └──────────────────────────────────────────┘
```

三个工程化支柱（简历区分度所在）：
1. **架构分层** —— 业务逻辑与硬件解耦，可在 PC 上编译与测试
2. **单元测试 + CI** —— Ceedling/Unity，GitHub Actions 自动跑测试与静态分析
3. **可靠性设计** —— 掉电不丢数据、看门狗恢复、故障日志可追溯

## 目录结构

```
gateway/
├── docs/
│   ├── board-facts.md      # 硬件事实核对表（W0 必须填完）
│   ├── architecture.md     # 架构文档（W13）
│   └── decisions/          # 决策记录 ADR（W13）
├── firmware/               # 固件工程（W1 起，RT-Thread BSP 派生）
├── tests/                  # PC 端单元测试（W2 起，Ceedling）
├── tools/                  # 上位机联调脚本（Python：CAN/Modbus/MQTT 测试）
└── .github/workflows/      # CI（W14）
```

## 环境要求

| 工具 | 版本 | 状态 |
|---|---|---|
| git | 2.55 | ✅ `D:\GIT\Git\cmd\git.exe` |
| Keil MDK | — | ✅ `D:\keilv5\ARM\UV4\UV4.exe`（当前主构建路径） |
| Python | 3.12.10 | ✅ `D:\Embedded\toolchain\python312` |
| arm-none-eabi-gcc | 10.3-2021.10（newlib 4.1.0） | ✅ `D:\Embedded\toolchain\arm-gcc-10.3`（**EXEC_PATH 必须带 `\bin`**，见 lessons §6） |
| scons | 4.11.1 | ✅ `python -m SCons` |

### 安装（国内镜像）

```powershell
# 1) Python：从 python.org 下载 3.11/3.12，安装时务必勾选 "Add python.exe to PATH"
#    （当前系统只有 Microsoft Store 占位符，无法使用）

# 2) 验证 Python
python --version
python -m pip --version

# 3) scons（清华镜像）
python -m pip install -i https://pypi.tuna.tsinghua.edu.cn/simple scons

# 4) arm-none-eabi-gcc：xPack 发行版或 ARM 官方 GNU Toolchain
#    安装后确认加入 PATH：
arm-none-eabi-gcc --version
```

## 版本信息

| 项 | 值 |
|---|---|
| 开发板 | 正点原子探索者 STM32F407（用户报告 V3.4，待丝印确认） |
| 主控 | STM32F407ZGT6（1MB Flash / 192KB RAM） |
| RT-Thread 版本 | **v5.2.2**（tag，commit `ddf52e2c`） |
| 项目起始 | 2026-09-13 |

> ⚠️ **配置改动的强制流程**（2026-10 教训）：
> 开关外设时必须让 **`.config` / `rtconfig.h` / `project.uvprojx`** 三处一致，
> 然后跑 `python scripts/check-config-sync.py` 确认输出 `[OK]`。
> 原因是 2026-09-16 的一次工作区还原只补回了 CAN、丢了以太网，而文档仍写着"已验证"。

> 版本变更必须更新本表。板子实际版本见 `docs/board-facts.md`。
