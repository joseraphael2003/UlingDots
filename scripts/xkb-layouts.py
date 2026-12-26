#!/usr/bin/env python3
"""Parse /usr/share/X11/xkb/rules/evdev.lst into a sorted JSON list of layouts and variants."""

import json
from pathlib import Path
import re
import sys

EVDEV_LST = Path("/usr/share/X11/xkb/rules/evdev.lst")
LAYOUT_RE = re.compile(r"^[a-z]{2,8}$")
VARIANT_RE = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
ENTRY_RE = re.compile(r"^\s+(\S+)\s+(.*)$")


def parse_evdev_lst(text):
    entries = []
    seen = set()
    section = None

    for line in text.splitlines():
        if line.startswith("! "):
            section = line[2:].strip()
            continue
        if section not in ("layout", "variant"):
            continue
        match = ENTRY_RE.match(line)
        if not match:
            continue
        code, description = match.group(1).strip(), match.group(2).strip()
        if section == "layout":
            if not LAYOUT_RE.fullmatch(code):
                continue
            key = (code, "")
            if key in seen:
                continue
            seen.add(key)
            entries.append({"layout": code, "variant": "", "label": description or code})
        else:
            if ":" not in description:
                continue
            layout, label = description.split(":", 1)
            layout = layout.strip()
            label = label.strip()
            if not LAYOUT_RE.fullmatch(layout) or not VARIANT_RE.fullmatch(code):
                continue
            key = (layout, code)
            if key in seen:
                continue
            seen.add(key)
            entries.append({"layout": layout, "variant": code, "label": label or f"{layout} ({code})"})

    entries.sort(key=lambda item: (item["label"].lower(), item["layout"], item["variant"]))
    return entries


def main():
    try:
        text = EVDEV_LST.read_text(encoding="utf-8")
    except OSError as exc:
        print(f"Could not read {EVDEV_LST}: {exc}", file=sys.stderr)
        return 1
    print(json.dumps(parse_evdev_lst(text), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
