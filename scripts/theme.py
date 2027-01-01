#!/usr/bin/env python3
"""The theme in use, for everything outside the shell. Same rules as shell/qs/services/themeResolver.js.

theme.py dump [settings.json | -]   print the resolved tokens (default: the saved settings)
theme.py contrast                   print the text and control contrast table for every scheme and accent
"""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unicodedata

TOKENS = Path(__file__).resolve().parents[1] / "shell" / "tokens.json"
CONFIG = Path.home() / ".config/uling-dots"
HEX = re.compile(r"#[0-9a-fA-F]{6}")
THEME_ID = re.compile(r"[a-z0-9-]{1,40}")
CUSTOM_COLORS = ("accent", "surface", "tile", "text", "textSecondary")
NEUTRAL = -1
FONT_FAMILY = re.compile("[0-9A-Za-z\u00aa-\U0010ffff ._+&'()-]{1,80}\\Z")  # as in themeResolver.js
LEGACY_TYPOGRAPHY = {"swiss": "uling", "industrial": "uling", "editorial": "uling"}


def load_tokens():
    return json.loads(TOKENS.read_text(encoding="utf-8"))
def installed_font_families():
    try:
        result = subprocess.run(["fc-list", "--format=%{family}\\n"], capture_output=True, text=True,
                                timeout=5, check=True)
    except (OSError, subprocess.SubprocessError):
        return set()
    return {family.strip().lower() for row in result.stdout.splitlines() for family in row.split(",")
            if family.strip()}


def valid_font_family(value):
    return isinstance(value, str) and FONT_FAMILY.fullmatch(value) is not None




def merge(a, b):
    """Objects merge, everything else replaces. Neither input is changed."""
    out = dict(a)
    for key, value in b.items():
        out[key] = merge(out[key], value) if isinstance(value, dict) and isinstance(out.get(key), dict) else value
    return out


# --- colour maths ((r, g, b) in 0..255) -------------------------------------------------------


def rgb(value):
    if HEX.fullmatch(value):
        return [int(value[i:i + 2], 16) for i in (1, 3, 5)]
    match = re.match(r"rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)", value)
    return [float(match[i]) for i in (1, 2, 3)]


def alpha(value):
    match = re.fullmatch(r"rgba\(.*,\s*([\d.]+)\s*\)", value)
    return float(match[1]) if match else 1


def byte(value):
    return max(0, min(255, int(value + 0.5)))


def to_hex(color):
    return "#" + "".join(f"{byte(v):02X}" for v in color)


def rgba(color, a):
    return f"rgba({','.join(str(byte(v)) for v in color)},{a:.2f})"


def mix(a, b, t):
    """`t` of the way from a to b."""
    return [v + (w - v) * t for v, w in zip(a, b)]


def luminance(color):
    r, g, b = (v / 255 / 12.92 if v / 255 <= 0.04045 else ((v / 255 + 0.055) / 1.055) ** 2.4 for v in color)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    x, y = luminance(a), luminance(b)
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)


def to_hsl(color):
    r, g, b = (v / 255 for v in color)
    hi, lo = max(r, g, b), min(r, g, b)
    d, l = hi - lo, (hi + lo) / 2
    if d == 0:
        return [0, 0, l]
    s = d / (1 - abs(2 * l - 1))
    h = ((g - b) / d + 6) % 6 if hi == r else (b - r) / d + 2 if hi == g else (r - g) / d + 4
    return [h * 60, s, l]


def from_hsl(hsl):
    h, s, l = hsl
    a = s * min(l, 1 - l)
    out = []
    for n in (0, 8, 4):
        k = (n + h / 30) % 12
        out.append(255 * (l - a * max(-1, min(k - 3, 9 - k, 1))))
    return out


def on_accent_for(color):
    """White or black, whichever is readable on the colour; white when both are."""
    return "#FFFFFF" if contrast(color, [255, 255, 255]) >= 4.5 else "#000000"


def hover_of(accent, on_accent):
    """Darker under light text, lighter under dark text, so hovering never costs contrast."""
    color, light = rgb(accent), luminance(rgb(on_accent)) > 0.5
    return to_hex(mix(color, [0, 0, 0] if light and max(color) >= 64 else [255, 255, 255], 0.10))


def readable(value, backgrounds, dark):
    """The colour with only its lightness moved, just far enough for 4.5:1 on every background."""
    hsl = to_hsl(rgb(value))
    out = [byte(v) for v in rgb(value)]
    while any(contrast(out, bg) < 4.5 for bg in backgrounds) and (hsl[2] < 1 if dark else hsl[2] > 0):
        hsl[2] = max(0, min(1, hsl[2] + (0.005 if dark else -0.005)))
        out = [byte(v) for v in from_hsl(hsl)]
    return to_hex(out)


# --- choices ----------------------------------------------------------------------------------


def hue_of(accent):
    if "hue" in accent:
        return accent["hue"]
    h, s, _ = to_hsl(rgb(accent["accent"]))
    return NEUTRAL if s < 0.12 else h


def hue_distance(a, b):
    if NEUTRAL in (a, b):
        return 0 if a == b else 360
    d = abs(a - b) % 360
    return min(d, 360 - d)


def custom_accent(value):
    accent = value.upper()
    return {"id": accent, "name": "Custom", "accent": accent, "onAccent": on_accent_for(rgb(accent))}


def find_accent(scheme, choice):
    """The saved choice in a scheme's list, a custom colour, or None."""
    if isinstance(choice, str) and HEX.fullmatch(choice):
        return custom_accent(choice)
    return next((p for p in scheme["accents"] if p["id"] == choice), None)


def nearest_accent(scheme, accent):
    hue = hue_of(accent)
    return min(scheme["accents"], key=lambda p: hue_distance(hue_of(p), hue))


def pick_accent(tokens, scheme_id, accents):
    """The scheme's own choice, else the closest to the one chosen for Dark."""
    scheme, dark = tokens["schemes"][scheme_id], tokens["schemes"]["dark"]
    accents = accents if isinstance(accents, dict) else {}
    return (find_accent(scheme, accents.get(scheme_id))
            or nearest_accent(scheme, find_accent(dark, accents.get("dark")) or dark["accents"][0]))


def theme_error(tokens, theme):
    """A plain sentence for the first problem with a theme file, or None."""
    if not isinstance(theme, dict):
        return "Theme must be a JSON object."
    known = {"version", "name", "base", "colors"}
    extra = sorted(set(theme) - known, key=str)
    if extra:
        return f"Theme has unknown field: {extra[0]}."
    missing = sorted(known - set(theme), key=str)
    if missing:
        return f"Theme is missing field: {missing[0]}."
    if type(theme["version"]) is not int or theme["version"] != 1:
        return "Theme version must be 1."
    if not isinstance(theme["name"], str) or not 0 < len(theme["name"].strip()) or len(theme["name"]) > 40:
        return "Theme name must be 1-40 characters."
    if not isinstance(theme["base"], str) or theme["base"] not in tokens["schemes"]:
        return "Theme base must be a known scheme."
    if not isinstance(theme["colors"], dict):
        return "Theme colours must be an object."
    for key in sorted(theme["colors"], key=str):
        if key not in CUSTOM_COLORS:
            return f"Theme has unknown colour: {key}."
        if not isinstance(theme["colors"][key], str) or not HEX.fullmatch(theme["colors"][key]):
            return f"Theme colour {key} must be #RRGGBB."
    return None


def valid_theme(tokens, theme):
    return theme_error(tokens, theme) is None


def load_theme(tokens, theme_id):
    """A saved custom theme, or None when it is missing or not valid."""
    if not isinstance(theme_id, str) or not THEME_ID.fullmatch(theme_id):
        return None
    try:
        with open(CONFIG / "themes" / f"{theme_id}.json", "rb") as stream:
            raw = stream.read(65537)
        theme = json.loads(raw) if len(raw) <= 65536 else None
    except (OSError, ValueError):
        return None
    return theme if valid_theme(tokens, theme) else None


def custom_tokens(t, colors):
    """The five chosen colours and what follows from them."""
    color, settings = {}, {}
    out = {"color": color, "component": {"settings": settings}}
    surface = rgb(colors.get("surface", t["color"]["surface"]))
    text = rgb(colors.get("text", t["color"]["text"]))
    if "surface" in colors:
        color["surface"] = rgba(surface, alpha(t["color"]["surface"]))
        color["surfaceShell"] = rgba(surface, alpha(t["color"]["surfaceShell"]))
    if "surface" in colors or "text" in colors:
        settings["sectionFill"] = to_hex(mix(surface, text, 0.02))
    if "tile" in colors:
        color["tile"] = settings["sectionPanelFill"] = colors["tile"].upper()
    if "tile" in colors or "text" in colors:
        color["hover"] = to_hex(mix(rgb(colors.get("tile", t["color"]["tile"])), text, 0.08))
    if "text" in colors:
        color["text"] = colors["text"].upper()
        out["hairline"] = {k: rgba(text, alpha(t["hairline"][k])) for k in ("rest", "focus", "divider")}
        out["dots"] = {"unlit": rgba(text, alpha(t["dots"]["unlit"]))}
    if "textSecondary" in colors:
        secondary = rgb(colors["textSecondary"])
        color["textSecondary"] = colors["textSecondary"].upper()
        color["textMuted"] = to_hex(mix(secondary, surface, 0.3))
        color["strong"] = {"textSecondary": to_hex(mix(secondary, text, 0.4)), "textMuted": color["textSecondary"]}
    return out


def tinted(value, tint):
    """The colour with the hue and chroma of `tint`; its lightness stays."""
    h, s, _ = to_hsl(rgb(tint))
    if s < 0.05:
        return value
    color = from_hsl([h, min(s, 0.18), to_hsl(rgb(value))[2]])
    return to_hex(color) if value[0] == "#" else rgba(color, alpha(value))


def resolve(settings=None, tokens=None, theme=None, tint=None, installed_families=None):
    """Resolved tokens for a settings.json document. `theme` overrides the saved custom theme file."""
    tokens = tokens or load_tokens()
    settings = settings if isinstance(settings, dict) else {}
    group = lambda name: settings[name] if isinstance(settings.get(name), dict) else {}
    look = group("appearance")
    strong = group("accessibility").get("contrast") is True
    theme = theme if valid_theme(tokens, theme) else load_theme(tokens, look.get("theme"))
    known = lambda table, value, fallback: value if isinstance(value, str) and value in table else fallback
    scheme_id = theme["base"] if theme else known(tokens["schemes"], look.get("scheme"), "dark")
    surface = tokens["surfaces"][known(tokens["surfaces"], look.get("surface"), "default")]
    typography_id = look.get("typography")
    if isinstance(typography_id, str):
        typography_id = LEGACY_TYPOGRAPHY.get(typography_id, typography_id)
    typography = tokens["typography"][known(tokens["typography"], typography_id, "uling")]
    # The accent of v0.1 is the one for Dark until it has been moved.
    accents = look.get("accents") if isinstance(look.get("accents"), dict) else {}
    if "dark" not in accents and "accent" in look:
        accents = {**accents, "dark": look["accent"]}
    t = merge(tokens, tokens["schemes"][scheme_id]["tokens"])

    if "alpha" in surface:
        a = surface["alpha"][scheme_id]
        t = merge(t, {"color": {"surface": rgba(rgb(t["color"]["surface"]), a["surface"]),
                                "surfaceShell": rgba(rgb(t["color"]["surfaceShell"]), a["shell"])}})
    if "blur" in surface:
        t = merge(t, {"blur": {**surface["blur"],
                               "brightness": surface["blur"].get("brightness", {}).get(t["mode"], t["blur"]["brightness"])}})
    if "lens" in surface:
        t = merge(t, {"glass": {"mode": t["mode"], "lens": surface["lens"], "fill": surface["fill"][scheme_id]}})
    if surface.get("tint") and tint:
        t = merge(t, {"color": {k: tinted(t["color"][k], tint) for k in ("surface", "surfaceShell", "tile", "hover", "well")},
                      "component": {"settings": {k: tinted(t["component"]["settings"][k], tint)
                                                 for k in ("sectionFill", "sectionPanelFill")}}})
    t = merge(t, typography["tokens"])
    fonts = look.get("fonts") if isinstance(look.get("fonts"), dict) else {}
    families = installed_font_families() if installed_families is None and fonts else installed_families
    if families is not None:
        available = {str(family).lower() for family in families}
        overrides = {role: family for role in ("ui", "hero", "numeral", "mono")
                     if valid_font_family(family := fonts.get(role)) and family.lower() in available}
        if overrides:
            t = merge(t, {"font": {role: {"family": family} for role, family in overrides.items()}})
            if "hero" in overrides:
                t = merge(t, {"font": {"hero": {"title": t["font"]["ui"]["sizes"]["title"]}}})
    if theme:
        t = merge(t, custom_tokens(t, theme["colors"]))
    if surface.get("strongText") or strong:
        t = merge(t, {"color": {k: t["color"]["strong"][k] for k in ("textSecondary", "textMuted")}})
    if strong:
        t = merge(t, {"hairline": {"rest": t["hairline"]["focus"], "divider": t["hairline"]["rest"]}})

    accent = (custom_accent(theme["colors"]["accent"]) if theme and "accent" in theme["colors"]
              else pick_accent(tokens, scheme_id, accents))
    panels = t["component"]["settings"]
    backgrounds = [rgb(v) for v in (t["color"]["tile"], t["color"]["hover"], t["color"]["surface"],
                                    panels["sectionFill"], panels["sectionPanelFill"])]
    ink = lambda value: readable(value, backgrounds, t["mode"] == "dark")
    t = merge(t, {"scheme": scheme_id, "accentPreset": accent, "color": {
        "accent": accent["accent"], "onAccent": accent["onAccent"],
        "accentHover": hover_of(accent["accent"], accent["onAccent"]), "accentText": ink(accent["accent"]),
        "errorText": ink(t["color"]["error"]), "warningText": ink(t["color"]["warning"]),
        "successText": ink(t["color"]["success"])}})
    for catalogue in ("schemes", "surfaces", "typography"):
        del t[catalogue]
    return t


# --- saved theme files ------------------------------------------------------------------------


def themes_dir():
    return CONFIG / "themes"


def checked_id(theme_id):
    if not isinstance(theme_id, str) or not THEME_ID.fullmatch(theme_id):
        raise ValueError("Invalid theme id.")
    return theme_id


def theme_id_from_name(name):
    folded = unicodedata.normalize("NFKD", name.casefold()).encode("ascii", "ignore").decode("ascii")
    slug = re.sub(r"[^a-z0-9]+", "-", folded).strip("-")
    return slug[:40].rstrip("-") or "theme"


def next_theme_id(name):
    folder = themes_dir()
    base = theme_id_from_name(name)
    if not os.path.lexists(folder / f"{base}.json"):
        return base
    count = 2
    while True:
        suffix = f"-{count}"
        candidate = base[:40 - len(suffix)].rstrip("-") + suffix
        if not os.path.lexists(folder / f"{candidate}.json"):
            return candidate
        count += 1


def read_theme_bytes(stream):
    raw = stream.read(65537)
    if len(raw) > 65536:
        raise ValueError("Theme file is too large (limit 64 KB).")
    return raw


def read_theme_path(tokens, path):
    try:
        with open(path, "rb") as stream:
            raw = read_theme_bytes(stream)
    except OSError:
        raise ValueError("Could not read the theme file.")
    try:
        theme = json.loads(raw.decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        raise ValueError("Theme is not valid JSON.")
    error = theme_error(tokens, theme)
    if error:
        raise ValueError(error)
    theme["name"] = theme["name"].strip()
    return theme


def write_theme_file(theme_id, theme):
    folder = themes_dir()
    try:
        if not folder.is_dir():
            folder.mkdir(parents=True, mode=0o700)
    except OSError:
        raise ValueError("Could not create the themes folder.")
    fd, temporary = tempfile.mkstemp(prefix=".theme-", suffix=".tmp", dir=folder)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            fd = -1
            json.dump(theme, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, folder / f"{theme_id}.json")
        temporary = ""
    except OSError:
        raise ValueError("Could not save the theme.")
    finally:
        if fd != -1:
            os.close(fd)
        if temporary and os.path.lexists(temporary):
            os.unlink(temporary)


def write_export_file(path, text):
    parent = path.parent
    try:
        fd, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=parent)
    except OSError:
        raise ValueError("Could not write the export file.")
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            fd = -1
            stream.write(text)
        os.replace(temporary, path)
        temporary = ""
    except OSError:
        raise ValueError("Could not write the export file.")
    finally:
        if fd != -1:
            os.close(fd)
        if temporary and os.path.lexists(temporary):
            os.unlink(temporary)


def theme_entries(tokens):
    folder = themes_dir()
    entries, broken = [], []
    try:
        paths = list(folder.iterdir()) if folder.is_dir() else []
    except OSError:
        raise ValueError("Could not read the themes folder.")
    for path in paths:
        if path.suffix != ".json" or not THEME_ID.fullmatch(path.stem):
            continue
        try:
            theme = read_theme_path(tokens, path)
        except ValueError:
            broken.append(path.stem)
            continue
        entries.append({"id": path.stem, "name": theme["name"], "base": theme["base"], "colors": theme["colors"]})
    entries.sort(key=lambda entry: (entry["name"].casefold(), entry["id"]))
    broken.sort()
    return entries, broken


def theme_entry(theme_id, theme):
    return {"id": theme_id, "name": theme["name"], "base": theme["base"], "colors": theme["colors"]}


def command_list(args, tokens):
    if args:
        raise ValueError("Usage: theme.py list.")
    entries, broken = theme_entries(tokens)
    print(json.dumps({"themes": entries, "broken": broken}, ensure_ascii=False))


def command_save(args, tokens):
    theme_id = None
    rest = list(args)
    while rest:
        if rest[0] == "--id":
            if len(rest) != 2 or theme_id is not None:
                raise ValueError("Usage: theme.py save [--id <id>].")
            theme_id = checked_id(rest[1])
            rest = []
        else:
            raise ValueError("Usage: theme.py save [--id <id>].")
    raw = read_theme_bytes(sys.stdin.buffer)
    try:
        theme = json.loads(raw.decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        raise ValueError("Theme is not valid JSON.")
    error = theme_error(tokens, theme)
    if error:
        raise ValueError(error)
    theme["name"] = theme["name"].strip()
    theme_id = theme_id or next_theme_id(theme["name"])
    write_theme_file(theme_id, theme)
    print(json.dumps(theme_entry(theme_id, theme), ensure_ascii=False))


def command_delete(args, tokens):
    if len(args) != 1:
        raise ValueError("Usage: theme.py delete <id>.")
    theme_id = checked_id(args[0])
    path = themes_dir() / f"{theme_id}.json"
    if not os.path.lexists(path):
        raise ValueError("Theme not found.")
    try:
        os.unlink(path)
    except OSError:
        raise ValueError("Could not delete the theme.")
    print(json.dumps({"deleted": theme_id}, ensure_ascii=False))


def command_rename(args, tokens):
    if len(args) != 2:
        raise ValueError("Usage: theme.py rename <id> <name>.")
    theme_id = checked_id(args[0])
    name = args[1].strip()
    if not 0 < len(name) <= 40:
        raise ValueError("Theme name must be 1-40 characters.")
    theme = read_theme_path(tokens, themes_dir() / f"{theme_id}.json")
    theme["name"] = name
    error = theme_error(tokens, theme)
    if error:
        raise ValueError(error)
    write_theme_file(theme_id, theme)
    print(json.dumps(theme_entry(theme_id, theme), ensure_ascii=False))


def command_import(args, tokens):
    if len(args) != 1:
        raise ValueError("Usage: theme.py import <file or ->.")
    source = args[0]
    if source == "-":
        raw = read_theme_bytes(sys.stdin.buffer)
    else:
        try:
            with open(source, "rb") as stream:
                raw = read_theme_bytes(stream)
        except OSError:
            raise ValueError("Could not read the theme file.")
    try:
        theme = json.loads(raw.decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        raise ValueError("Theme is not valid JSON.")
    error = theme_error(tokens, theme)
    if error:
        raise ValueError(error)
    theme["name"] = theme["name"].strip()
    entries, _ = theme_entries(tokens)
    used = {entry["name"].casefold() for entry in entries}
    if theme["name"].casefold() in used:
        base = theme["name"]
        count = 2
        while True:
            suffix = f" {count}"
            candidate = base[:40 - len(suffix)].strip() + suffix
            if candidate.casefold() not in used:
                theme["name"] = candidate
                break
            count += 1
    theme_id = next_theme_id(theme["name"])
    write_theme_file(theme_id, theme)
    print(json.dumps(theme_entry(theme_id, theme), ensure_ascii=False))


def command_export(args, tokens):
    force = False
    rest = []
    for arg in args:
        if arg == "--force":
            force = True
        else:
            rest.append(arg)
    if len(rest) != 2:
        raise ValueError("Usage: theme.py export <id> <file or -> [--force].")
    theme_id = checked_id(rest[0])
    theme = read_theme_path(tokens, themes_dir() / f"{theme_id}.json")
    text = json.dumps(theme, ensure_ascii=False, indent=2) + "\n"
    if rest[1] == "-":
        sys.stdout.write(text)
        return
    destination = Path(rest[1])
    if os.path.lexists(destination) and not force:
        raise ValueError("File already exists; use --force to overwrite.")
    write_export_file(destination, text)
    print(json.dumps({"path": str(destination)}, ensure_ascii=False))


COMMANDS = {"list": command_list, "save": command_save, "delete": command_delete, "rename": command_rename,
            "import": command_import, "export": command_export}


def main(argv):
    if argv == ["contrast"]:
        tokens = load_tokens()
        backgrounds = ("tile", "hover", "surface", "sectionFill", "sectionPanelFill")
        inks = ("text", "textSecondary", "textMuted", "accentText", "errorText", "warningText", "successText")

        def colour(t, name):
            source = t["component"]["settings"] if name in ("sectionFill", "sectionPanelFill") else t["color"]
            return rgb(source[name])

        pairs = [(f"{ink} on {bg}", 4.5, lambda t, ink=ink, bg=bg: contrast(rgb(t["color"][ink]), colour(t, bg)))
                 for ink in inks for bg in backgrounds]
        pairs += [(f"onAccent on {bg}", 4.5, lambda t, bg=bg: contrast(rgb(t["color"]["onAccent"]), rgb(t["color"][bg])))
                  for bg in ("accent", "accentHover")]
        pairs += [(f"accent fill on {bg}", 3.0, lambda t, bg=bg: contrast(rgb(t["color"]["accent"]), colour(t, bg)))
                  for bg in ("tile", "surface", "sectionFill", "sectionPanelFill")]
        print("| Scheme | Pair | Lowest | Accent | Result |")
        print("| --- | --- | ---: | --- | --- |")
        for scheme_id, scheme in tokens["schemes"].items():
            table = [(pair, threshold, []) for pair, threshold, _ in pairs]
            for accent in scheme["accents"]:
                resolved = resolve({"appearance": {"scheme": scheme_id, "accents": {scheme_id: accent["id"]}}}, tokens)
                for entry, (_, _, measure) in zip(table, pairs):
                    entry[2].append((measure(resolved), accent["id"]))
            for pair, threshold, values in table:
                low, accent_id = min(values, key=lambda item: item[0])
                print(f"| {scheme['name']} | {pair} | {low:.2f}:1 | {accent_id} | {'OK' if low + 1e-9 >= threshold else 'LOW'} |")
        return
    if argv and argv[0] in COMMANDS:
        try:
            COMMANDS[argv[0]](argv[1:], load_tokens())
        except (ValueError, OSError) as error:
            message = str(error) if isinstance(error, ValueError) else "Could not access the themes folder."
            print(json.dumps({"error": message}, ensure_ascii=False))
            sys.exit(1)
        return
    if not argv or argv[0] != "dump" or len(argv) > 2:
        sys.exit(__doc__)
    source = argv[1] if len(argv) > 1 else CONFIG / "settings.json"
    try:
        settings = json.loads(sys.stdin.read() if source == "-" else Path(source).read_text())
    except OSError:
        settings = {}
    print(json.dumps(resolve(settings), indent=2, sort_keys=True, ensure_ascii=False))


if __name__ == "__main__":
    main(sys.argv[1:])
