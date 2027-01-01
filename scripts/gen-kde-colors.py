#!/usr/bin/env python3
"""Generate the "UlingDots" KDE colour scheme and apply it.

Writes ~/.local/share/color-schemes/UlingDots.colors and runs plasma-apply-colorscheme,
which updates kdeglobals for every KDE/Qt app (Dolphin, Gwenview, Kate, file dialogs...).
Running apps pick it up live. Usage: scripts/gen-kde-colors.py [--tokens FILE|-] [--no-apply] [--stdout]
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
THEME = ROOT / "scripts" / "theme.py"
HEX = re.compile(r"^#[0-9a-fA-F]{6}$")
RGBA = re.compile(r"^rgba\(\s*[\d.]+\s*,\s*[\d.]+\s*,\s*[\d.]+\s*,\s*[\d.]+\s*\)$")

# Qt app greys sit above the title bar / islands (#0D0D0F) so windows read as separate from
# their hyprbars bar, and text is easier to read than on pure black. These are the four KDE
# greys of the default Dark theme; other dark schemes keep the same lift.
DARK_KDE_GREYS = {"well": "#141417", "surface": "#1B1B1F", "tile": "#26262B", "hover": "#303036"}


def theme_module():
    spec = importlib.util.spec_from_file_location("uling_theme", THEME)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def load_input(path: str | None) -> tuple[dict, object]:
    theme = theme_module()
    if path is None:
        return theme.resolve({}), theme
    try:
        raw = sys.stdin.read() if path == "-" else Path(path).read_text(encoding="utf-8")
        data = json.loads(raw)
    except (OSError, ValueError) as error:
        raise ValueError(f"cannot read tokens: {error}") from error
    if not isinstance(data, dict):
        raise ValueError("tokens must be a JSON object")
    return data, theme


def parse(value: str, theme: object) -> list[int]:
    if isinstance(value, str) and (HEX.match(value) or RGBA.match(value)):
        return [theme.byte(v) for v in theme.rgb(value)]
    raise ValueError(f"invalid colour: {value!r}")


def rgb(values: list[int] | str) -> str:
    return ",".join(str(int(v)) for v in values)


def kde_greys(color: dict, theme: object, light: bool) -> dict[str, list[int]]:
    if light:
        view = parse(color["tile"], theme)       # views: file lists, text areas (lighter than the window)
        window = parse(color["surface"], theme)  # window chrome: toolbars, sidebars, headers
        button = parse(color["hover"], theme)    # buttons, alternate rows
        hover = [theme.byte(v) for v in theme.mix(button, parse(color["text"], theme), 0.12)]
        return {"well": view, "surface": window, "tile": button, "hover": hover}
    base = theme.resolve({})["color"]
    offsets = {}
    for key, lifted in DARK_KDE_GREYS.items():
        reference, wanted = parse(base[key], theme), parse(lifted, theme)
        offsets[key] = [w - r for w, r in zip(wanted, reference)]
    return {key: [theme.byte(v + d) for v, d in zip(parse(color[key], theme), offsets[key])] for key in DARK_KDE_GREYS}


def scheme_text(tokens: dict, theme: object) -> str:
    color = tokens["color"]
    light = tokens["mode"] == "light"
    greys = kde_greys(color, theme, light)
    text, sec, muted = parse(color["text"], theme), parse(color["textSecondary"], theme), parse(color["textMuted"], theme)
    accent, on_accent = parse(color["accent"], theme), parse(color["onAccent"], theme)
    ok, warn, err = parse(color["success"], theme), parse(color["warning"], theme), parse(color["error"], theme)
    if light:
        active = link = parse(color["accentText"], theme)
        positive, neutral, negative = parse(color["successText"], theme), parse(color["warningText"], theme), parse(color["errorText"], theme)
        disabled = muted
    else:
        active = link = accent
        positive, neutral, negative = ok, warn, err
        disabled = [theme.byte(v + 56) for v in parse(color["well"], theme)]

    def group(bg: list[int], alt: list[int], fg: list[int] = text) -> dict[str, str]:
        return {
            "BackgroundNormal": rgb(bg), "BackgroundAlternate": rgb(alt),
            "ForegroundNormal": rgb(fg), "ForegroundInactive": rgb(sec),
            "ForegroundActive": rgb(active), "ForegroundLink": rgb(link),
            "ForegroundVisited": rgb(sec), "ForegroundNegative": rgb(negative),
            "ForegroundNeutral": rgb(neutral), "ForegroundPositive": rgb(positive),
            "DecorationFocus": rgb(accent), "DecorationHover": rgb(greys["hover"]),
        }

    selection = {**group(accent, accent, on_accent), "ForegroundInactive": rgb(on_accent)}
    if light:  # every foreground on the accent fill must read on that accent
        for key in ("ForegroundActive", "ForegroundLink", "ForegroundVisited",
                    "ForegroundNegative", "ForegroundNeutral", "ForegroundPositive"):
            selection[key] = rgb(on_accent)
    groups = {
        "Colors:Window": group(greys["surface"], greys["tile"]),
        "Colors:View": group(greys["well"], greys["surface"]),
        "Colors:Button": group(greys["tile"], greys["hover"]),
        "Colors:Selection": selection,
        "Colors:Tooltip": group(greys["tile"], greys["surface"]),
        "Colors:Complementary": group(greys["well"], greys["surface"]),
        "Colors:Header": group(greys["surface"], greys["tile"]),
        "Colors:Header][Inactive": group(greys["surface"], greys["tile"]),
    }
    lines = [
        "[General]", "ColorScheme=UlingDots", "Name=UlingDots",
        "shadeSortColumn=false", "",
        "[KDE]", "contrast=4", "",
        "[ColorEffects:Disabled]", f"Color={rgb(disabled)}", "ColorAmount=0", "ColorEffect=0",
        "ContrastAmount=0.55", "ContrastEffect=1", "IntensityAmount=0.1", "IntensityEffect=2", "",
        "[ColorEffects:Inactive]", "ChangeSelectionColor=false", "Enable=false", "",
    ]
    for name, keys in groups.items():
        lines.append(f"[{name}]")
        lines += [f"{k}={v}" for k, v in keys.items()]
        lines.append("")
    lines += [
        "[WM]", f"activeBackground={rgb(greys['surface'])}", f"activeForeground={rgb(text)}",
        f"inactiveBackground={rgb(greys['surface'])}", f"inactiveForeground={rgb(muted)}",
        f"activeBlend={rgb(greys['surface'])}", f"inactiveBlend={rgb(greys['surface'])}", "",
    ]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tokens", metavar="FILE|-",
                        help="resolved tokens as JSON ('-' reads stdin); default: the built-in theme")
    parser.add_argument("--no-apply", action="store_true")
    parser.add_argument("--stdout", action="store_true", help="print the colour scheme only; write nothing, apply nothing")
    args = parser.parse_args(argv)
    try:
        tokens, theme = load_input(args.tokens)
        text = scheme_text(tokens, theme)
    except (ValueError, KeyError, TypeError) as error:
        print(f"gen-kde-colors: {error}", file=sys.stderr)
        return 2
    if args.stdout:
        sys.stdout.write(text)
        return 0
    out = Path.home() / ".local/share/color-schemes/UlingDots.colors"
    out.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".UlingDots.", dir=out.parent)
    try:
        with os.fdopen(fd, "w") as stream:
            stream.write(text)
        os.chmod(name, 0o644)
        os.replace(name, out)
    finally:
        if os.path.exists(name):
            os.unlink(name)
    print(f"wrote {out}")
    if not args.no_apply and shutil.which("plasma-apply-colorscheme"):
        # plasma-apply-colorscheme skips a scheme that is already set, so bounce through Breeze
        # to make it copy the regenerated colours into kdeglobals.
        bounce = "BreezeLight" if tokens["mode"] == "light" else "BreezeDark"
        subprocess.run(["plasma-apply-colorscheme", bounce], check=True, capture_output=True)
        subprocess.run(["plasma-apply-colorscheme", "UlingDots"], check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
