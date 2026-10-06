#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
配置漂移检查：firmware/.config  <->  firmware/rtconfig.h

为什么需要这个脚本
------------------
本项目的编译配置有两个真源，必须保持一致：

    .config      menuconfig 生成/维护的配置（人改这里）
        |  scons --useconfig=.config   （或 menuconfig 保存）
        v
    rtconfig.h   编译器实际读到的宏（GCC 与 Keil 都读它）

历史上出现过：有人在 rtconfig.h 里手工加宏（CAN），却没同步 .config。
后果是「看起来在跑，但下一次 menuconfig / --useconfig 会把配置静默改掉」。
2026-09 就是因为工作区被还原后只补回了 CAN、没补回 BSP_USING_ETH，
文档里"以太网已验证"的结论与代码实际状态不符。

本脚本首次运行时实际抓到的问题（留档）：
  1) RT_USING_CAN / BSP_USING_CAN：rtconfig.h 有、.config 没有
  2) RT_NAME_MAX：.config=12 而 rtconfig.h=16
     —— 这一条最危险：一旦执行 --useconfig，RT_NAME_MAX 会退回 12，
        启动时的 i2c_bus_lock 断言挂死（见 docs/lessons-learned.md §10）会复现。

用法
----
    python scripts/check-config-sync.py             # 在仓库根目录执行
    python scripts/check-config-sync.py --root .    # 指定仓库根

退出码：0 = 一致；1 = 发现漂移；2 = 文件缺失/读不到
"""

import argparse
import os
import re
import sys

# 输出编码：中文 Windows 控制台默认 GBK，直接打印中文/符号会抛 UnicodeEncodeError
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

# rtconfig.h 里由其它机制注入、不对应 .config 符号的宏（不参与比对）
IGNORE_ALWAYS = {
    "RT_CONFIG_H__",   # 头文件保护
}

# 只被构建系统（SConscript / pkgs 工具）消费、不会写进 rtconfig.h 的符号
IGNORE_PATTERNS = [
    re.compile(r"^PKG_.*_(PATH|VER)$"),
]

CONFIG_DEF_RE = re.compile(r"^CONFIG_([A-Za-z0-9_]+)\s*=\s*(.*)$")
CONFIG_UNSET_RE = re.compile(r"^#\s*CONFIG_([A-Za-z0-9_]+)\s+is not set\s*$")
DEFINE_RE = re.compile(r"^#define\s+([A-Za-z0-9_]+)(?:\s+(.*?))?\s*$")


def ignored(symbol):
    if symbol in IGNORE_ALWAYS:
        return True
    return any(p.match(symbol) for p in IGNORE_PATTERNS)


def strip_block_comments(text):
    """去掉 /* ... */ 注释，避免被注释掉的 #define 被当成有效定义。"""
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def parse_config(path):
    """返回 {symbol: value}；未开启的符号值为 None。"""
    result = {}
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.strip()
            m = CONFIG_DEF_RE.match(line)
            if m:
                result[m.group(1)] = m.group(2).strip()
                continue
            m = CONFIG_UNSET_RE.match(line)
            if m:
                result[m.group(1)] = None
    return result


def parse_rtconfig(path):
    """返回 {symbol: value}；无值宏（#define X）值为空串。"""
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        text = strip_block_comments(fh.read())
    result = {}
    for line in text.splitlines():
        line = line.strip()
        if not line.startswith("#define"):
            continue
        m = DEFINE_RE.match(line)
        if not m:
            continue
        name = m.group(1)
        if ignored(name):
            continue
        result[name] = (m.group(2) or "").strip()
    return result


def normalize(value):
    """归一化后比较：y -> 空值，n -> None，去空白。"""
    if value is None:
        return None
    v = value.strip()
    if v in ("y", "Y"):
        return ""
    if v in ("n", "N"):
        return None
    return v


def main():
    ap = argparse.ArgumentParser(description="检查 .config 与 rtconfig.h 是否一致")
    ap.add_argument("--root", default=".", help="仓库根目录（默认当前目录）")
    args = ap.parse_args()

    cfg_path = os.path.join(args.root, "firmware", ".config")
    rtc_path = os.path.join(args.root, "firmware", "rtconfig.h")

    for p in (cfg_path, rtc_path):
        if not os.path.isfile(p):
            print("[ERROR] 找不到文件: %s" % p)
            return 2

    cfg = parse_config(cfg_path)
    rtc = parse_rtconfig(rtc_path)

    missing_in_rtconfig = []   # 漂移1：.config 开了，rtconfig.h 没有 -> 编译器拿不到
    extra_in_rtconfig = []     # 漂移2：rtconfig.h 有，.config 没开   -> 会被静默关掉
    value_mismatch = []        # 漂移3：两边值不同
    only_in_rtconfig = []      # 警告：只在 rtconfig.h 出现（多为手工加的宏）

    for sym, raw in sorted(cfg.items()):
        if ignored(sym):
            continue
        want = normalize(raw)
        got = rtc.get(sym, "__ABSENT__")
        if want is None:
            if got != "__ABSENT__":
                extra_in_rtconfig.append((sym, got))
        else:
            if got == "__ABSENT__":
                missing_in_rtconfig.append((sym, want))
            elif normalize(got) != want:
                value_mismatch.append((sym, want, got))

    for sym in sorted(set(rtc) - set(cfg)):
        if not ignored(sym):
            only_in_rtconfig.append(sym)

    drifts = len(missing_in_rtconfig) + len(extra_in_rtconfig) + len(value_mismatch)

    print("=" * 74)
    print("配置漂移检查  .config <-> rtconfig.h")
    print("  %-28s %d 个符号" % (cfg_path, len(cfg)))
    print("  %-28s %d 个宏" % (rtc_path, len(rtc)))
    print("=" * 74)

    if missing_in_rtconfig:
        print("")
        print("[漂移 1] .config 已开启，但 rtconfig.h 里没有 -> 这个开关对编译器无效")
        for sym, want in missing_in_rtconfig:
            print("    CONFIG_%-38s = %-10s -> 缺少 #define %s"
                  % (sym, want if want else "y", sym))

    if extra_in_rtconfig:
        print("")
        print("[漂移 2] rtconfig.h 里有定义，但 .config 是关闭的 -> 下次生成会被静默关掉")
        for sym, got in extra_in_rtconfig:
            print("    #define %-36s %-12s -> .config: not set" % (sym, got))

    if value_mismatch:
        print("")
        print("[漂移 3] 两边值不同")
        for sym, want, got in value_mismatch:
            print("    %-40s .config=%-14s rtconfig.h=%s" % (sym, want, got))

    if only_in_rtconfig:
        print("")
        print("[警告] 只在 rtconfig.h 出现、.config 里没有的宏（%d 个）" % len(only_in_rtconfig))
        print("       多数是手工添加的宏；确认它们确实该存在，否则下次生成会消失：")
        for sym in only_in_rtconfig:
            print("    #define %s" % sym)

    print("")
    print("-" * 74)
    if drifts == 0:
        print("结果：一致 [OK]   （%d 个符号全部匹配）" % len(cfg))
        print("-" * 74)
        return 0

    print("结果：发现 %d 处漂移 [DRIFT]" % drifts)
    print("")
    print("修法（按顺序）：")
    print("  1) 以 .config 为准修正它（menuconfig 或直接编辑，符号名用 CONFIG_XXX）")
    print("  2) 重新生成 rtconfig.h：   cd firmware && scons --useconfig=.config")
    print("     （注意：这一步会覆盖 rtconfig.h 里的手写注释，如需保留请先备份）")
    print("  3) 重新生成 Keil 文件清单： cd firmware && scons --target=mdk5")
    print("     宏一开，相关 .c 文件必须进 uvprojx；生成后记得在 Keil 里把")
    print("     Options for Target -> Utilities -> Use Debug Driver 重新指到 ST-Link")
    print("  4) 复跑本脚本，直到输出 [OK]")
    print("-" * 74)
    return 1


if __name__ == "__main__":
    sys.exit(main())
