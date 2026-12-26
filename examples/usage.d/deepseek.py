#!/usr/bin/env python3
"""DeepSeek balance for the AI usage island. An example to copy for other providers.

Copy to ~/.config/uling-dots/usage.d/, make it executable (chmod 700), and put your API key in
~/.config/uling-dots/deepseek.key (chmod 600). A deepseek.svg next to this file becomes the icon.
Test it by running it: it prints what the shell reads. The format is explained at the top of
scripts/ai-usage.py.
"""

import json
import sys
import urllib.request
from pathlib import Path

INFO = {"name": "DeepSeek", "color": "#4D6BFE"}


def report():
    key = Path("~/.config/uling-dots/deepseek.key").expanduser()
    if not key.is_file():
        return {**INFO, "error": "Add your key to deepseek.key"}
    request = urllib.request.Request("https://api.deepseek.com/user/balance", headers={
        "Authorization": f"Bearer {key.read_text().strip()}", "Accept": "application/json"})
    with urllib.request.urlopen(request, timeout=15) as reply:
        balances = json.load(reply)["balance_infos"]
    return {**INFO, "windows": [
        {"label": b["currency"], "value": f"{float(b['total_balance']):.2f}"} for b in balances]}


print(json.dumps(INFO if sys.argv[1:] == ["info"] else report()))
