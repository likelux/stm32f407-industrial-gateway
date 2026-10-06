#!/usr/bin/env python3
"""
修复被 Keil Assistant 覆盖的 .vscode/c_cpp_properties.json

背景
----
Keil Assistant 扩展在打开 Keil 工程或构建时，会自动重写
.vscode/c_cpp_properties.json，写进它自己的 ARMCC 配置：
  - intelliSenseMode = "${default}"   -> Windows 上解析成 MSVC 模式，
                                         无法解析 GCC ARM 代码，
                                         表现为 "board.h: No such file or directory"
  - 没有 compileCommands 字段          -> 丢失 scons 生成的编译数据库
  - defines 里塞满 __CC_ARM 专用宏      -> 与 GCC 模式冲突

该扩展没有提供关闭此行为的设置项，所以只能覆盖之后再修回来。

用法
----
    python scripts\fix-cpptools.py

或用 VSCode 任务：
    Ctrl+Shift+P -> Tasks: Run Task -> 4. 修复 IntelliSense 配置

何时需要跑
----------
    - Keil Assistant 重新生成过一次 c_cpp_properties.json 之后
    - 症状：看代码时 rtthread.h / board.h 报红波浪线、函数无法补全
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.dirname(HERE)
TARGET = os.path.join(PROJECT_ROOT, "firmware", ".vscode", "c_cpp_properties.json")

FIX_MODE = "linux-gcc-arm"
FIX_COMPILE_COMMANDS = "${workspaceFolder}/build/compile_commands.json"


def main() -> int:
    if not os.path.isfile(TARGET):
        print(f"[ERROR] not found: {TARGET}")
        print("        Open the project in VSCode once so the folder is created.")
        return 1

    raw = open(TARGET, encoding="utf-8").read()
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        print(f"[ERROR] invalid JSON: {exc}")
        return 1

    configs = data.get("configurations") or []
    if not configs:
        print("[ERROR] no 'configurations' entry in the file")
        return 1

    changed = []
    for cfg in configs:
        if cfg.get("intelliSenseMode") != FIX_MODE:
            changed.append(f"  intelliSenseMode : {cfg.get('intelliSenseMode')!r} -> {FIX_MODE!r}")
            cfg["intelliSenseMode"] = FIX_MODE
        if cfg.get("compileCommands") != FIX_COMPILE_COMMANDS:
            changed.append(f"  compileCommands  : {cfg.get('compileCommands', '(none)')!r} -> {FIX_COMPILE_COMMANDS!r}")
            cfg["compileCommands"] = FIX_COMPILE_COMMANDS
        # includePath / defines 保持 Keil Assistant 提供的内容，不动

    if not changed:
        print("[OK] already correct, nothing to do")
        print(f"     intelliSenseMode = {FIX_MODE}")
        print(f"     compileCommands  = {FIX_COMPILE_COMMANDS}")
        return 0

    print("applying fixes:")
    for line in changed:
        print(line)

    out = json.dumps(data, indent=4, ensure_ascii=False)
    out = out.replace("\r\n", "\n").replace("\n", "\r\n")
    with open(TARGET, "w", encoding="utf-8", newline="") as fh:
        fh.write(out)

    # 校验写回结果
    check = json.load(open(TARGET, encoding="utf-8"))["configurations"][0]
    ok = (
        check.get("intelliSenseMode") == FIX_MODE
        and check.get("compileCommands") == FIX_COMPILE_COMMANDS
    )
    print()
    print(f"[{'OK' if ok else 'FAILED'}] written: {TARGET}")
    print(f"       includePath entries kept: {len(check.get('includePath', []))}")
    print()
    print("Now reload the VSCode window: Ctrl+Shift+P -> Developer: Reload Window")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
