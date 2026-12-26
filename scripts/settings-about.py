#!/usr/bin/env python3
"""Read-only system summary and sanitized diagnostics for Settings > About."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess


def _run(args):
    try:
        proc = subprocess.run(args, capture_output=True, text=True, timeout=5, check=False)
        if proc.returncode != 0:
            return ""
        return proc.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def _read_os():
    try:
        text = Path("/etc/os-release").read_text(encoding="utf-8", errors="replace")
    except OSError:
        return "Unknown"
    values = {}
    for line in text.splitlines():
        if "=" not in line:
            continue
        key, val = line.split("=", 1)
        values[key.strip()] = val.strip().strip('"').strip("'")
    return values.get("PRETTY_NAME") or values.get("NAME") or "Unknown"


def _read_kernel():
    return _run(["uname", "-r"]) or os.uname().release or "Unknown"


def _read_cpu():
    def _clean(value):
        return re.sub(r"\s+with\s+Radeon\s+Graphics\b", "", value, flags=re.IGNORECASE).strip()

    try:
        for line in Path("/proc/cpuinfo").read_text(encoding="utf-8", errors="replace").splitlines():
            if line.lower().startswith("model name") and ":" in line:
                value = _clean(line.split(":", 1)[1].strip())
                if value:
                    return value
    except OSError:
        pass
    out = _run(["lscpu"])
    for line in out.splitlines():
        if line.lower().startswith("model name:") or line.lower().startswith("name:"):
            value = _clean(line.split(":", 1)[1].strip())
            if value:
                return value
    return "Unknown"


def _format_bytes(num_bytes):
    gib = num_bytes / (1024 ** 3)
    if gib >= 100:
        return f"{gib:.0f} GiB"
    return f"{gib:.1f} GiB"


def _read_ram():
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8", errors="replace").splitlines():
            if line.startswith("MemTotal:"):
                parts = line.split()
                if len(parts) >= 2 and parts[1].isdigit():
                    return _format_bytes(int(parts[1]) * 1024)
    except OSError:
        pass
    return "Unknown"


def _read_disk():
    try:
        usage = shutil.disk_usage("/")
        used_gib = usage.used / (1024 ** 3)
        total_gib = usage.total / (1024 ** 3)
        pct = int(round((usage.used / usage.total) * 100)) if usage.total > 0 else 0
        return f"{used_gib:.0f} / {total_gib:.0f} GiB ({pct}%)"
    except OSError:
        return "Unknown"


def _short_gpu_name(raw_name):
    # Strip trailing PCI ID bracket like [10de:2520] and (rev ..)
    text = re.sub(r"\s*\[[0-9a-fA-F]{4}:[0-9a-fA-F]{4}\]", "", raw_name)
    text = re.sub(r"\s*\(rev [^)]+\)", "", text).strip()
    # Prefer the marketing name inside brackets (ignore [AMD/ATI])
    brackets = [b.strip() for b in re.findall(r"\[([^\]]+)\]", text) if b.strip().upper() != "AMD/ATI"]
    if brackets:
        name = brackets[-1]
        if " / " in name and "series" in name.lower():
            name = name.split(" / ", 1)[0].strip()
        return name
    return text or raw_name


def _read_gpus():
    out = _run(["lspci", "-nnk"])
    if not out:
        return []
    gpus = []
    current = None
    for line in out.splitlines():
        if line and not line[0].isspace():
            if current:
                gpus.append(current)
                current = None
            match = re.search(r"(?:VGA compatible controller|3D controller|Display controller)\s*(?:\[[^\]]+\])?:\s*(.+)", line)
            if match:
                raw_name = match.group(1).strip()
                current = {
                    "name": _short_gpu_name(raw_name),
                    "driver": "Unknown",
                }
        elif current and "Kernel driver in use:" in line:
            driver = line.split(":", 1)[1].strip()
            if driver:
                current["driver"] = driver
    if current:
        gpus.append(current)
    return gpus


def _read_displays():
    raw = _run(["hyprctl", "monitors", "all", "-j"])
    if not raw:
        return []
    try:
        data = json.loads(raw)
    except ValueError:
        return []
    if not isinstance(data, list):
        return []
    displays = []
    for mon in data:
        if not isinstance(mon, dict):
            continue
        name = str(mon.get("name") or "").strip()
        if not name or name == "FALLBACK" or name.startswith("HEADLESS"):
            continue
        # Use make and model ONLY (never description, which may include serial numbers).
        make = re.sub(r"\bCorporation\b", "", str(mon.get("make") or ""), flags=re.IGNORECASE).strip()
        model = str(mon.get("model") or "").strip()
        label = re.sub(r"\s+", " ", " ".join(part for part in (make, model) if part)) or "Display"
        if mon.get("disabled"):
            mode = "Off"
        else:
            w = mon.get("width")
            h = mon.get("height")
            rr = mon.get("refreshRate")
            if w and h and rr:
                mode = f"{w}x{h}@{float(rr):.2f} Hz"
            elif w and h:
                mode = f"{w}x{h}"
            else:
                mode = "Active"
        displays.append({"name": name, "label": label, "mode": mode})
    return displays


def _read_hyprland():
    raw = _run(["hyprctl", "version", "-j"])
    if raw:
        try:
            data = json.loads(raw)
            if isinstance(data, dict):
                tag = str(data.get("tag") or data.get("version") or "").strip()
                if tag:
                    return tag
        except ValueError:
            pass
    out = _run(["Hyprland", "--version"])
    if out:
        first = out.splitlines()[0].strip()
        match = re.search(r"Hyprland\s+([^\s]+)", first)
        return match.group(1) if match else first
    return "Unknown"


def _read_quickshell():
    for cmd in (["qs", "--version"], ["quickshell", "--version"]):
        out = _run(cmd)
        if out:
            first = out.splitlines()[0].strip()
            match = re.search(r"([0-9]+\.[0-9]+(?:\.[0-9]+)?)", first)
            return match.group(1) if match else (re.sub(r"^[Qq]uickshell\s+", "", first).strip() or first)
    return "Unknown"


def _build_diagnostics(info):
    lines = [
        f"OS: {info['os']}",
        f"Kernel: {info['kernel']}",
        f"CPU: {info['cpu']}",
        f"RAM: {info['ram']}",
        f"Disk: {info['disk']}",
        f"Hyprland: {info['hyprland']}",
        f"Quickshell: {info['quickshell']}",
    ]
    if info["gpus"]:
        for gpu in info["gpus"]:
            lines.append(f"GPU: {gpu['name']} [driver: {gpu['driver']}]")
    else:
        lines.append("GPU: Unknown")
    if info["displays"]:
        for disp in info["displays"]:
            lines.append(f"Display ({disp['name']}): {disp['label']} ({disp['mode']})")
    else:
        lines.append("Displays: Unknown")
    return "\n".join(lines) + "\n"


def main():
    info = {
        "os": _read_os(),
        "kernel": _read_kernel(),
        "cpu": _read_cpu(),
        "ram": _read_ram(),
        "gpus": _read_gpus(),
        "displays": _read_displays(),
        "hyprland": _read_hyprland(),
        "quickshell": _read_quickshell(),
        "disk": _read_disk(),
    }
    info["diagnostics"] = _build_diagnostics(info)
    print(json.dumps(info, ensure_ascii=False, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
