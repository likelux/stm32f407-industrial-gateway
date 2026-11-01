#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""W6 业务状态机设计静态检查器（工具，不是学习内容）

用法:
    python scripts/check-state-machine.py <设计文件.md>

只做机械检查，不做业务判断。检查项对应 W6 验收标准：
    所有状态可达、无死锁（无吸收态）、无不可达分支、守卫可执行、三路径可验证
退出码: 0 = 全过, 1 = 有 FAIL
"""
import re
import sys
from pathlib import Path

EMPTY_MARKS = {"", "—", "-", "－", "无", "空"}
SEP_RE = re.compile(r"^\|?[\s:\-\|]+\|?$")


def split_row(line):
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|"):
        s = s[:-1]
    return [c.strip() for c in s.split("|")]


def table_rows(lines):
    """从一组 markdown 行里取出所有表格数据行，跳过表头与分隔线。"""
    rows, header_skipped = [], False
    for ln in lines:
        if not ln.strip().startswith("|"):
            continue
        if SEP_RE.match(ln.strip()):
            continue
        cells = split_row(ln)
        if not header_skipped:
            header_skipped = True          # 第一行视作表头
            continue
        rows.append(cells)
    return rows


def section(text, num):
    """取 '## <num>. xxx' 到下一个 '## ' 之间的行。"""
    out, on = [], False
    for ln in text.splitlines():
        if re.match(r"^##\s+%d\." % num, ln):
            on = True
            continue
        if on and re.match(r"^##\s+\d+\.", ln):
            break
        if on:
            out.append(ln)
    return out


def main(path):
    text = Path(path).read_text(encoding="utf-8-sig")
    fails, warns = [], []

    # ---------- 状态清单 ----------
    declared, leave_empty = [], []
    for cells in table_rows(section(text, 1)):
        if len(cells) < 4:
            continue
        name = cells[0]
        if name in EMPTY_MARKS:
            continue
        declared.append(name)
        if cells[3].strip() in EMPTY_MARKS:
            leave_empty.append(name)

    # ---------- 迁移表 ----------
    raw = table_rows(section(text, 3))
    trans, bad_shape, no_event, nonbool, no_guard, ghost = [], [], [], [], [], []
    for cells in raw:
        if len(cells) != 5:
            bad_shape.append(cells)
            continue
        src, ev, guard, act, dst = cells
        if src in EMPTY_MARKS and dst in EMPTY_MARKS:
            continue
        # 模板残留行：状态名里带占位符 A/B/C/D/E
        if re.fullmatch(r"状态[A-Z]", src) and re.fullmatch(r"状态[A-Z]", dst):
            ghost.append(cells)
            continue
        if ev in EMPTY_MARKS:
            no_event.append(cells)
        if guard in EMPTY_MARKS:
            no_guard.append(cells)
        elif re.search(r"[/、，]|或者|\s或\s", guard):
            nonbool.append(cells)          # 一格多条件 -> 写不成一行 if
        trans.append(cells)

    used = {c[0] for c in trans} | {c[4] for c in trans}
    unknown = sorted(u for u in used if u not in declared
                     and u not in EMPTY_MARKS and not re.fullmatch(r"状态[A-Z]", u))

    # ---------- 图检查 ----------
    out_edges = {}
    for src, ev, guard, act, dst in trans:
        out_edges.setdefault(src, []).append(dst)
    absorbing = [s for s in declared if s and not out_edges.get(s)]

    init = next((s for s in declared if "待机" in s or "IDLE" in s.upper()), None)
    reach = set()
    if init:
        stack = [init]
        while stack:
            cur = stack.pop()
            if cur in reach:
                continue
            reach.add(cur)
            stack.extend(d for d in out_edges.get(cur, []) if d not in EMPTY_MARKS)
    unreachable = [s for s in declared if s and s not in reach]

    # ---------- 三条路径 ----------
    paths = {}
    body = section(text, 4)
    cur = None
    for ln in body:
        m = re.match(r"^\*\*(正常|故障|恢复)路径", ln)
        if m:
            cur = m.group(1)
            paths[cur] = []
            continue
        if cur and ln.strip() and not ln.strip().startswith(">") and not re.match(r"^-{3,}$", ln.strip()):
            paths[cur].append(ln.strip())
    empty_paths = [k for k, v in paths.items() if not v]
    missing_paths = [k for k in ("正常", "故障", "恢复") if k not in paths]

    # ---------- 报告 ----------
    def ok(msg):
        print("  [OK]   " + msg)

    def bad(msg):
        print("  [FAIL] " + msg)
        fails.append(msg)

    def warn(msg):
        print("  [WARN] " + msg)
        warns.append(msg)

    print("=" * 62)
    print("W6 状态机检查  file=%s" % Path(path).name)
    print("=" * 62)
    print("状态清单: %d 个 -> %s" % (len(declared), " / ".join(declared) or "(空)"))
    print("迁移表  : %d 条有效迁移" % len(trans))
    print("-" * 62)

    print("A. 表结构")
    if ghost:
        bad("残留模板示例行 %d 条，会被当成真迁移（幽灵状态）: %s"
            % (len(ghost), "; ".join(" | ".join(c) for c in ghost)))
    else:
        ok("无残留模板示例行")
    if bad_shape:
        bad("列数不是 5 的行 %d 条（表不可解析）: %s" % (len(bad_shape), bad_shape))
    else:
        ok("所有迁移行列数都是 5")
    if not trans:
        bad("没有任何有效迁移")
        print("-" * 62)
        print("结果: 不可检查（先补迁移表）")
        return 1

    print("B. 判据2/判据5-名称一致性")
    if unknown:
        bad("迁移表里出现未在状态清单声明的状态名: %s" % ", ".join(unknown))
    else:
        ok("迁移表状态名与状态清单一致")

    print("C. 判据1-无吸收态")
    if absorbing:
        bad("吸收态（没有出边 = 进去出不来）: %s" % ", ".join(absorbing))
    else:
        ok("每个状态都有出边")

    print("D. 判据2-可达性（从 %s 出发）" % (init or "未识别初态"))
    if not init:
        bad("状态清单里找不到初态（待机/IDLE）")
    elif unreachable:
        bad("不可达状态（永远进不去 = 死代码）: %s" % ", ".join(unreachable))
    else:
        ok("所有状态从初态可达")

    print("E. 判据3-守卫可执行性")
    if nonbool:
        bad("守卫一格写了多个条件（写不成一行 if）%d 条: %s"
            % (len(nonbool), "; ".join("%s->%s:%s" % (c[0], c[4], c[2]) for c in nonbool)))
    else:
        ok("守卫列无多条件混写")
    if no_guard:
        warn("守卫为空 %d 条（需人工确认是'该事件必然触发'还是'还没想清楚'）: %s"
             % (len(no_guard), "; ".join("%s->%s via %s" % (c[0], c[4], c[1]) for c in no_guard)))

    print("F. 判据4-事件必须有触发者")
    if no_event:
        bad("事件列为空 %d 条（没有触发者的迁移在代码里永远不执行）: %s"
            % (len(no_event), "; ".join("%s->%s" % (c[0], c[4]) for c in no_event)))
    else:
        ok("每条迁移都有事件")

    print("G. 状态清单完整性")
    if leave_empty:
        bad("状态清单里'靠什么离开'为空: %s" % ", ".join(leave_empty))
    else:
        ok("每个状态都写了离开条件")

    print("H. 三条路径")
    if empty_paths:
        bad("路径内容为空: %s" % ", ".join(empty_paths))
    if missing_paths:
        bad("缺少路径段: %s" % ", ".join(missing_paths))
    if not empty_paths and not missing_paths:
        ok("正常/故障/恢复三条路径都有内容")

    print("-" * 62)
    print("结果: %s   (FAIL %d / WARN %d)" % ("不通过" if fails else "通过", len(fails), len(warns)))
    return 1 if fails else 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("用法: python scripts/check-state-machine.py <设计文件.md>")
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
