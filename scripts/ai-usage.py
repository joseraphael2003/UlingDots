#!/usr/bin/env python3
"""How much of each AI plan is left, as one JSON document for the shell.

  ai-usage.py list                 installed providers: [{"id", "name", "color", "icon"}]
  ai-usage.py fetch [id ...]       {"<id>": {"plan", "windows"} or {"error"}} (all when no id is given)

Built in: Claude (`claude`), Codex (`codex`) and Antigravity (`agy`), each through its own
command line and login. No request here starts a model turn.

Add your own: put an executable in ~/.config/uling-dots/usage.d/. Its file name without the
extension is the id, and `<id>.svg` next to it is the icon. It prints:

  {"name": "Example", "color": "#4D9DE0", "plan": "Pro",
   "windows": [{"label": "5H", "leftPct": 72, "resetsAt": 1798323288},
               {"label": "Balance", "value": "$12.40"}]}

A window needs `leftPct` (0-100, percent LEFT) or `value` (short text). `resetsAt` is optional: Unix
seconds or an ISO 8601 date. `group` is optional and puts windows under a heading. On failure, print
{"error": "Not signed in"} or exit with an error. Run with "info", it may print only name and color,
which saves a request; an executable that ignores the argument works too.
"""

import json
import os
import re
import select
import shutil
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path

HOME = Path.home()
USER_DIR = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config") / "uling-dots/usage.d"
WORK_DIR = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"  # neutral: no project settings are picked up
SEARCH_PATH = os.pathsep.join([os.environ.get("PATH", ""), str(HOME / ".local/bin")])
TIMEOUT = 20
INFO_TIMEOUT = 3
MAX_WINDOWS = 8


class UsageError(Exception):
    """A reason short enough to show in Settings."""


def run(command, lines=None, until=None, timeout=TIMEOUT):
    """Run `command` and return its stdout. With `until`, keep stdin open and stop once it matches a line."""
    process = subprocess.Popen(
        command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
        cwd=WORK_DIR, env={**os.environ, "PATH": SEARCH_PATH}, start_new_session=True)
    deadline = time.monotonic() + timeout
    output = b""
    try:
        try:
            process.stdin.write("".join(json.dumps(line) + "\n" for line in lines or []).encode())
            process.stdin.flush()
            if not until:
                process.stdin.close()
        except BrokenPipeError:
            pass
        while True:
            left = deadline - time.monotonic()
            if left <= 0:
                raise UsageError("Timed out")
            if not select.select([process.stdout], [], [], left)[0]:
                continue
            chunk = os.read(process.stdout.fileno(), 65536)
            if not chunk:
                break
            output += chunk
            if until and any(until(line) for line in output.split(b"\n")[:-1]):
                return output.decode(errors="replace")
        if process.wait(max(0.1, deadline - time.monotonic())) != 0:
            raise UsageError("The command failed")
        return output.decode(errors="replace")
    except subprocess.TimeoutExpired:
        raise UsageError("Timed out") from None
    finally:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()


def json_lines(text):
    for line in text.splitlines():
        try:
            value = json.loads(line)
        except ValueError:
            continue
        if isinstance(value, dict):
            yield value


def claude(binary):
    # The same request the CLI's own /usage screen makes. Personal settings, hooks, tools and MCP
    # servers stay off, and no prompt is sent.
    requests = [("init", {"subtype": "initialize"}), ("usage", {"subtype": "get_usage", "skip_behaviors": True})]
    text = run([binary, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "", "--tools", ""],
               [{"type": "control_request", "request_id": i, "request": r} for i, r in requests])
    reply = next((m["response"] for m in json_lines(text)
                  if m.get("type") == "control_response" and m["response"].get("request_id") == "usage"), {})
    usage = reply.get("response") or {}
    if not usage.get("rate_limits_available"):
        raise UsageError("Sign in with a Claude plan: claude auth login")
    limits = usage.get("rate_limits") or {}
    windows = [{"label": label, "leftPct": 100 - limits[key]["utilization"], "resetsAt": limits[key].get("resets_at")}
               for key, label in (("five_hour", "5H"), ("seven_day", "7D")) if limits.get(key)]
    return {"plan": (usage.get("subscription_type") or "").capitalize(), "windows": windows}


def codex(binary):
    def is_reply(line):
        return any(message.get("id") == 2 for message in json_lines(line.decode(errors="replace")))

    text = run([binary, "app-server"], [
        {"id": 1, "method": "initialize", "params": {"clientInfo": {"name": "uling-dots", "version": "1"}}},
        {"method": "initialized"},
        {"id": 2, "method": "account/rateLimits/read"},
    ], until=is_reply)
    reply = next((m for m in json_lines(text) if m.get("id") == 2), {})
    if "result" not in reply:
        raise UsageError("Sign in with ChatGPT: codex login")
    limits = reply["result"].get("rateLimits") or {}
    windows = []
    for window in filter(None, (limits.get("primary"), limits.get("secondary"))):
        minutes = window.get("windowDurationMins") or 0
        label = f"{minutes // 1440}D" if minutes >= 1440 else f"{minutes // 60}H" if minutes >= 60 else f"{minutes}M"
        windows.append({"label": label, "leftPct": 100 - window["usedPercent"], "resetsAt": window.get("resetsAt")})
    return {"plan": (limits.get("planType") or "").capitalize(), "windows": windows}


def antigravity(binary):
    data = json.loads(run([binary, "usage", "--json"]))
    if data.get("status") != "SUCCESS":
        raise UsageError("Sign in to Antigravity: agy")
    groups = {"gemini": "Gemini models", "3p": "Claude & GPT models"}
    labels = {"5h": "5H", "weekly": "7D"}
    windows = [
        {"group": groups[prefix], "label": labels[bucket["window"]],
         "leftPct": bucket["remaining_fraction"] * 100, "resetsAt": bucket.get("reset_time")}
        for prefix in groups
        for window in labels
        for group in data["command"]["data"]["groups"]
        for bucket in group.get("buckets") or []
        if bucket.get("window") == window and str(bucket.get("id", "")).startswith(prefix + "-")
        and bucket.get("remaining_fraction") is not None
    ]
    return {"windows": windows}


BUILT_IN = {
    "claude": ("Claude", "claude", claude),
    "codex": ("Codex", "codex", codex),
    "antigravity": ("Antigravity", "agy", antigravity),
}


def user_providers():
    """Executables in usage.d by id. Files other users can change are never run."""
    found = {}
    if not USER_DIR.is_dir():
        return found
    for path in sorted(USER_DIR.iterdir()):
        if path.stem in BUILT_IN or not re.fullmatch(r"[A-Za-z0-9_-]{1,32}", path.stem):
            continue
        if path.is_file() and os.access(path, os.X_OK) and not path.stat().st_mode & 0o022:
            found.setdefault(path.stem, path)
    return found


def text_field(value, limit):
    return " ".join(value.split())[:limit] if isinstance(value, str) else ""


def reset_ms(value):
    if isinstance(value, str):
        try:
            value = datetime.fromisoformat(value).timestamp()
        except ValueError:
            return 0
    return round(value * 1000) if isinstance(value, (int, float)) and 0 < value < 1e11 else 0


def normalise(report):
    if not isinstance(report, dict):
        raise UsageError("Unexpected output")
    if report.get("error"):
        raise UsageError(text_field(report["error"], 80) or "The provider reported an error")
    windows = []
    for window in (report.get("windows") or [])[:MAX_WINDOWS]:
        entry = {"label": text_field(window.get("label"), 8), "group": text_field(window.get("group"), 32),
                 "resetsAtMs": reset_ms(window.get("resetsAt"))}
        left, value = window.get("leftPct"), text_field(window.get("value"), 12)
        if isinstance(left, (int, float)) and left == left:
            entry["leftPct"] = max(0, min(100, round(left)))
        elif value:
            entry["value"] = value
        else:
            continue
        windows.append(entry)
    if not windows:
        raise UsageError("No limits reported")
    return {"plan": text_field(report.get("plan"), 24), "windows": windows}


def fetch(provider_id, users):
    try:
        if provider_id in BUILT_IN:
            _, command, read = BUILT_IN[provider_id]
            binary = shutil.which(command, path=SEARCH_PATH)
            if not binary:
                raise UsageError(f"{command} is not installed")
            return normalise(read(binary))
        if provider_id not in users:
            raise UsageError("Provider not found")
        return normalise(json.loads(run([str(users[provider_id])])))
    except UsageError as error:
        return {"error": str(error)}
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return {"error": "Unexpected output"}


def describe(provider_id, path):
    try:
        info = json.loads(run([str(path), "info"], timeout=INFO_TIMEOUT))
    except (UsageError, OSError, ValueError):
        info = {}
    if not isinstance(info, dict):
        info = {}
    color = info.get("color")
    icon = path.with_name(provider_id + ".svg")
    return {"id": provider_id, "name": text_field(info.get("name"), 24) or provider_id,
            "color": color if isinstance(color, str) and re.fullmatch(r"#[0-9A-Fa-f]{6}", color) else "",
            "icon": icon.as_uri() if icon.is_file() else ""}


def main():
    users = user_providers()
    action, ids = (sys.argv[1] if len(sys.argv) > 1 else ""), sys.argv[2:]
    with ThreadPoolExecutor(max_workers=8) as pool:
        if action == "list":
            result = [{"id": i, "name": name, "color": "", "icon": ""}
                      for i, (name, command, _) in BUILT_IN.items() if shutil.which(command, path=SEARCH_PATH)]
            result += pool.map(describe, users.keys(), users.values())
        elif action == "fetch":
            ids = ids or [*BUILT_IN, *users]
            result = dict(zip(ids, pool.map(lambda i: fetch(i, users), ids)))
        else:
            sys.exit(__doc__)
    print(json.dumps(result))


if __name__ == "__main__":
    main()
