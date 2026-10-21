#!/usr/bin/env python3
"""把 firmware/patches/*.patch 应用到对应的第三方包目录，幂等。

背景
----
firmware/packages/ 被主仓库 .gitignore 忽略，而且每个包是独立 git 仓库
（不是 submodule）。直接改包里的源码，主仓库看不见，换台机器 clone 下来
改动就丢了。所以把改动导出成 patch 存进主仓库，用这个脚本在包同步后重新打上。

命名约定
--------
    <包目录名>__<描述>.patch
例如
    canopennode-rtt__no-startup-operational.patch
    └─ 应用到 firmware/packages/canopennode-rtt/

用法
----
    python scripts/apply-vendor-patches.py            # 应用全部
    python scripts/apply-vendor-patches.py --check    # 只检查，不改动

退出码
------
    0  全部已应用，或本次全部应用成功
    1  有补丁无法干净应用（需要人工 rebase 后重新导出）
"""

import argparse
import subprocess
import sys
from pathlib import Path

# 输出统一走 UTF-8，避免 Windows 控制台默认 GBK 把中文打成乱码。
for _stream in (sys.stdout, sys.stderr):
    if hasattr(_stream, "reconfigure"):
        _stream.reconfigure(encoding="utf-8", errors="replace")

ROOT = Path(__file__).resolve().parent.parent
FIRMWARE = ROOT / "firmware"
PATCH_DIR = FIRMWARE / "patches"
PACKAGE_DIR = FIRMWARE / "packages"


def git(args, cwd):
    """在 cwd 下跑一条 git 命令，返回 CompletedProcess。"""
    return subprocess.run(
        ["git"] + args,
        cwd=str(cwd),
        capture_output=True,
        text=True,
    )


def main():
    parser = argparse.ArgumentParser(description="应用 vendor 补丁到第三方包")
    parser.add_argument("--check", action="store_true", help="只检查，不实际应用")
    opts = parser.parse_args()

    if not PATCH_DIR.is_dir():
        print(f"[SKIP] 没有补丁目录: {PATCH_DIR}")
        return 0

    patches = sorted(PATCH_DIR.glob("*.patch"))
    if not patches:
        print(f"[SKIP] 补丁目录为空: {PATCH_DIR}")
        return 0

    failed = 0
    for patch in patches:
        pkg_name, _, desc = patch.name.partition("__")
        if not desc:
            print(f"[SKIP] {patch.name}: 文件名不符合 <包名>__<描述>.patch 约定")
            continue

        pkg = PACKAGE_DIR / pkg_name
        if not pkg.is_dir():
            print(f"[SKIP] {patch.name}: 包目录不存在 ({pkg})")
            continue

        # 已经应用过？反向着能干净应用就说明补丁已在工作区里。
        rev = git(["apply", "--check", "--reverse", str(patch)], pkg)
        if rev.returncode == 0:
            print(f"[OK]   {patch.name}: 已应用，跳过")
            continue

        # 能否正向干净应用？
        fwd = git(["apply", "--check", str(patch)], pkg)
        if fwd.returncode != 0:
            print(f"[FAIL] {patch.name}: 无法干净应用，需要人工 rebase 后重新导出")
            print(fwd.stderr.strip())
            failed += 1
            continue

        if opts.check:
            print(f"[WANT] {patch.name}: 可以应用（--check 模式，未实际执行）")
            continue

        applied = git(["apply", str(patch)], pkg)
        if applied.returncode != 0:
            print(f"[FAIL] {patch.name}: 应用失败")
            print(applied.stderr.strip())
            failed += 1
            continue

        print(f"[APPLY] {patch.name}: 已应用到 {pkg_name}")

    if failed:
        print(f"\n{failed} 个补丁失败")
        return 1

    print("\n全部完成")
    return 0


if __name__ == "__main__":
    sys.exit(main())
