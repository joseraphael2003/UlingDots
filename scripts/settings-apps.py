#!/usr/bin/env python3
"""List and set installed default applications for UlingDots Settings."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROLES = {
    "browser": ["x-scheme-handler/http", "x-scheme-handler/https", "text/html"],
    "mail": ["x-scheme-handler/mailto"],
    "files": ["inode/directory"],
    "pdf": ["application/pdf"],
    "images": ["image/png", "image/jpeg", "image/gif", "image/webp", "image/bmp", "image/tiff", "image/svg+xml"],
    "video": ["video/mp4", "video/webm", "video/x-matroska", "video/ogg", "video/quicktime"],
    "audio": ["audio/mpeg", "audio/ogg", "audio/flac", "audio/wav", "audio/mp4", "audio/x-wav"],
    "text": ["text/plain", "text/markdown", "application/json", "text/x-python", "text/x-shellscript"],
}
MULTI = {"images", "video", "audio"}
SETTINGS = Path.home() / ".config" / "uling-dots/settings.json"


def _gio():
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio
    return Gio


def _app_info_rows(items):
    rows = {}
    for app in items:
        desktop_id = app.get_id()
        if not desktop_id:
            continue
        rows[desktop_id] = {"id": desktop_id, "name": app.get_name(),
                            "icon": app.get_icon().to_string() if app.get_icon() else ""}
    return sorted(rows.values(), key=lambda row: (row["name"].casefold(), row["id"]))


def _type_candidates(Gio, mime):
    return _app_info_rows(Gio.AppInfo.get_all_for_type(mime) or [])


def _role_candidates(Gio, role):
    candidates = {}
    for mime in ROLES[role]:
        for row in _type_candidates(Gio, mime):
            candidates[row["id"]] = row
    return sorted(candidates.values(), key=lambda row: (row["name"].casefold(), row["id"]))


def _terminal_candidates(Gio):
    from gi.repository import GioUnix
    rows = {}
    for app in Gio.AppInfo.get_all() or []:
        desktop_id = app.get_id()
        if not desktop_id:
            continue
        info = GioUnix.DesktopAppInfo.new(desktop_id)
        if info and "TerminalEmulator" in (info.get_categories() or "").split(";"):
            rows[desktop_id] = {"id": desktop_id, "name": info.get_name(),
                                "icon": info.get_icon().to_string() if info.get_icon() else ""}
    return sorted(rows.values(), key=lambda row: (row["name"].casefold(), row["id"]))


def _terminal_default():
    try:
        document = json.loads(SETTINGS.read_text())
    except (OSError, ValueError):
        return ""
    if not isinstance(document, dict) or not isinstance(document.get("apps"), dict):
        return ""
    value = document["apps"].get("terminal", "")
    return value if isinstance(value, str) else ""


def _write_terminal_default(desktop_id):
    try:
        document = json.loads(SETTINGS.read_text())
    except FileNotFoundError:
        document = {"version": 1}
    if not isinstance(document, dict) or document.get("version") != 1 \
            or not isinstance(document.get("apps", {}), dict):
        raise ValueError("The settings file is invalid; no changes were made.")
    document["apps"] = dict(document.get("apps", {}), terminal=desktop_id)
    SETTINGS.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".settings-", dir=SETTINGS.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(document, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, SETTINGS)
    finally:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass


def list_apps():
    Gio = _gio()
    result = {}
    for role, types in ROLES.items():
        defaults = {}
        for mime in types:
            current = Gio.AppInfo.get_default_for_type(mime, False)
            defaults[mime] = current.get_id() if current else ""
        result[role] = {"types": types, "defaults": defaults,
                        "candidates": _role_candidates(Gio, role)}
    result["terminal"] = {"types": [], "defaults": {"terminal": _terminal_default()},
                          "candidates": _terminal_candidates(Gio)}
    return result


def set_app(role, desktop_id):
    if role not in {*ROLES, "terminal"}:
        raise ValueError("Unknown application role.")
    Gio = _gio()
    candidates = _terminal_candidates(Gio) if role == "terminal" else _role_candidates(Gio, role)
    if desktop_id not in {row["id"] for row in candidates}:
        raise ValueError("The selected application is not an installed candidate for this role.")
    if role == "terminal":
        _write_terminal_default(desktop_id)
        return {"role": role, "id": desktop_id}

    types = ROLES[role]
    if role in MULTI:
        types = [mime for mime in types if desktop_id in {row["id"] for row in _type_candidates(Gio, mime)}]
        if not types:
            raise ValueError("The selected application supports none of the common types for this role.")
    for mime in types:
        subprocess.run(["xdg-mime", "default", desktop_id, mime], check=True, capture_output=True, text=True)
    return {"role": role, "id": desktop_id, "types": types}


def main(argv):
    if len(argv) == 2 and argv[1] == "list":
        print(json.dumps(list_apps(), separators=(",", ":")))
        return 0
    if len(argv) == 4 and argv[1] == "set":
        print(json.dumps(set_app(argv[2], argv[3]), separators=(",", ":")))
        return 0
    print(json.dumps({"error": "Usage: settings-apps.py list | set ROLE DESKTOP_ID"}, separators=(",", ":")))
    return 2


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv))
    except (OSError, ValueError, subprocess.SubprocessError, ImportError) as error:
        print(json.dumps({"error": str(error)}, separators=(",", ":")))
        raise SystemExit(1)
