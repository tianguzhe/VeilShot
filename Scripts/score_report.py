"""Check VeilCheck JSON independently and print a Markdown breakdown."""
import argparse
import json
from collections import Counter
from pathlib import Path


def read_scores(path):
    data = json.loads(path.read_text())
    if [r["index"] for r in data] != list(range(300)):
        raise ValueError("需要完整且不重复的 300 张成绩")
    if sum(not r["targets"] for r in data) != 60:
        raise ValueError("缺少纯负样本")
    for row in data:
        errors = Counter("extra" if s.startswith("extra ") else s.split()[1] for s in row["issues"])
        if not (
            row["masks"] == row["hits"] + errors["extra"]
            and row["hits"] == row["full"] + errors["partial"]
            and len(row["targets"]) == row["hits"] + errors["miss"] + errors["unmatched"]
            and row["over"] == errors["over"]
            and len(row["targets"]) in (0, 3)
            and len(row["targets"]) + len(row["controls"]) == 5
        ):
            raise ValueError(f"样本 {row['index']} 的计数与错误明细不一致")
    return data


def metrics(rows):
    sensitive = sum(len(r["targets"]) for r in rows)
    ordinary = sum(len(r["controls"]) for r in rows)
    hits, full, masks, over = [sum(r[k] for r in rows) for k in ["hits", "full", "masks", "over"]]
    return [(hits, sensitive), (hits, masks), (full, sensitive), (over, ordinary)]


def table_row(name, rows):
    values = [name, f"{sum(not r['issues'] for r in rows)}/{len(rows)}"]
    values.extend(f"{100 * a / b:.2f}% ({a}/{b})" if b else "—" for a, b in metrics(rows))
    print("| " + " | ".join(values) + " |")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scores", type=Path)
    parser.add_argument("--previous", type=Path, help="同一批图片的旧成绩")
    args = parser.parse_args()
    rows = read_scores(args.scores)
    print("| 组别 | 整图全对 | 召回率 | 精确率 | 完整覆盖率 | 普通字段误遮率 |")
    print("|---|---:|---:|---:|---:|---:|")
    if args.previous:
        old = read_scores(args.previous)
        if any(a[k] != b[k] for a, b in zip(old, rows) for k in ("targets", "controls", "tags")):
            raise ValueError("两组成绩的场景、标注或顺序不一致")
        table_row("上次", old)
    table_row("本次", rows)
    names = {
        "chat": "聊天", "terminal": "终端", "order": "订单", "web": "网页", "table": "表格",
        "dark": "深色", "light": "浅色", "jpeg": "JPEG", "plain": "原样",
        "lowContrast": "低对比度", "noise": "噪点", "blur": "模糊", "tilt": "倾斜",
    }
    for group in (0, 1, 2):
        for tag in sorted(set(r["tags"][group] for r in rows)):
            subset = [r for r in rows if r["tags"][group] == tag]
            table_row(names[tag], subset)
    table_row("纯负样本", [r for r in rows if not r["targets"]])
    if args.previous:
        regression = [str(r["index"]) for prev, r in zip(old, rows) if not prev["issues"] and r["issues"]]
        print("\n此前整图通过、本次出现问题的编号共", len(regression), "个。", "、".join(regression))
    for r in rows:
        if r["issues"]:
            print(f"\n- {r['index']}　{' / '.join(r['tags'])}　{' / '.join(r['issues'])}")
    limits = (98, 98, 99, -1)
    for (a, b), limit in zip(metrics(rows), limits):
        sign = 1 if limit >= 0 else -1
        if b == 0 or sign * a * 100 < limit * b:
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
