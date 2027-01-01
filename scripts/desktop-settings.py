#!/usr/bin/env python3
"""Apply the shell's compositor and idle preferences; stdout is a small JSON reply."""

import base64
import contextlib
import fcntl
import importlib.util
import json
import os
from pathlib import Path
import re
import select
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import uuid

REPO = Path(__file__).resolve().parents[1]
ROOT = REPO / "hypr"
CONFIG = Path.home() / ".config/uling-dots"
OVERRIDES = CONFIG / "hypr-settings.lua"
THEME_FILE = CONFIG / "hypr-theme.lua"  # colours and geometry for hypr/bars.lua
OLD_ACCENT_FILE = CONFIG / "hypr-accent.lua"  # v0.1
LOCK_THEME = CONFIG / "hyprlock-theme.conf"
LOOK_STATE = CONFIG / ".look-state.json"
IDLE = CONFIG / "hypridle.conf"
PENDING = CONFIG / ".display-trial.json"
ORIGINAL_GNOME = CONFIG / ".accessibility-original.json"
SESSION_ENV = "ULING_DOTS_SESSION"
NEEDS_SESSION = "Needs the UlingDots Hyprland config."


def session_active():
    return os.environ.get(SESSION_ENV) == "1"


def install_dir():
    return Path.home() / ".local/share/uling-dots"


def saved_setting(*path, default=None):
    try:
        value = json.loads((CONFIG / "settings.json").read_text())
    except (OSError, ValueError):
        return default
    for key in path:
        if not isinstance(value, dict) or key not in value:
            return default
        value = value[key]
    return value


def run(args, timeout=12):
    return subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=timeout)


def checked(args, marker=None):
    result = run(args)
    if result.returncode or (marker and not any(line.strip().lower() == marker for line in result.stdout.splitlines())):
        raise RuntimeError(result.stdout.strip() or f"{args[0]} exited with code {result.returncode}")
    return result.stdout


def temporary(content, suffix, directory=CONFIG):
    fd, name = tempfile.mkstemp(prefix=".settings-", suffix=suffix, dir=directory)
    os.fchmod(fd, 0o600)
    with os.fdopen(fd, "wb") as stream:
        stream.write(content)
        stream.flush()
        os.fsync(stream.fileno())
    return Path(name)


def replace(path, content):
    if content is None:
        path.unlink(missing_ok=True)
        return
    tmp = temporary(content, path.suffix, path.parent)
    try:
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)


def snapshot(path):
    return path.read_bytes() if path.exists() else None


def snapshot_with_mode(path):
    if not path.exists():
        return None, None
    return path.read_bytes(), stat.S_IMODE(path.stat().st_mode)


def restore_with_mode(path, snap):
    content, mode = snap
    if snapshot_with_mode(path) == snap:
        return
    if content is None:
        path.unlink(missing_ok=True)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = temporary(content, path.suffix or ".tmp", path.parent)
    try:
        os.chmod(tmp, mode if mode is not None else 0o644)
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)


def lua_string(value):
    return '"' + ''.join(f"\\{b:03d}" if b < 32 or b >= 127 else '\\' + chr(b) if b in (34, 92) else chr(b)
                         for b in str(value).encode()) + '"'


def lua_value(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    return str(value)


INPUT_KEYS = {"repeatRate": "repeat_rate", "repeatDelay": "repeat_delay", "leftHanded": "left_handed",
              "mouseNaturalScroll": "natural_scroll", "mouseScrollFactor": "scroll_factor"}
TOUCHPAD_KEYS = {"touchpadNaturalScroll": "natural_scroll", "tapToClick": "tap_to_click",
                 "disableWhileTyping": "disable_while_typing", "touchpadScrollFactor": "scroll_factor"}
INPUT_LIMITS = {"repeatRate": (1, 100), "repeatDelay": (100, 2000),
                "mouseScrollFactor": (0.1, 3), "touchpadScrollFactor": (0.1, 3)}
KB_SWITCH = ("none", "grp:win_space_toggle", "grp:alt_shift_toggle", "grp:caps_toggle")
DEVICE_SUFFIXES = ("", "-1", "-2", "-3", "-4")


def number(value, low, high):
    return type(value) in (int, float) and low <= value <= high


def render_layouts(layouts):
    if not isinstance(layouts, list) or not 1 <= len(layouts) <= 4:
        raise ValueError("Choose between one and four keyboard layouts.")
    pairs = []
    for entry in layouts:
        layout, variant = entry.get("layout"), entry.get("variant", "")
        if not re.fullmatch(r"[a-z]{2,8}", str(layout)) or not re.fullmatch(r"[A-Za-z0-9_-]{0,32}", str(variant)):
            raise ValueError("Invalid keyboard layout")
        pairs.append((layout, variant))
    if len(set(pairs)) != len(pairs):
        raise ValueError("The same keyboard layout is listed twice.")
    return [f"kb_layout = {lua_string(','.join(p[0] for p in pairs))}",
            f"kb_variant = {lua_string(','.join(p[1] for p in pairs))}"]


def render_devices(devices):
    lines = []
    for base, values in devices.items():
        if not re.fullmatch(r"[A-Za-z0-9._:/+-]{1,96}", base) or not isinstance(values, dict):
            raise ValueError("Invalid pointer device")
        fields = []
        for key, value in values.items():
            if key == "sensitivity" and number(value, -1, 1):
                fields.append(f"sensitivity = {value}")
            elif key == "accelProfile" and value in ("flat", "adaptive"):
                fields.append(f"accel_profile = {lua_string(value)}")
            else:
                raise ValueError(f"Invalid pointer option: {key}")
        # The interface that is the pointer changes between sessions; a pointer key on a
        # keyboard interface does nothing, so set them all.
        lines += [f"hl.device({{ name = {lua_string(base + suffix)}, {', '.join(fields)} }})"
                  for suffix in DEVICE_SUFFIXES if fields]
    return lines


def render_input(values):
    fields, touchpad, lines = [], [], []
    for key, value in values.items():
        if key == "kbLayouts":
            fields += render_layouts(value)
        elif key == "kbSwitch" and value in KB_SWITCH:
            if value != "none":
                fields.append(f"kb_options = {lua_string(value)}")
        elif key == "devices" and isinstance(value, dict):
            lines += render_devices(value)
        elif key == "workspaceSwipe" and type(value) is bool:
            if not value:
                lines.append('hl.gesture({ fingers = 3, direction = "horizontal", action = "unset" })')
        elif key in INPUT_KEYS or key in TOUCHPAD_KEYS:
            if key in INPUT_LIMITS:
                valid = number(value, *INPUT_LIMITS[key]) and ("Scroll" in key or type(value) is int)
            else:
                valid = type(value) is bool
            if not valid:
                raise ValueError(f"Invalid input value: {key}")
            if key in INPUT_KEYS:
                fields.append(f"{INPUT_KEYS[key]} = {lua_value(value)}")
            else:
                touchpad.append(f"{TOUCHPAD_KEYS[key]} = {lua_value(value)}")
        else:
            raise ValueError(f"Invalid input option: {key}")
    if touchpad:
        fields.append("touchpad = { " + ", ".join(touchpad) + " }")
    if fields:
        lines.insert(0, "hl.config({ input = { " + ", ".join(fields) + " } })")
    return ("\n".join(lines) + "\n").encode() if lines else b""


def option_value(name):
    try:
        reply = json.loads(checked(["hyprctl", "-j", "getoption", name]))
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError):
        return None
    if not isinstance(reply, dict):
        return None
    for kind in ("int", "float", "bool", "str"):
        if kind in reply:
            value = reply[kind]
            return None if value == "[[EMPTY]]" else value
    return None


def gaps_out():
    try:
        reply = json.loads(checked(["hyprctl", "-j", "getoption", "general:gaps_out"]))
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError):
        return None
    css = reply.get("css", reply.get("custom")) if isinstance(reply, dict) else None
    if isinstance(css, str):
        try:
            parts = [int(part) for part in css.split()]
        except ValueError:
            parts = []
        if len(parts) == 1:
            top = right = bottom = left = parts[0]
        elif len(parts) == 2:
            top, right, bottom, left = parts[0], parts[1], parts[0], parts[1]
        elif len(parts) == 3:
            top, right, bottom, left = parts[0], parts[1], parts[2], parts[1]
        elif len(parts) >= 4:
            top, right, bottom, left = parts[:4]
        else:
            return None
        return {"top": top, "right": right, "bottom": bottom, "left": left}
    return None


def window_metrics():
    """Live gaps and title-bar height for the shell; bars are 0 when off or the plugin is absent."""
    gaps = gaps_out()
    if gaps is None:
        return None
    height = option_value("plugin:hyprbars:bar_height")
    enabled = option_value("plugin:hyprbars:enabled")
    bar_height = int(height) if enabled is True and isinstance(height, (int, float)) and height > 0 else 0
    return {"gapsOut": gaps, "barHeight": bar_height}


def input_defaults():
    """Effective values, for every option the user has not overridden."""
    options = {**{k: f"input:{v}" for k, v in INPUT_KEYS.items()},
               **{k: f"input:touchpad:{v}" for k, v in TOUCHPAD_KEYS.items()},
               "layout": "input:kb_layout", "variant": "input:kb_variant", "kbSwitch": "input:kb_options"}
    values = {}
    for key, option in options.items():
        reply = json.loads(checked(["hyprctl", "-j", "getoption", option]))
        value = next(reply[kind] for kind in ("int", "float", "bool", "str") if kind in reply)
        values[key] = "" if value == "[[EMPTY]]" else round(value, 3) if type(value) is float else value
    layouts, variants = values.pop("layout").split(","), values.pop("variant").split(",")
    values["kbLayouts"] = [{"layout": name.strip(), "variant": (variants[i] if i < len(variants) else "").strip()}
                           for i, name in enumerate(layouts)]
    values["kbSwitch"] = next((o for o in KB_SWITCH if o in values["kbSwitch"].split(",")), "none")
    values["workspaceSwipe"] = True
    # Per-device options cannot be queried, so read the static ones from the config itself.
    # local.lua runs against a stand-in `hl` that only listens for devices and does nothing else.
    script = ('local out = print; print, os.execute, io.popen = function() end, nil, nil '
              'local function none() return setmetatable({}, { __index = none, __call = none }) end '
              'hl = setmetatable({ device = function(d) '
              'out(string.format("%s\\t%s\\t%s", d.name, d.sensitivity or "", d.accel_profile or "")) end }, { __index = none }) '
              'pcall(dofile, arg[1])')
    values["devices"] = {}
    with tempfile.NamedTemporaryFile("w", suffix=".lua") as probe:
        probe.write(script)
        probe.flush()
        rows = checked(["lua", probe.name, str(CONFIG / "local.lua")]).splitlines()
    for name, sensitivity, profile in (row.split("\t") for row in rows):
        entry = values["devices"].setdefault(re.sub(r"-\d+$", "", name), {})
        if sensitivity:
            entry["sensitivity"] = float(sensitivity)
        if profile:
            entry["accelProfile"] = profile
    return values


def hypr_device_name(name):
    return "".join(
        "-" if character in " \n," else
        chr(ord(character) + 32) if "A" <= character <= "Z" else character
        for character in name
    )


def usb_interface_flags(device_path):
    """Read the USB interface and interface-0 boot protocols from sysfs."""
    interface = device_path.resolve()
    while interface != interface.parent and not (interface / "bInterfaceNumber").is_file():
        interface = interface.parent
    if not (interface / "bInterfaceNumber").is_file():
        return {"interface": "", "usbInterface0Keyboard": False, "usbBootMouse": False}

    def read_interface(number, field):
        for sibling in interface.parent.iterdir():
            try:
                if (sibling / "bInterfaceNumber").read_text().strip() == number:
                    return (sibling / field).read_text().strip()
            except OSError:
                continue
        return ""

    number = ""
    subclass, protocol = "", ""
    try:
        number = (interface / "bInterfaceNumber").read_text().strip()
        subclass = (interface / "bInterfaceSubClass").read_text().strip()
        protocol = (interface / "bInterfaceProtocol").read_text().strip()
    except OSError:
        pass
    return {
        "interface": number,
        "usbInterface0Keyboard": read_interface("00", "bInterfaceSubClass") == "01"
                                 and read_interface("00", "bInterfaceProtocol") == "01",
        "usbBootMouse": subclass == "01" and protocol == "02",
    }


def pointer_label(name):
    label = re.sub(r"^[0-9a-z]+:[0-9a-z]+-[0-9a-z]+:[0-9a-z]+-", "", name)
    label = label.replace("-", " ").replace("/", " ").replace("_", " ")
    words = label.split()
    if len(words) > 1 and words[0].casefold() == words[1].casefold():
        del words[1]
    return " ".join(
        "2.4 GHz" if word.casefold() == "2.4g" else word[:1].upper() + word[1:]
        for word in words
    )


def clean_pointer_label(name):
    label = re.sub(
        r"^([A-Za-z]+)(?=[0-9A-Fa-f]{4}:\d{2}\s+[0-9A-Fa-f]{4}:[0-9A-Fa-f]{4}\b)"
        r"[0-9A-Fa-f]{4}:\d{2}\s+[0-9A-Fa-f]{4}:[0-9A-Fa-f]{4}\s*",
        r"\1 ",
        name,
    )
    words = label.split()
    if len(words) > 1 and words[0].casefold() == words[1].casefold():
        del words[1]
    return " ".join("2.4 GHz" if word.casefold() == "2.4g" else word for word in words)


def classify_pointers(devices, adjusted=()):
    interfaces = {}
    for device in devices:
        name = device.get("name")
        if not isinstance(name, str) or not name or name.startswith("ydotoold-virtual"):
            continue
        if re.search(r"-consumer-control(?:-\d+)?$", name):
            continue
        full_name = hypr_device_name(name)
        base = device.get("baseName", full_name)
        if device.get("touchpad"):
            kind = "touchpad"
            if device.get("bus") == "i8042" and any(
                    other.get("touchpad") and other.get("bus") in ("i2c", "usb")
                    for other in devices):
                kind = "other"
        elif device.get("mouse") or device.get("pointingstick"):
            kind = "mouse"
            if not device.get("pointingstick") and device.get("bus") == "i2c" and device.get("group") and any(
                    other.get("touchpad") and other.get("group") == device.get("group")
                    for other in devices):
                kind = "other"
            elif (not device.get("pointingstick") and device.get("bus") == "usb"
                  and device.get("interface") != "00" and device.get("usbInterface0Keyboard")
                  and not device.get("usbBootMouse")):
                kind = "other"
        else:
            kind = "mouse"
        if base in adjusted and kind == "other":
            kind = "touchpad" if device.get("touchpad") else "mouse"
        interfaces.setdefault(base, []).append((device.get("label") or pointer_label(base), kind))
    return [
        {"name": name, "label": max(values, key=lambda value: len(value[0]))[0],
         "kind": max((value[1] for value in values),
                     key=lambda value: {"other": 0, "mouse": 1, "touchpad": 2}.get(value, 0))}
        for name, values in sorted(interfaces.items())
    ]


def pointer_devices():
    """Read Hyprland pointer names and their input udev properties as plain data."""
    if not session_active():
        raise RuntimeError(NEEDS_SESSION)
    hypr = json.loads(checked(["hyprctl", "-j", "devices"]))
    events = {}
    for path in Path("/sys/class/input").glob("event*/device/name"):
        try:
            kernel_name = hypr_device_name(path.read_text().strip())
            event = path.parent.parent.name
            major, minor = (Path("/sys/class/input") / event / "dev").read_text().strip().split(":")
            udev_path = Path("/run/udev/data") / f"c{int(major)}:{int(minor)}"
            properties = {}
            for line in udev_path.read_text().splitlines():
                if line.startswith("E:") and "=" in line:
                    key, value = line[2:].lstrip().split("=", 1)
                    properties[key] = value
            usb = usb_interface_flags(path.parent)
            raw_name = path.read_text().strip()
            events.setdefault(kernel_name, []).append({
                "label": clean_pointer_label(raw_name),
                "touchpad": properties.get("ID_INPUT_TOUCHPAD") == "1",
                "mouse": properties.get("ID_INPUT_MOUSE") == "1",
                "pointingstick": properties.get("ID_INPUT_POINTINGSTICK") == "1",
                "bus": properties.get("ID_BUS", ""),
                "group": properties.get("LIBINPUT_DEVICE_GROUP", ""),
                **usb,
            })
        except (OSError, ValueError):
            continue
    devices = []
    kernel_names = set(events)
    for mouse in hypr.get("mice", []):
        if not isinstance(mouse, dict) or not isinstance(mouse.get("name"), str):
            continue
        name = mouse["name"]
        full_name = hypr_device_name(name)
        suffix = re.search(r"-\d+$", full_name)
        candidate = full_name[:-len(suffix.group(0))] if suffix else full_name
        kernel_name = full_name if full_name in kernel_names else candidate if candidate in kernel_names else None
        base = candidate if suffix and candidate == kernel_name else full_name
        matched = events.get(kernel_name, [{}]) if kernel_name else [{}]
        pointer_records = [entry for entry in matched
                           if entry.get("mouse") or entry.get("touchpad") or entry.get("pointingstick")]
        devices.extend({"name": name, "baseName": base, **entry} for entry in pointer_records or [{}])
    return devices


def pointer_results():
    data = pointer_devices()
    adjusted = saved_setting("input", "devices", default={})
    return {"pointers": classify_pointers(data, adjusted if isinstance(adjusted, dict) else {})}


def is_physical(name):
    return name != "FALLBACK" and not name.startswith("HEADLESS-")


def connected_outputs():
    """Physical outputs with a cable attached, including the ones that are turned off."""
    monitors = json.loads(checked(["hyprctl", "monitors", "all", "-j"]))
    return sorted(m["name"] for m in monitors if is_physical(m["name"]))


def check_displays(monitors, primary, connected):
    """Refuse a layout that leaves no usable screen."""
    active = [name for name in connected
              if not monitors.get(name, {}).get("disabled") and not monitors.get(name, {}).get("mirror")]
    if len(connected) == 1:  # monitors.lua keeps the only screen on, whatever is saved for it
        active = connected
    if not active:
        raise ValueError("At least one connected screen must stay on and not mirror another.")
    for name in connected:
        target = monitors.get(name, {}).get("mirror")
        if target and name not in active and not monitors[name].get("disabled") and target not in active:
            raise ValueError(f"{name} cannot mirror {target}.")
    if primary in connected and primary not in active:
        raise ValueError("The primary screen must be on and not mirror another.")


def render_monitors(monitors):
    lines, off = [], []
    for name, monitor in monitors.items():
        if not re.fullmatch(r"[A-Za-z0-9._-]+", name):
            raise ValueError("Invalid monitor output name")
        # monitors.lua has only the wildcard rule, so every output carries its full layout.
        rule = {"mode": '"preferred"', "position": '"auto-right"', "scale": "1",
                "reserved_area": "{ top = 42, right = 0, bottom = 0, left = 0 }"}
        for key, value in monitor.items():
            if key == "scale" and type(value) in (int, float) and value in (1, 1.25, 1.5, 2):
                rule["scale"] = str(value)
            elif key == "vrr" and type(value) is bool:
                rule["vrr"] = str(int(value))
            elif key == "mode" and re.fullmatch(r"\d{3,5}x\d{3,5}@\d{2,3}(\.\d{1,3})?", str(value)):
                rule["mode"] = lua_string(value)
            elif key == "position" and re.fullmatch(r"-?\d{1,5}x-?\d{1,5}", str(value)):
                rule["position"] = lua_string(value)
            elif key == "transform" and type(value) is int and 0 <= value <= 3:
                rule["transform"] = str(value)
            elif key == "mirror" and value != name and re.fullmatch(r"[A-Za-z0-9._-]+", str(value)):
                rule["mirror"] = lua_string(value)
            elif key == "disabled" and type(value) is bool:
                off += [name] if value else []
            else:
                raise ValueError(f"Invalid monitor option: {key}")
        fields = ", ".join(f"{key} = {value}" for key, value in rule.items())
        lines.append(f"hl.monitor({{ output = {lua_string(name)}, {fields} }})")
    if off:  # never a plain rule: monitors.lua keeps the last screen on
        lines.append('require("monitors").keep_off({ ' + ", ".join(map(lua_string, off)) + " })")
    return ("\n".join(lines) + "\n").encode() if lines else b""


# --- shortcuts -------------------------------------------------------------------------------

KEY_FORMAT = re.compile(r"[A-Za-z0-9_:+ -]{1,120}")
MODIFIER_KEYS = {"super": ("Super_L", "Super_R"), "ctrl": ("Control_L", "Control_R"),
                 "alt": ("Alt_L", "Alt_R"), "shift": ("Shift_L", "Shift_R")}


def shortcut_module():
    spec = importlib.util.spec_from_file_location("settings_shortcuts", Path(__file__).with_name("settings-shortcuts.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def switcher_helper(prefix):
    """Self-contained copy of binds.lua's Alt+Tab machinery, watching the rebound modifier."""
    return f"""local _sw_watch
local _sw_ticks = 0
local _sw_mods = {{}}
local function _sw_released()
    _sw_ticks = _sw_ticks + 1
    for _, k in ipairs(_sw_mods) do
        if hl.is_key_down(k) then return end
    end
    if _sw_ticks < 3 then return end
    _sw_watch:set_enabled(false)
    hl.dispatch(hl.dsp.exec_cmd({lua_string(prefix + "switcher commit")}))
end
local function _sw_step(dir, mods)
    return function()
        _sw_ticks = 0
        _sw_mods = mods
        hl.dispatch(hl.dsp.exec_cmd({lua_string(prefix + "switcher ")} .. dir))
        if _sw_watch then
            _sw_watch:set_enabled(true)
        else
            _sw_watch = hl.timer(_sw_released, {{ timeout = 20, type = "repeat" }})
        end
    end
end
"""


def switcher_mods(canonical):
    mods = [m for m in canonical.split(" + ") if m in MODIFIER_KEYS]
    mods = [m for m in mods if m != "shift"] or mods or ["alt"]
    return "{ " + ", ".join(lua_string(k) for m in mods for k in MODIFIER_KEYS[m]) + " }"


def render_shortcuts(overrides, workspaces_enabled=True):
    if not isinstance(overrides, dict):
        raise ValueError("Invalid shortcut overrides")
    module = shortcut_module()
    binds = module.load_binds()
    by_default = {bind["canonical"]: bind for bind in binds}
    changes = {}
    for original, new in overrides.items():
        if not isinstance(original, str) or not isinstance(new, str):
            raise ValueError("Invalid shortcut override")
        bind = by_default.get(module.canonical_key(original))
        if bind is None:
            raise ValueError(f"Unknown shortcut: {original}")
        if bind["locked"]:
            raise ValueError(f"{bind['keys']} is locked and cannot be changed")
        new = new.strip()
        if new and (not KEY_FORMAT.fullmatch(new) or not module.canonical_key(new)):
            raise ValueError(f"Invalid key combination: {new}")
        if module.canonical_key(new) != bind["canonical"]:
            changes[bind["canonical"]] = new
    # Workspaces off: the group's default keys and its saved rebinds are asleep. Other actions
    # may take those keys; the saved rebinds stay in settings for when workspaces turn on.
    active = [bind for bind in binds if workspaces_enabled or bind.get("group") != "workspaces"]
    effective = {}
    for bind in active:
        keys = changes.get(bind["canonical"], bind["keys"])
        if not keys:
            continue
        canonical = module.canonical_key(keys)
        if canonical in effective:
            raise ValueError(f"{bind['description']} cannot use {keys}: already used by {effective[canonical]}")
        effective[canonical] = bind["description"]
    unbinds, binds_out, needs_switcher = [], [], False
    if not workspaces_enabled:
        unbinds += [f"hl.unbind({lua_string(bind['keys'])})" for bind in binds if bind.get("group") == "workspaces"]
    for bind in binds:
        if not workspaces_enabled and bind.get("group") == "workspaces":
            continue
        if bind["canonical"] not in changes:
            continue
        new = changes[bind["canonical"]]
        unbinds.append(f"hl.unbind({lua_string(bind['keys'])})")
        if not new:
            continue
        canonical = module.canonical_key(new)
        if bind["is_switcher"]:
            needs_switcher = True
            dispatcher = f"_sw_step({lua_string(bind['switcher_dir'])}, {switcher_mods(canonical)})"
        else:
            dispatcher = bind["dispatcher_lua"]
        opts = bind["opts_lua"]
        if opts and "mouse" in opts and "mouse:" not in new.lower():
            opts = None
        binds_out.append(f"hl.bind({lua_string(new)}, {dispatcher}" + (f", {opts})" if opts else ")"))
    if not unbinds:
        return b""
    lines = unbinds + ([switcher_helper(module.qs_prefix()).rstrip("\n")] if needs_switcher else []) + binds_out
    return ("\n".join(lines) + "\n").encode()


WORKSPACE_CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f]")
WORKSPACE_KEYS = {"app", "workspace", "follow"}
MAX_WORKSPACE_RULES = 64
SIMPLE_REGEX_CHAR = re.compile(r"[A-Za-z0-9_-]")


def regex_escape_class(app):
    if WORKSPACE_CONTROL.search(app):
        raise ValueError("App class cannot contain control characters")
    return "".join(ch if SIMPLE_REGEX_CHAR.fullmatch(ch) else "\\" + ch for ch in app)


def validate_workspaces(workspaces):
    if not isinstance(workspaces, dict) or set(workspaces) - {"enabled", "rules"}:
        raise ValueError("Invalid workspaces settings")
    enabled = workspaces.get("enabled", True)
    if type(enabled) is not bool:
        raise ValueError("Invalid workspaces switch")
    rules = workspaces.get("rules", [])
    if not isinstance(rules, list) or len(rules) > MAX_WORKSPACE_RULES:
        raise ValueError(f"At most {MAX_WORKSPACE_RULES} app rules are allowed")
    seen = set()
    for rule in rules:
        if not isinstance(rule, dict) or set(rule) != WORKSPACE_KEYS:
            raise ValueError("Invalid app rule")
        app, workspace, follow = rule["app"], rule["workspace"], rule["follow"]
        if not isinstance(app, str) or not 1 <= len(app) <= 128 or WORKSPACE_CONTROL.search(app):
            raise ValueError("App class must be 1-128 characters without control characters")
        if type(workspace) is not int or not 1 <= workspace <= 10:
            raise ValueError("Workspace must be between 1 and 10")
        if type(follow) is not bool:
            raise ValueError("Invalid app rule follow")
        if app in seen:
            raise ValueError(f"Duplicate app class: {app}")
        seen.add(app)
    return enabled, rules


def render_workspaces(workspaces):
    enabled, rules = validate_workspaces(workspaces)
    if not enabled:
        return (b'hl.gesture({ fingers = 3, direction = "horizontal", action = "unset" })\n'
                b'require("workspaces").configure({ enabled = false })\n')
    lines = []
    for index, rule in enumerate(rules, 1):
        match = "^" + regex_escape_class(rule["app"]) + "$"
        destination = str(rule["workspace"]) + ("" if rule["follow"] else " silent")
        lines += ["hl.window_rule({",
                  f'    name = "app-workspace-{index}",',
                  f"    match = {{ class = {lua_string(match)} }},",
                  f"    workspace = {lua_string(destination)},",
                  "})"]
    return ("\n".join(lines) + "\n").encode() if lines else b""


def shortcut_sections(data):
    if not isinstance(data, dict) or set(data) - {"overrides", "workspaces"}:
        raise ValueError("Invalid shortcut settings")
    workspaces = data.get("workspaces", {})
    enabled, _ = validate_workspaces(workspaces)
    return {"shortcuts": render_shortcuts(data.get("overrides", {}), enabled),
            "workspaces": render_workspaces(workspaces)}


# --- sectioned hypr-settings.lua -------------------------------------------------------------

SECTIONS = ("input", "monitors", "shortcuts", "workspaces", "appearance", "accessibility")
MARKER = b"-- uling-dots-section: "


def parse_sections(raw):
    sections = {name: b"" for name in SECTIONS}
    if not raw:
        return sections
    if MARKER.strip() in raw:
        current = None
        for line in raw.splitlines(keepends=True):
            if line.startswith(MARKER):
                name = line[len(MARKER):].strip().decode(errors="replace")
                current = name if name in sections else None
            elif current:
                sections[current] += line
    else:  # Phase 2 file without markers: display rules and input options only
        for line in raw.splitlines(keepends=True):
            if line.strip():
                sections["monitors" if line.startswith(b"hl.monitor(") else "input"] += line
    return {name: body.strip() for name, body in sections.items()}


def render_sections(sections):
    parts = [MARKER + name.encode() + b"\n" + sections[name].strip() + b"\n"
             for name in SECTIONS if sections.get(name, b"").strip()]
    return b"\n".join(parts) if parts else b"\n"


def reload_compositor():
    if not session_active():
        raise RuntimeError(NEEDS_SESSION)
    checked(["hyprctl", "reload"], "ok")


def resolve_pending_preview():
    if not session_active() or not PENDING.exists():
        return
    record = json.loads(PENDING.read_text())
    if time.time() < record["deadline"] and not record.get("reverting"):
        raise RuntimeError("Keep or revert the pending display changes first.")
    finish_preview(record["ticket"], False)


def apply_sections(updates, *, preview=None, files=None):
    """Verify, write and load. `preview` is a dict kept with a display trial, which reverts unless kept.
    `files` ({path: bytes or None}) are written with it, for modules that read them on reload."""
    if not session_active():
        raise RuntimeError(NEEDS_SESSION)
    resolve_pending_preview()
    previous = snapshot(OVERRIDES)
    files = files or {}
    previous_files = {path: snapshot_with_mode(path) for path in files}
    sections = parse_sections(previous)
    sections.update(updates)
    content = render_sections(sections)
    if preview is None and content == (previous or b"\n") and all(snapshot(path) == new for path, new in files.items()):
        return {"ticket": "", "deadline": 0}
    candidate = temporary(content, ".lua")
    base = lua_string(ROOT / "?.lua;")
    old_path = lua_string(OVERRIDES)
    wrapper = temporary((f"package.path = {base} .. package.path\n"
                         "local loadfile_contents = dofile\n"
                         f"dofile = function(path) if path ~= {old_path} then return loadfile_contents(path) end end\n"
                         'require("hyprland")\n'
                         f"loadfile_contents({lua_string(candidate)})\n").encode(), ".lua")
    ticket = uuid.uuid4().hex if preview is not None else ""
    deadline = 0
    try:
        checked(["Hyprland", "--verify-config", "-c", str(wrapper)], "config ok")
        if ticket:
            backup = None if previous is None else base64.b64encode(previous).decode()
            deadline = time.time() + 15
            replace(PENDING, json.dumps({**preview, "ticket": ticket, "backup": backup, "deadline": deadline}).encode())
            try:
                subprocess.Popen([sys.executable, str(install_dir() / "scripts" / "desktop-settings.py"),
                                  "watch", ticket], start_new_session=True,
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError:
                PENDING.unlink()
                raise
        try:
            for path, new in files.items():
                replace(path, new)
            os.replace(candidate, OVERRIDES)
            reload_compositor()
        except (OSError, RuntimeError, subprocess.TimeoutExpired):
            with contextlib.suppress(OSError, RuntimeError, subprocess.TimeoutExpired):
                for path, snap in previous_files.items():
                    restore_with_mode(path, snap)
                if ticket:
                    finish_preview(ticket, False)
                else:
                    replace(OVERRIDES, previous)
                    reload_compositor()
            raise
    finally:
        wrapper.unlink(missing_ok=True)
        candidate.unlink(missing_ok=True)
    return {"ticket": ticket, "deadline": deadline}


def apply_displays(data):
    monitors, primary = data["monitors"], data.get("primary", "")
    outputs = connected_outputs()
    check_displays(monitors, primary, outputs)
    return apply_sections({"monitors": render_monitors(monitors)},
                          preview={"monitors": monitors, "primary": primary, "outputs": outputs})


# --- accessibility ---------------------------------------------------------------------------

GNOME = "org.gnome.desktop.interface"
GNOME_KEYS = {"cursorSize": "cursor-size", "textScale": "text-scaling-factor", "reducedMotion": "enable-animations"}


def cursor_theme():
    return os.environ.get("XCURSOR_THEME") or "default"


def render_accessibility(values):
    lines = []
    for key, value in values.items():
        if key == "reducedMotion" and type(value) is bool:
            if value:
                lines.append("hl.config({ animations = { enabled = false } })")
        elif key == "cursorSize" and type(value) is int and value in (24, 32, 48):
            # uwsm/env also sets the size, so repeat it for the cursor and for D-Bus activated apps.
            lines += [f'hl.env("{name}", "{value}")' for name in ("XCURSOR_SIZE", "HYPRCURSOR_SIZE")]
            command = (f"hyprctl setcursor {cursor_theme()} {value}; "
                       "dbus-update-activation-environment --systemd XCURSOR_SIZE HYPRCURSOR_SIZE")
            lines.append('hl.on("hyprland.start", function() hl.exec_cmd(' + lua_string(command) + ') end)')
        elif not (key == "textScale" and type(value) in (int, float) and value in (1, 1.1, 1.25)):
            raise ValueError(f"Invalid accessibility option: {key}")
    return ("\n".join(lines) + "\n").encode() if lines else b""


def set_cursor(size):
    checked(["hyprctl", "setcursor", cursor_theme(), str(size)], "ok")
    # Removing hl.env from the config does not unset it for apps started later.
    checked(["hyprctl", "eval", "; ".join(f'hl.env("{name}", "{size}")' for name in ("XCURSOR_SIZE", "HYPRCURSOR_SIZE"))], "ok")
    checked(["systemctl", "--user", "set-environment", f"XCURSOR_SIZE={size}", f"HYPRCURSOR_SIZE={size}"])


def gnome_available():
    if not shutil.which("gsettings"):
        return False
    try:
        result = run(["gsettings", "list-schemas"])
    except (OSError, subprocess.SubprocessError):
        return False
    return result.returncode == 0 and GNOME in result.stdout.split()


def gnome_values():
    return {name: checked(["gsettings", "get", GNOME, name]).strip() for name in GNOME_KEYS.values()}


def restore_gnome(values, touch_cursor=True):
    for name, value in values.items():
        checked(["gsettings", "set", GNOME, name, value])
    if touch_cursor and "cursor-size" in values:
        set_cursor(int(values["cursor-size"]))


def apply_accessibility(values):
    lua = render_accessibility(values)
    session = session_active()
    if not session and "cursorSize" in values and values["cursorSize"] != saved_setting("accessibility", "cursorSize", default=24):
        raise RuntimeError(NEEDS_SESSION)
    if session:
        resolve_pending_preview()
    gnome = gnome_available()
    current = gnome_values() if gnome else {}
    first = gnome and not ORIGINAL_GNOME.exists()
    if first:  # what "Reset" goes back to
        replace(ORIGINAL_GNOME, json.dumps(current).encode())
    previous = snapshot(OVERRIDES)
    try:
        if session:
            apply_sections({"accessibility": lua})
        if gnome:
            for key, value in values.items():
                if key == "cursorSize" and not session:
                    continue
                setting = lua_value(not value) if key == "reducedMotion" else str(value)
                checked(["gsettings", "set", GNOME, GNOME_KEYS[key], setting])
        if session and "cursorSize" in values:
            set_cursor(values["cursorSize"])
    except (OSError, RuntimeError, subprocess.TimeoutExpired):
        if session:
            replace(OVERRIDES, previous)
        for undo in ([reload_compositor] if session else []) + ([lambda: restore_gnome(current, session)] if gnome else []):
            with contextlib.suppress(OSError, RuntimeError, subprocess.TimeoutExpired):
                undo()
        if first:
            ORIGINAL_GNOME.unlink(missing_ok=True)
        raise
    return {}


def reset_accessibility():
    if ORIGINAL_GNOME.exists():
        values = json.loads(ORIGINAL_GNOME.read_text())
        if gnome_available():
            restore_gnome(values, session_active())
        ORIGINAL_GNOME.unlink()


# --- look: colours, windows, fonts -----------------------------------------------------------


def theme_module():
    spec = importlib.util.spec_from_file_location("uling_theme", Path(__file__).with_name("theme.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.CONFIG = CONFIG
    return module


def generated(script, *args, tokens, timeout=60):
    """Output of one of our generators, which read the resolved tokens as JSON on stdin."""
    result = subprocess.run([sys.executable, str(script), "--tokens", "-", *args], input=json.dumps(tokens).encode(),
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    if result.returncode:
        raise RuntimeError(result.stderr.decode(errors="replace").strip() or f"{script.name} failed")
    return result.stdout


def active_kde_scheme():
    kdeglobals = Path.home() / ".config/kdeglobals"
    if not kdeglobals.is_file():
        return ""
    in_general = False
    for line in kdeglobals.read_text(errors="replace").splitlines():
        stripped = line.strip()
        if stripped.startswith("["):
            in_general = stripped == "[General]"
        elif in_general and stripped.startswith("ColorScheme="):
            return stripped.split("=", 1)[1].strip()
    return ""


def apply_kde_scheme(name, mode="dark"):
    if not name or not shutil.which("plasma-apply-colorscheme"):
        return
    # A scheme that is already set is skipped, so go through Breeze to load its new colours.
    for step in (["BreezeLight" if mode == "light" else "BreezeDark"] if name == "UlingDots" else []) + [name]:
        checked(["plasma-apply-colorscheme", step])


def kde_colors_path():
    return Path.home() / ".local/share/color-schemes/UlingDots.colors"


def mpv_paths():
    config = Path.home() / ".config/mpv"
    return config / "script-opts/modernz.conf", config / "mpv.conf", config / "scripts/potmenu/theme.lua"


def look_state():
    """What a look change has touched outside the shell: `applied` (KDE and mpv) and `original` (gsettings)."""
    try:
        state = json.loads(LOOK_STATE.read_text())
    except (OSError, ValueError):
        state = {}
    return {"applied": state.get("applied") is True or OLD_ACCENT_FILE.exists(),
            "original": state["original"] if isinstance(state.get("original"), dict) else {}}


class Look:
    """The outputs of one set of choices, compared with those of an untouched install."""

    def __init__(self, data):
        theme = theme_module()
        catalogue = theme.load_tokens()
        look = data.get("appearance", {}) if isinstance(data, dict) else None
        if not isinstance(look, dict):
            raise ValueError("Invalid look settings")
        look = dict(look)
        if look.get("typography") in theme.LEGACY_TYPOGRAPHY:
            look["typography"] = theme.LEGACY_TYPOGRAPHY[look["typography"]]
        accents = look.get("accents", {})
        for choice, table in (("scheme", "schemes"), ("surface", "surfaces"), ("typography", "typography")):
            if choice in look and look[choice] not in catalogue[table]:
                raise ValueError(f"Unknown {choice}")
        if look.get("style", "dots") not in ("dots", "segmented", "level"):
            raise ValueError("Unknown style")
        if "dim" in look and type(look["dim"]) is not bool:
            raise ValueError("Invalid dim")
        if not isinstance(accents, dict) or any(
                scheme not in catalogue["schemes"] or theme.find_accent(catalogue["schemes"][scheme], choice) is None
                for scheme, choice in accents.items()):
            raise ValueError("Unknown accent colour")
        if "accent" in look and (not isinstance(look["accent"], str)
                                 or theme.find_accent(catalogue["schemes"]["dark"], look["accent"]) is None):
            raise ValueError("Unknown accent colour")
        self.windows = window_options(data.get("windows", {}))
        self.appearance = look
        tint = data.get("tint")
        if tint is not None and tint != "":
            if not isinstance(tint, str) or not re.fullmatch(r"#[0-9a-fA-F]{6}", tint):
                raise ValueError("Invalid wallpaper tint")
        self.tint = tint or None
        document = {"appearance": look, "accessibility": {"contrast": data.get("contrast") is True}}
        self.tokens = theme.resolve(document, catalogue, tint=self.tint)
        self.default_tokens = theme.resolve({}, catalogue)
        self.themed = self.tokens != self.default_tokens
        self.default = not self.themed and self.windows == window_options({}) and look.get("style", "dots") == "dots" \
            and look.get("dim") is not True

    def generator_input(self):
        return {**self.tokens, "windows": self.windows, "style": self.appearance.get("style", "dots"),
                "dim": self.appearance.get("dim") is True}


WINDOW_DEFAULTS = {"titleBars": True, "barHeight": 30, "titleAlign": "center", "buttonSide": "right", "buttonStyle": "dots",
                   "rounding": 12, "border": 1, "accentBorder": False, "gaps": "standard"}
WINDOW_CHOICES = {"titleAlign": ("left", "center"), "buttonSide": ("right", "left", "hidden"),
                  "buttonStyle": ("dots", "mono", "glyphs"), "gaps": ("none", "tight", "standard", "spacious"),
                  "barHeight": range(24, 39, 2), "rounding": range(0, 21, 2), "border": range(3)}


def window_options(values):
    if not isinstance(values, dict):
        raise ValueError("Invalid window options")
    for key, value in values.items():
        if key not in WINDOW_DEFAULTS or type(value) is not type(WINDOW_DEFAULTS[key]) \
                or key in WINDOW_CHOICES and value not in WINDOW_CHOICES[key]:
            raise ValueError(f"Invalid window option: {key}")
    return {**WINDOW_DEFAULTS, **values}


GEN_LOOK = ROOT / "scripts" / "gen-look.py"


def look_files(look):
    """Hyprland section and the generated files our own config reads; nothing for an untouched look."""
    if look.default:
        return b"", {THEME_FILE: None, LOCK_THEME: None, OLD_ACCENT_FILE: None}
    tokens = look.generator_input()
    return (generated(GEN_LOOK, "--override-only", "--stdout", tokens=tokens),
            {THEME_FILE: generated(GEN_LOOK, "--bars", "--stdout", tokens=tokens),
             LOCK_THEME: generated(GEN_LOOK, "--lock", "--stdout", tokens=tokens), OLD_ACCENT_FILE: None})


def set_color_scheme(value):
    checked(["gsettings", "set", GNOME, "color-scheme", value])


def apply_other_apps(look, state):
    """KDE and mpv colours, and light or dark for everything that asks the desktop."""
    if look.themed or state["applied"]:
        mpv_theme = REPO / "scripts" / "gen-mpv-theme.py"
        if mpv_theme.exists():
            generated(mpv_theme, "--skip-missing", tokens=look.tokens)
        if shutil.which("plasma-apply-colorscheme"):
            colors = generated(REPO / "scripts" / "gen-kde-colors.py", "--stdout", tokens=look.tokens)
            if snapshot(kde_colors_path()) != colors or active_kde_scheme() != "UlingDots":
                kde_colors_path().parent.mkdir(parents=True, exist_ok=True)
                restore_with_mode(kde_colors_path(), (colors, 0o644))
                apply_kde_scheme("UlingDots", look.tokens["mode"])
        state["applied"] = look.themed
    # Accent, style or font changes alone never touch this one.
    if (look.tokens["scheme"] != "dark" or "color-scheme" in state["original"]) and gnome_available():
        current = checked(["gsettings", "get", GNOME, "color-scheme"]).strip()
        state["original"].setdefault("color-scheme", current)
        wanted = f"'prefer-{look.tokens['mode']}'"
        if current != wanted:
            set_color_scheme(wanted)


def apply_appearance(data):
    look = Look(data)
    session = session_active()
    if session:
        resolve_pending_preview()
        section, files = look_files(look)
    state = look_state()
    paths = (OVERRIDES, THEME_FILE, LOCK_THEME, OLD_ACCENT_FILE, LOOK_STATE, kde_colors_path(), *mpv_paths())
    before = {path: snapshot_with_mode(path) for path in paths}
    scheme = active_kde_scheme()
    color_scheme = checked(["gsettings", "get", GNOME, "color-scheme"]).strip() if gnome_available() else ""
    try:
        if session:
            apply_sections({"appearance": section}, files=files)
        apply_other_apps(look, state)
        replace(LOOK_STATE, json.dumps(state).encode() if state["applied"] or state["original"] else None)
    except (OSError, RuntimeError, subprocess.SubprocessError):
        colors_changed = snapshot_with_mode(kde_colors_path()) != before[kde_colors_path()] or active_kde_scheme() != scheme
        reload = session and any(snapshot_with_mode(path) != before[path] for path in (OVERRIDES, THEME_FILE, OLD_ACCENT_FILE))
        for path, snap in before.items():
            with contextlib.suppress(OSError):
                restore_with_mode(path, snap)
        for undo in (reload_compositor if reload else None,
                     (lambda: apply_kde_scheme(scheme, look.default_tokens["mode"])) if colors_changed else None,
                     (lambda: set_color_scheme(color_scheme)) if color_scheme else None):
            with contextlib.suppress(OSError, RuntimeError, subprocess.SubprocessError):
                if undo:
                    undo()
        raise
    return {"windows": window_metrics()} if session else {}


def reset_other_apps():
    """Back to the colours of an untouched install, and to the earlier light or dark preference."""
    state = look_state()
    apply_other_apps(Look({}), {"applied": state["applied"], "original": {}})
    if "color-scheme" in state["original"] and gnome_available():
        set_color_scheme(state["original"]["color-scheme"])
    LOOK_STATE.unlink(missing_ok=True)


def finish_preview(ticket, keep):
    if not session_active():
        raise RuntimeError(NEEDS_SESSION)
    if not PENDING.exists():
        if keep:
            raise RuntimeError("The display trial has already expired.")
        return {}
    record = json.loads(PENDING.read_text())
    if ticket != record["ticket"]:
        raise RuntimeError("The display trial has already changed.")
    was_reverting = record.get("reverting", False)
    expired = time.time() >= record["deadline"]
    refused = None
    if keep and not expired and not was_reverting:
        try:
            outputs = connected_outputs()
            if outputs != record["outputs"]:
                raise ValueError("A screen was connected or disconnected, so the change was undone.")
            check_displays(record["monitors"], record["primary"], outputs)
        except (ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
            refused = error
    if not keep or expired or was_reverting or refused:
        if not was_reverting:
            record["reverting"] = True
            replace(PENDING, json.dumps(record).encode())
        backup = record["backup"]
        replace(OVERRIDES, base64.b64decode(backup) if backup is not None else None)
        reload_compositor()
    PENDING.unlink()
    if keep and (expired or was_reverting):
        raise RuntimeError("The display trial is no longer available to keep.")
    if refused:
        raise refused
    return {}


IDLE_ACTIONS = {
    "brightnessctl -s ": "dim", "loginctl lock-session": "lock",
    "hl.dsp.dpms({action = \"off\"})": "off", "systemctl suspend": "suspend",
}
IDLE_LISTENER = re.compile(r"(?ms)^listener\s*\{\s*\n.*?^\}")
IDLE_TIMEOUT = re.compile(r"(?m)^(\s*timeout\s*=\s*)(\d+)\b")


ON_BATTERY = "grep -q Discharging /sys/class/power_supply/BAT*/status"


def idle_config(data):
    """hypridle.conf with the user's minutes. Without a "Battery" value a timer is the same on both sources."""
    base = (ROOT / "hypridle.conf").read_text()
    defaults = {"suspendAc": 0}
    for key, minutes in data.items():
        if type(minutes) is not int or not 0 <= minutes <= 180:
            raise ValueError(f"Invalid idle timeout: {key}")

    def listener(match):
        block = match.group()
        action = re.search(r"(?m)^\s*on-timeout\s*=\s*(.*)$", block)
        timer = IDLE_TIMEOUT.search(block)
        if not timer or not action:
            return block
        key = next((key for marker, key in IDLE_ACTIONS.items() if marker in action[1]), None)
        if key is None:
            return block
        defaults[key] = int(timer[2]) // 60
        block = re.sub(r"(?m)^\s*condition_(cmd|retry)\s*=.*\n", "", block)

        def variant(minutes, condition=None):
            if not minutes:
                return []
            text = IDLE_TIMEOUT.sub(lambda m: m[1] + str(minutes * 60), block, count=1)
            if condition:  # checked again every minute while idle, so changing source still counts
                text = text[:-1] + f"    condition_cmd = {condition}\n    condition_retry = 60\n}}"
            return [text]

        plugged = data.get(key, defaults[key])
        if key == "suspend":
            parts = variant(plugged, ON_BATTERY) + variant(data.get("suspendAc", 0), "! " + ON_BATTERY)
        else:
            battery = data.get(key + "Battery", plugged)
            parts = (variant(plugged) if battery == plugged
                     else variant(plugged, "! " + ON_BATTERY) + variant(battery, ON_BATTERY))
        return "\n\n".join(parts)

    return IDLE_LISTENER.sub(listener, base).encode(), defaults


def idle_session():
    signature = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime or not re.fullmatch(r"[\w.-]+", signature):
        raise RuntimeError("Could not identify the current Hyprland session.")
    return signature, Path(runtime) / "uling-dots" / f"hypridle-{signature}.pid"


def idle_pidfd(pid, signature):
    proc = Path("/proc") / str(pid)
    try:
        fd = os.pidfd_open(pid)
    except ProcessLookupError:
        return None
    try:
        match = (proc.stat().st_uid == os.getuid() and (proc / "comm").read_text().strip() == "hypridle"
                 and f"HYPRLAND_INSTANCE_SIGNATURE={signature}".encode() in (proc / "environ").read_bytes().split(b"\0"))
        if match:
            return fd
    except (FileNotFoundError, ProcessLookupError, PermissionError):
        pass
    os.close(fd)
    return None


def read_idle_pid(path):
    try:
        return int(path.read_text())
    except (FileNotFoundError, ValueError):
        return 0


def uwsm_manages_session():
    try:
        return run(["uwsm", "check", "is-active", "compositor-only"]).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def restart_idle(path):
    signature, pid_path = idle_session()
    pid_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    pid = read_idle_pid(pid_path)
    fd = idle_pidfd(pid, signature) if pid > 0 else None
    if fd is not None:
        try:
            with contextlib.suppress(ProcessLookupError):
                signal.pidfd_send_signal(fd, signal.SIGTERM)
            if not select.select([fd], [], [], 2)[0]:
                raise RuntimeError("The previous hypridle process did not exit.")
        finally:
            os.close(fd)
    pid_path.unlink(missing_ok=True)
    guard = pid_path.parent / f"dimmed-{signature}"
    if guard.exists():  # the old daemon dimmed the screen and can no longer restore it
        guard.rmdir()
        run(["brightnessctl", "-r"])
        run(["qs", "-p", str(install_dir() / "shell/qs"), "ipc", "call", "idle", "undim"])
    helper = str(install_dir() / "scripts" / "desktop-settings.py")
    if uwsm_manages_session():
        process = subprocess.Popen(["uwsm", "app", "--", "env",
                                   f"HYPRLAND_INSTANCE_SIGNATURE={signature}",
                                   f"XDG_RUNTIME_DIR={pid_path.parent.parent}",
                                   sys.executable, helper, "idle-daemon", str(path)],
                                   start_new_session=True, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        env = {**os.environ, "HYPRLAND_INSTANCE_SIGNATURE": signature,
               "XDG_RUNTIME_DIR": str(pid_path.parent.parent)}
        process = subprocess.Popen([sys.executable, helper, "idle-daemon", str(path)], env=env,
                                   start_new_session=True, stdin=subprocess.DEVNULL,
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.monotonic() + 3
    while time.monotonic() < deadline:
        pid = read_idle_pid(pid_path)
        fd = idle_pidfd(pid, signature) if pid > 0 else None
        if fd is not None:
            try:
                if not select.select([fd], [], [], 0.2)[0]:
                    return
                break
            finally:
                os.close(fd)
        if process.poll() not in (None, 0):
            break
        time.sleep(0.05)
    raise RuntimeError("Could not start hypridle for this session.")


def apply_idle(data):
    content, _ = idle_config(data)
    previous = snapshot(IDLE)
    replace(IDLE, content)
    try:
        restart_idle(IDLE)
    except (RuntimeError, OSError, subprocess.TimeoutExpired):
        replace(IDLE, previous)
        with contextlib.suppress(RuntimeError, OSError, subprocess.TimeoutExpired):
            restart_idle(IDLE if previous is not None else ROOT / "hypridle.conf")
        raise
    return {}


@contextlib.contextmanager
def settings_lock():
    CONFIG.mkdir(parents=True, exist_ok=True, mode=0o700)
    with os.fdopen(os.open(CONFIG / ".desktop-settings.lock", os.O_RDWR | os.O_CREAT, 0o600), "r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def watch_display(ticket):
    if not session_active():
        raise RuntimeError(NEEDS_SESSION)
    while True:
        with settings_lock():
            if not PENDING.exists():
                return {}
            record = json.loads(PENDING.read_text())
            if record["ticket"] != ticket:
                return {}
            delay = min(1, record["deadline"] - time.time())
            replugged = False
            with contextlib.suppress(OSError, RuntimeError, ValueError, subprocess.TimeoutExpired):
                replugged = connected_outputs() != record["outputs"]
            if delay <= 0 or replugged or record.get("reverting"):
                try:
                    return finish_preview(ticket, False)
                except (OSError, RuntimeError, subprocess.TimeoutExpired):
                    # Leave the recovery record for the next session if this
                    # compositor has already shut down.
                    socket = (Path(os.environ.get("XDG_RUNTIME_DIR", "")) / "hypr"
                              / os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "") / ".socket.sock")
                    if not socket.exists():
                        raise
                    delay = 1
        time.sleep(delay)


def main(action, payload):
    if action == "idle-daemon":
        if not session_active():
            raise RuntimeError(NEEDS_SESSION)
        _, pid_path = idle_session()
        pid_path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        replace(pid_path, f"{os.getpid()}\n".encode())
        os.execvp("hypridle", ["hypridle", "-c", payload])
    if action == "watch":
        return watch_display(payload)
    if action == "pointers":
        return pointer_results()
    with settings_lock():
        if action in ("session", "displays", "input", "shortcuts", "keep", "revert", "idle") and not session_active():
            raise RuntimeError(NEEDS_SESSION)
        if action == "session":
            if PENDING.exists():
                # A shell that just started cannot keep a trial, whatever is left of its time.
                finish_preview(json.loads(PENDING.read_text())["ticket"], False)
            return {"idle": idle_config({})[1], "input": input_defaults(), "windows": window_metrics()}
        if action == "displays":
            return apply_displays(json.loads(payload))
        if action == "input":
            return apply_sections({"input": render_input(json.loads(payload))})
        if action == "shortcuts":
            return apply_sections(shortcut_sections(json.loads(payload)))
        if action == "accessibility":
            return apply_accessibility(json.loads(payload))
        if action == "appearance":
            return apply_appearance(json.loads(payload))
        if action in ("keep", "revert"):
            return finish_preview(payload, action == "keep")
        if action == "idle":
            return apply_idle(json.loads(payload))
        if action == "reset":
            session = session_active()
            if session:
                files = (OVERRIDES, THEME_FILE, LOCK_THEME, OLD_ACCENT_FILE)
                previous = {path: snapshot_with_mode(path) for path in files}
                state = look_state()  # before the v0.1 accent file, which counts as applied, is gone
                if any(snap[0] is not None for snap in previous.values()):
                    apply_sections({name: b"" for name in SECTIONS}, files=dict.fromkeys(files[1:]))
                try:
                    if IDLE.exists():
                        apply_idle({})
                except (RuntimeError, OSError, subprocess.TimeoutExpired):
                    for path, snap in previous.items():
                        restore_with_mode(path, snap)
                    reload_compositor()
                    raise
                if state["applied"]:
                    replace(LOOK_STATE, json.dumps(state).encode())
            reset_accessibility()
            with contextlib.suppress(OSError, RuntimeError, subprocess.SubprocessError):
                reset_other_apps()  # best effort: everything of ours is already back
            return {}
        raise ValueError("Unknown settings operation")


if __name__ == "__main__":
    try:
        print(json.dumps(main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "")))
    except (OSError, ValueError, RuntimeError, subprocess.TimeoutExpired) as error:
        print(json.dumps({"error": str(error)}))
        sys.exit(1)
