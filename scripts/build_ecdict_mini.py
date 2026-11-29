#!/usr/bin/env python3
"""从 ECDICT 完整 CSV 构建精简离线词库 SQLite。

只保留常用词（带考试标签或 BNC/COCA 词频排名靠前），打进 App 供断网查词兜底。
用法：python3 scripts/build_ecdict_mini.py /tmp/ecdict.csv TransMobile/Resources/ecdict-mini.sqlite
"""

import csv
import os
import sqlite3
import sys

EXAM_TAGS = {"zk", "gk", "cet4", "cet6", "ky", "ielts", "toefl", "gre"}
RANK_LIMIT = 30000          # BNC/COCA 词频排名上限
POS_MAP = {"n": "n.", "v": "v.", "a": "adj.", "r": "adv.", "d": "adv.",
           "p": "prep.", "c": "conj.", "u": "int.", "i": "int.", "m": "num."}


def pos_letters(pos_field: str) -> str:
    """ECDICT 的 pos 形如 'n:63.08/v:36.92'，转成 'n. / v.'"""
    out = []
    for part in pos_field.split("/"):
        letter = part.split(":")[0].strip().lower()
        if letter in POS_MAP and POS_MAP[letter] not in out:
            out.append(POS_MAP[letter])
    return " / ".join(out)


def main(csv_path: str, out_path: str) -> None:
    kept = 0
    if os.path.exists(out_path):
        os.remove(out_path)
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    conn = sqlite3.connect(out_path)
    conn.execute("CREATE TABLE ecdict (word TEXT PRIMARY KEY, phonetic TEXT, pos TEXT, translation TEXT)")
    with open(csv_path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            word = (row.get("word") or "").strip()
            translation = (row.get("translation") or "").strip()
            if not word or not translation or " " in word:
                continue
            tag = row.get("tag") or ""
            try:
                bnc = int(row.get("bnc") or 0)
                frq = int(row.get("frq") or 0)
            except ValueError:
                bnc = frq = 0
            tagged = any(t in EXAM_TAGS for t in tag.split())
            common = (0 < bnc <= RANK_LIMIT) or (0 < frq <= RANK_LIMIT)
            if not (tagged or common):
                continue
            phonetic = (row.get("phonetic") or "").strip()
            pos = pos_letters(row.get("pos") or "")
            conn.execute("INSERT OR REPLACE INTO ecdict VALUES (?,?,?,?)",
                         (word, phonetic, pos, translation.replace("\\n", "\n")))
            kept += 1
    conn.commit()
    conn.close()
    print(f"词条 {kept}，输出 {os.path.getsize(out_path) / 1048576:.1f} MB")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
