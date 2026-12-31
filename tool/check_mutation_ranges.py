#!/usr/bin/env python3
"""mutation_test.xml の各行範囲の先頭が、期待する関数名を含むか確かめる。

行番号がずれると毎週の点数が別の場所を測る。ずれていたら失敗する。
"""

from __future__ import annotations

import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
XML_PATH = ROOT / "tool" / "mutation_test.xml"

# XML の <lines begin> と一致させる。先頭行にこの文字列が必要。
ANCHORS: list[tuple[str, int, str]] = [
    ("lib/domain/services/character_generator.dart", 12, "generateSeed"),
    ("lib/domain/services/character_generator.dart", 113, "_calculateBaseStats"),
    ("lib/domain/services/power_rating_service.dart", 89, "powerScore"),
    ("lib/domain/services/power_rating_service.dart", 150, "_tierFor"),
    ("lib/domain/services/battle_engine.dart", 166, "while"),
    ("lib/domain/services/battle_engine.dart", 413, "_resolveTimeoutWinner"),
    ("lib/domain/models/stats.dart", 41, "hpPercentage"),
    ("lib/domain/models/stats.dart", 44, "isAlive"),
    ("lib/domain/enums/element_type.dart", 26, "multiplierAgainst"),
    ("lib/domain/enums/element_type.dart", 42, "elementFromOsVersion"),
]


def _file_path(file_el: ET.Element) -> str:
    raw = (file_el.text or "").strip()
    if not raw:
        raise SystemExit("mutation_test.xml: <file> にパスが無い")
    return raw.splitlines()[0].strip()


def xml_ranges(xml_path: Path) -> list[tuple[str, int, int]]:
    tree = ET.parse(xml_path)
    root = tree.getroot()
    found: list[tuple[str, int, int]] = []
    for file_el in root.findall("./files/file"):
        path = _file_path(file_el)
        for lines_el in file_el.findall("lines"):
            begin = lines_el.get("begin")
            end = lines_el.get("end")
            if begin is None or end is None:
                raise SystemExit(f"{path}: <lines> に begin/end が無い")
            found.append((path, int(begin), int(end)))
    return found


def line_at(path: Path, lineno: int) -> str:
    lines = path.read_text(encoding="utf-8").splitlines()
    if lineno < 1 or lineno > len(lines):
        raise SystemExit(f"{path}: {lineno} 行目が無い（ファイルは {len(lines)} 行）")
    return lines[lineno - 1]


def main() -> int:
    if not XML_PATH.is_file():
        print(f"設定が無い: {XML_PATH}", file=sys.stderr)
        return 1

    ranges = xml_ranges(XML_PATH)
    xml_begins = {(path, begin) for path, begin, _end in ranges}
    anchor_begins = {(path, begin) for path, begin, _needle in ANCHORS}

    errors: list[str] = []
    extra = xml_begins - anchor_begins
    missing = anchor_begins - xml_begins
    if extra:
        errors.append(f"XML にあるが ANCHORS に無い範囲: {sorted(extra)}")
    if missing:
        errors.append(f"ANCHORS にあるが XML に無い範囲: {sorted(missing)}")

    for path, begin, needle in ANCHORS:
        source = ROOT / path
        if not source.is_file():
            errors.append(f"ソースが無い: {path}")
            continue
        text = line_at(source, begin)
        if needle not in text:
            errors.append(
                f"{path}:{begin} の先頭行に `{needle}` が無い: {text!r}"
            )

    if errors:
        print("行範囲チェック失敗（ソースを直したら XML の行番号も直す）:", file=sys.stderr)
        for err in errors:
            print(f"  {err}", file=sys.stderr)
        return 1

    print(f"行範囲チェック OK（{len(ANCHORS)} 範囲）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
