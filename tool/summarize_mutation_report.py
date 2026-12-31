#!/usr/bin/env python3
"""mutation_test のレポートからスコアと生き残った変異を抜き出す。"""

from __future__ import annotations

import argparse
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def _text(el: ET.Element | None) -> str:
    if el is None or el.text is None:
        return ""
    return el.text.strip()


def parse_xml(xml_path: Path) -> tuple[str, str, list[tuple[str, str, str, str]]]:
    tree = ET.parse(xml_path)
    root = tree.getroot()
    result = root.find("result")
    rating = result.get("rating", "N/A") if result is not None else "N/A"
    success = result.get("success", "") if result is not None else ""
    survivors: list[tuple[str, str, str, str]] = []
    for file_el in root.findall("file"):
        name = file_el.get("name", "")
        for mut in file_el.findall("mutation"):
            line = mut.get("line", "?")
            original = _text(mut.find("original"))
            modified = _text(mut.find("modified"))
            survivors.append((name, line, original, modified))
    return rating, success, survivors


def parse_stdout(stdout_path: Path | None) -> dict[str, str]:
    if stdout_path is None or not stdout_path.is_file():
        return {}
    text = stdout_path.read_text(encoding="utf-8", errors="replace")
    out: dict[str, str] = {}
    m = re.search(r"Total tests:\s*(\d+)", text)
    if m:
        out["total"] = m.group(1)
    m = re.search(r"Undetected Mutations:\s*(\d+)\s*\(([^)]+)\)", text)
    if m:
        out["undetected"] = m.group(1)
        out["undetected_pct"] = m.group(2)
    m = re.search(r"Timeouts:\s*(\d+)", text)
    if m:
        out["timeouts"] = m.group(1)
    m = re.search(r"Not covered by tests:\s*(\d+)", text)
    if m:
        out["not_covered"] = m.group(1)
    m = re.search(r"Elapsed:\s*(.+)", text)
    if m:
        out["elapsed"] = m.group(1).strip()
    m = re.search(r"Success:\s*(\w+),\s*Quality rating:\s*(\S+)", text)
    if m:
        out["success"] = m.group(1)
        out["rating"] = m.group(2)
    m = re.search(r"Found (\d+) mutations in (\d+) source files!", text)
    if m:
        out["found_mutations"] = m.group(1)
        out["source_files"] = m.group(2)
    return out


def score_line(stats: dict[str, str], survivor_count: int) -> str:
    total = int(stats["total"]) if "total" in stats else None
    if total is None or total <= 0:
        return (
            f"スコア: 不明（生き残った変異 {survivor_count} 件）。"
            "stdout.log から Total tests を読めなかった。"
            "mutation_test の表示が変わった可能性がある。"
        )
    undetected = int(stats.get("undetected", survivor_count))
    detected = max(total - undetected, 0)
    pct = 100.0 * detected / total
    return (
        f"スコア: {pct:.2f}% （検出 {detected} / 全 {total}、"
        f"未検出 {undetected}、うち XML の生き残り {survivor_count}）"
    )


def render_markdown(
    rating: str,
    success: str,
    survivors: list[tuple[str, str, str, str]],
    stats: dict[str, str],
) -> str:
    lines = [
        "## ミューテーションテスト結果",
        "",
        score_line(stats, len(survivors)),
        f"レーティング: {stats.get('rating', rating)}  /  threshold success={stats.get('success', success)}（閾値 0%。スコアでは失敗にしない）",
    ]
    if "elapsed" in stats:
        lines.append(f"経過時間: {stats['elapsed']}")
    if "timeouts" in stats or "not_covered" in stats:
        lines.append(
            f"タイムアウト: {stats.get('timeouts', '?')}  /  テスト未カバー: {stats.get('not_covered', '?')}"
        )
    lines.append(
        "読み方: CharacterGenerator に専用テストは無く、widget_test の同一スペック/シード比較だけ。"
        "clamp や分散の生き残りは、専用テストが無いための点数の低さになりやすい。"
    )
    lines.extend(["", f"生き残った変異: {len(survivors)} 件", ""])
    if not survivors:
        lines.append("生き残りなし。")
        return "\n".join(lines) + "\n"
    lines.append("| ファイル | 行 | 元 | 変異 |")
    lines.append("|---|---|---|---|")
    for name, line, original, modified in survivors:
        orig = original.replace("|", "\\|").replace("\n", " ")
        mod = modified.replace("|", "\\|").replace("\n", " ")
        if len(orig) > 80:
            orig = orig[:77] + "..."
        if len(mod) > 80:
            mod = mod[:77] + "..."
        lines.append(f"| `{name}` | {line} | `{orig}` | `{mod}` |")
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "report_dir",
        nargs="?",
        default="mutation-test-report",
        help="mutation_test -o の出力ディレクトリ",
    )
    args = parser.parse_args()
    report_dir = Path(args.report_dir)
    xml_path = report_dir / "mutation-test-report.xml"
    if not xml_path.is_file():
        print(f"レポートが見つからない: {xml_path}", file=sys.stderr)
        return 1
    rating, success, survivors = parse_xml(xml_path)
    stats = parse_stdout(report_dir / "stdout.log")
    if "total" not in stats:
        print(
            "警告: stdout.log から Total tests を読めなかった。"
            "mutation_test の表示が変わった可能性がある。",
            file=sys.stderr,
        )
    markdown = render_markdown(rating, success, survivors, stats)
    summary_path = report_dir / "summary.md"
    summary_path.write_text(markdown, encoding="utf-8")
    print(markdown, end="")
    gh_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if gh_summary:
        with open(gh_summary, "a", encoding="utf-8") as fh:
            fh.write(markdown)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
