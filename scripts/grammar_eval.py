#!/usr/bin/env python3
"""语法标注语料评测。

把 scripts/grammar_corpus.txt 里的中文逐句发给 DeepSeek，打印译文和模型返回的
标注，并检查每条标注是否能在译文里找到。用来在改提示词后快速看覆盖率/错标，
不替代 TransMobileTests 里对 GrammarSegments 的离线单测。

用法：
    python3 scripts/grammar_eval.py            # 跑全部
    python3 scripts/grammar_eval.py --limit 5  # 只跑前 5 句
"""

import argparse
import json
import re
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SERVICE = ROOT / "TransMobile/Services/DeepSeekService.swift"
CONFIG = ROOT / "TransMobile/Services/AppConfig.swift"
CORPUS = ROOT / "scripts/grammar_corpus.txt"

KINDS = ("verb", "preposition", "connector", "nonfinite")


def read_prompt():
    src = SERVICE.read_text(encoding="utf-8")
    m = re.search(r'translatePrompt = """\n(.*?)\n    """', src, re.S)
    if not m:
        sys.exit("读不到 DeepSeekService.swift 里的 translatePrompt")
    return m.group(1)


def read_key():
    src = CONFIG.read_text(encoding="utf-8")
    m = re.search(r'defaultAPIKey = "([^"]+)"', src)
    if not m:
        sys.exit("读不到 AppConfig.swift 里的 defaultAPIKey")
    return m.group(1)


def read_corpus(limit):
    lines = []
    for raw in CORPUS.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line and not line.startswith("#"):
            lines.append(line)
    return lines[:limit] if limit else lines


def translate(text, prompt, key):
    body = {
        "model": "deepseek-chat",
        "messages": [
            {"role": "system", "content": prompt},
            {"role": "user", "content": text},
        ],
        "temperature": 0.1,
        "response_format": {"type": "json_object"},
    }
    req = urllib.request.Request(
        "https://api.deepseek.com/chat/completions",
        data=json.dumps(body).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {key}",
        },
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
    return json.loads(payload["choices"][0]["message"]["content"])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--limit", type=int, default=0)
    parser.add_argument("--delay", type=float, default=0.3, help="每句之间的间隔秒数")
    args = parser.parse_args()

    prompt = read_prompt()
    key = read_key()
    corpus = read_corpus(args.limit)

    totals = {k: 0 for k in KINDS}
    missing_total = 0
    failed = 0

    for i, sentence in enumerate(corpus, 1):
        print(f"\n{i:02d}. {sentence}")
        try:
            data = translate(sentence, prompt, key)
        except Exception as exc:  # noqa: BLE001 - 评测脚本，直接报错继续
            print(f"    请求失败: {exc}")
            failed += 1
            continue

        translation = data.get("translation", "")
        print(f"    译文: {translation}")

        marks = data.get("grammar") or []
        missing = []
        for kind in KINDS:
            texts = [m.get("text", "") for m in marks if m.get("kind") == kind]
            if texts:
                print(f"    {kind:11s} " + " | ".join(texts))
                totals[kind] += len(texts)
        for m in marks:
            text = m.get("text", "")
            if text and text not in translation:
                missing.append(f"{m.get('kind')}:{text}")
        if missing:
            missing_total += len(missing)
            print("    ⚠ 不在译文里: " + " | ".join(missing))
        time.sleep(args.delay)

    print("\n" + "=" * 60)
    print(f"句子 {len(corpus)}，请求失败 {failed}")
    for kind in KINDS:
        print(f"  {kind:11s} {totals[kind]}")
    print(f"  找不到原文的标注 {missing_total}")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
