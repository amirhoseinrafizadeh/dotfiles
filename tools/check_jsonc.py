#!/usr/bin/env python3
"""Minimal JSONC (JSON + // comments) checker used to validate the waybar configs.

Usage: python3 tools/check_jsonc.py .config/waybar/config .config/waybar/modules.json ...
Exits non-zero if any file cannot be parsed after comment stripping.
"""
from __future__ import annotations

import json
import re
import sys
import pathlib


def strip_comments(text: str) -> str:
    """Remove // and /* */ comments that are not inside a string literal."""
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            i = n if end == -1 else end + 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


TRAILING_COMMA = re.compile(r",(\s*[}\]])")


def main(argv: list[str]) -> int:
    targets = [pathlib.Path(a) for a in argv[1:]]
    failures = 0
    for path in targets:
        raw = path.read_text()
        cleaned = TRAILING_COMMA.sub(r"\1", strip_comments(raw))
        try:
            json.loads(cleaned)
        except json.JSONDecodeError as exc:
            failures += 1
            print(f"FAIL {path}: {exc}")
            line = exc.lineno
            start = max(0, line - 3)
            for num, text in enumerate(cleaned.splitlines()[start:line + 1], start + 1):
                print(f"     {num:>4}: {text}")
        else:
            print(f"ok   {path}")
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
