#!/usr/bin/env python3
"""List and set installed default applications for UlingDots Settings."""

import json
import os
from pathlib import Path
import re
import shutil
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
ICON_ORIGINAL = Path.home() / ".config" / "uling-dots/.icons-original.json"
PLASMA_CHANGEICONS = Path("/usr/lib/plasma-changeicons")
KDE_PLATFORM_PLUGIN = Path("/usr/lib/qt6/plugins/platformthemes/KDEPlasmaPlatformTheme6.so")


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


def _write_json(path, document):
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=f".{path.name}-", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(document, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass


def _write_terminal_default(desktop_id):
    try:
        document = json.loads(SETTINGS.read_text())
    except FileNotFoundError:
        document = {"version": 1}
    if not isinstance(document, dict) or document.get("version") != 1 \
            or not isinstance(document.get("apps", {}), dict):
        raise ValueError("The settings file is invalid; no changes were made.")
    document["apps"] = dict(document.get("apps", {}), terminal=desktop_id)
    _write_json(SETTINGS, document)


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


def _run(command, what):
    try:
        subprocess.run(command, check=True, capture_output=True, text=True)
    except FileNotFoundError:
        raise ValueError(f"{what}: {command[0]} is not installed.")
    except subprocess.CalledProcessError as error:
        detail = (error.stderr or error.stdout or "").strip()
        raise ValueError(f"{what}." + (f" {detail}" if detail else ""))


def _read_ini(path):
    sections = {}
    current = None
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return sections
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = sections.setdefault(line[1:-1], {})
        elif "=" in line and current is not None:
            key, value = line.split("=", 1)
            current[key.strip()] = value.strip()
    return sections


def _kdeglobals_path():
    base = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
    return base / "kdeglobals"


def _kde_icon_theme():
    return _read_ini(_kdeglobals_path()).get("Icons", {}).get("Theme", "")


def _has_gsettings():
    if not shutil.which("gsettings"):
        return False
    try:
        output = subprocess.run(["gsettings", "list-schemas"], check=True,
                                capture_output=True, text=True).stdout
    except (OSError, subprocess.SubprocessError):
        return False
    return "org.gnome.desktop.interface" in output.splitlines()


def _gnome_icon_theme():
    try:
        output = subprocess.run(["gsettings", "get", "org.gnome.desktop.interface", "icon-theme"],
                                check=True, capture_output=True, text=True).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return None
    if len(output) >= 2 and output[0] == output[-1] and output[0] in "'\"":
        return output[1:-1]
    return output


def _set_kde_icon_theme(theme):
    if PLASMA_CHANGEICONS.is_file():
        _run([str(PLASMA_CHANGEICONS), theme], "Could not change the icon theme")
    else:
        _run(["kwriteconfig6", "--file", "kdeglobals", "--group", "Icons", "--key", "Theme", theme],
             "Could not change the icon theme")


def _restore_kde_icon_theme(theme):
    if theme:
        _set_kde_icon_theme(theme)
    elif shutil.which("kwriteconfig6"):
        _run(["kwriteconfig6", "--file", "kdeglobals", "--group", "Icons", "--key", "Theme", "--delete"],
             "Could not restore the KDE icon theme")


def _set_gnome_icon_theme(theme):
    _run(["gsettings", "set", "org.gnome.desktop.interface", "icon-theme", theme],
         "Could not change the GNOME icon theme")


def _forced_icon_theme():
    value = os.environ.get("QS_ICON_THEME", "").strip()
    if value:
        return value
    env = Path(__file__).resolve().parent.parent / "hypr" / "uwsm" / "env"
    try:
        lines = env.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return ""
    for line in lines:
        match = re.match(r"^(\s*)(?:export\s+)?QS_ICON_THEME=(.*)$", line)
        if not match:
            continue
        value = match.group(2).split("#", 1)[0].strip().strip("\"'")
        if not match.group(1) or not KDE_PLATFORM_PLUGIN.exists():
            return value or "breeze-dark"
    return ""


def _icon_roots():
    home = Path.home()
    roots = [Path(os.environ.get("XDG_DATA_HOME") or home / ".local/share") / "icons", home / ".icons"]
    for base in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        if base:
            roots.append(Path(base) / "icons")
    return roots


def _folder_has_files(folder):
    if not folder.is_dir():
        return False
    for _root, _dirs, files in os.walk(folder):
        if files:
            return True
    return False


def _theme_has_apps(root, sections):
    meta = sections.get("Icon Theme", {})
    candidates = []
    for key in ("Directories", "ScaledDirectories"):
        for entry in re.split(r"[,\s]+", meta.get(key, "")):
            if not entry:
                continue
            section = sections.get(entry, {})
            if section.get("Context", "").strip().lower() == "applications" \
                    or entry.rstrip("/").split("/")[-1] == "apps":
                candidates.append(root / entry)
    candidates.append(root / "scalable/apps")
    candidates.append(root / "48x48/apps")
    seen = set()
    for folder in candidates:
        key = str(folder.resolve()) if folder.exists() else str(folder)
        if key in seen:
            continue
        seen.add(key)
        if _folder_has_files(folder):
            return True
    return False


def _installed_icon_themes():
    rows = []
    seen = set()
    for root in _icon_roots():
        if not root.is_dir():
            continue
        try:
            entries = sorted(root.iterdir(), key=lambda path: path.name)
        except OSError:
            continue
        for entry in entries:
            if not entry.is_dir():
                continue
            theme_id = entry.name
            if theme_id in seen or theme_id == "hicolor":
                continue
            index = entry / "index.theme"
            if not index.is_file():
                continue
            sections = _read_ini(index)
            meta = sections.get("Icon Theme", {})
            if meta.get("Hidden", "").strip().lower() == "true":
                continue
            if not _theme_has_apps(entry, sections):
                continue
            seen.add(theme_id)
            rows.append({"id": theme_id, "name": meta.get("Name", "").strip() or theme_id})
    return sorted(rows, key=lambda row: (row["name"].casefold(), row["id"]))


def list_icon_themes():
    themes = _installed_icon_themes()
    forced = _forced_icon_theme()
    if forced:
        return {
            "themes": themes,
            "current": forced,
            "available": False,
            "reason": f"UlingDots sets QS_ICON_THEME to {forced} because the KDE Qt platform theme plugin is missing, so changing the icon theme has no effect in the shell.",
        }
    current = _kde_icon_theme()
    if not current and _has_gsettings():
        current = _gnome_icon_theme() or ""
    return {"themes": themes, "current": current, "available": True, "reason": ""}


def _apply_icon_theme(theme, previous):
    done = []
    try:
        _set_kde_icon_theme(theme)
        done.append("kde")
        if _has_gsettings():
            _set_gnome_icon_theme(theme)
            done.append("gnome")
    except (OSError, ValueError, subprocess.SubprocessError):
        if "gnome" in done and previous.get("gnome"):
            try:
                _set_gnome_icon_theme(previous["gnome"])
            except (OSError, ValueError, subprocess.SubprocessError):
                pass
        if "kde" in done or previous.get("kde") is not None:
            try:
                _restore_kde_icon_theme(previous.get("kde") or "")
            except (OSError, ValueError, subprocess.SubprocessError):
                pass
        raise


def set_icon_theme(theme_id):
    info = list_icon_themes()
    if not info["available"]:
        raise ValueError(info["reason"])
    if theme_id not in {row["id"] for row in info["themes"]}:
        raise ValueError("The selected icon theme is not installed.")
    previous = {"kde": _kde_icon_theme(), "gnome": _gnome_icon_theme() if _has_gsettings() else None}
    created = not ICON_ORIGINAL.exists()
    if created:
        _write_json(ICON_ORIGINAL, {"kdeTheme": previous["kde"], "gnomeTheme": previous["gnome"]})
    try:
        _apply_icon_theme(theme_id, previous)
    except (OSError, ValueError, subprocess.SubprocessError):
        if created:
            try:
                ICON_ORIGINAL.unlink()
            except OSError:
                pass
        raise
    return {"id": theme_id}


def restore_icon_theme():
    if not ICON_ORIGINAL.exists():
        return {"restored": False}
    try:
        document = json.loads(ICON_ORIGINAL.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise ValueError(f"Could not read the saved icon theme: {error}")
    if not isinstance(document, dict) or not isinstance(document.get("kdeTheme"), str):
        raise ValueError("The saved icon theme is invalid.")
    target = document["kdeTheme"]
    gnome_target = document.get("gnomeTheme")
    current = {"kde": _kde_icon_theme(), "gnome": _gnome_icon_theme() if _has_gsettings() else None}
    try:
        _restore_kde_icon_theme(target)
        if isinstance(gnome_target, str) and gnome_target and _has_gsettings():
            _set_gnome_icon_theme(gnome_target)
    except (OSError, ValueError, subprocess.SubprocessError):
        try:
            _restore_kde_icon_theme(current["kde"])
        except (OSError, ValueError, subprocess.SubprocessError):
            pass
        if current["gnome"] and _has_gsettings():
            try:
                _set_gnome_icon_theme(current["gnome"])
            except (OSError, ValueError, subprocess.SubprocessError):
                pass
        raise
    try:
        ICON_ORIGINAL.unlink()
    except FileNotFoundError:
        pass
    return {"restored": True}


def main(argv):
    if len(argv) == 2 and argv[1] == "list":
        print(json.dumps(list_apps(), separators=(",", ":")))
        return 0
    if len(argv) == 4 and argv[1] == "set":
        print(json.dumps(set_app(argv[2], argv[3]), separators=(",", ":")))
        return 0
    if len(argv) == 2 and argv[1] == "icon-themes":
        print(json.dumps(list_icon_themes(), separators=(",", ":")))
        return 0
    if len(argv) == 3 and argv[1] == "set-icon-theme":
        print(json.dumps(set_icon_theme(argv[2]), separators=(",", ":")))
        return 0
    if len(argv) == 2 and argv[1] == "restore-icon-theme":
        print(json.dumps(restore_icon_theme(), separators=(",", ":")))
        return 0
    print(json.dumps({"error": "Usage: settings-apps.py list | set ROLE DESKTOP_ID | icon-themes | set-icon-theme THEME_ID | restore-icon-theme"}, separators=(",", ":")))
    return 2


if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv))
    except (OSError, ValueError, subprocess.SubprocessError, ImportError) as error:
        print(json.dumps({"error": str(error)}, separators=(",", ":")))
        raise SystemExit(1)
