#!/usr/bin/env python3
"""Generate the "UlingDots" KDE colour scheme from shell/tokens.json and apply it.

Writes ~/.local/share/color-schemes/UlingDots.colors and runs plasma-apply-colorscheme,
which updates kdeglobals for every KDE/Qt app (Dolphin, Gwenview, Kate, file dialogs...).
Running apps pick it up live. Usage: scripts/gen-kde-colors.py [--no-apply]
"""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOKENS = ROOT / "shell" / "tokens.json"
HEX = re.compile(r"^#[0-9a-fA-F]{6}$")


def apply_accent(color: dict, preset: str | None, accent: str | None, on_accent: str | None) -> None:
    """In-memory accent override; tokens.json is never written."""
    if preset:
        found = {p["id"]: p for p in color.get("accentPresets", [])}.get(preset)
        if not found:
            raise SystemExit(f"gen-kde-colors: unknown accent preset {preset!r}")
        color["accent"], color["onAccent"] = found["accent"], found["onAccent"]
    for key, value in (("accent", accent), ("onAccent", on_accent)):
        if value:
            if not HEX.match(value):
                raise SystemExit(f"gen-kde-colors: {value!r} is not #RRGGBB")
            color[key] = value


def rgb(hex_: str) -> str:
    h = hex_.lstrip("#")[:6]
    return ",".join(str(int(h[i:i + 2], 16)) for i in (0, 2, 4))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--no-apply", action="store_true")
    parser.add_argument("--accent-preset", default=os.environ.get("ULING_DOTS_ACCENT_PRESET"))
    parser.add_argument("--accent", default=os.environ.get("ULING_DOTS_ACCENT"))
    parser.add_argument("--on-accent", default=os.environ.get("ULING_DOTS_ON_ACCENT"))
    args = parser.parse_args(argv)
    out = Path.home() / ".local/share/color-schemes/UlingDots.colors"
    c = json.loads(TOKENS.read_text())["color"]
    apply_accent(c, args.accent_preset, args.accent, args.on_accent)
    # Qt app greys sit above the title bar / islands (#0D0D0F) so windows read as separate from
    # their hyprbars bar, and text is easier to read than on pure black.
    well = "#141417"     # views: file lists, text areas
    surface = "#1B1B1F"  # window chrome: toolbars, sidebars, headers
    tile, hover = "#26262B", "#303036"  # buttons, alternate rows
    text, sec, muted = c["text"], c["textSecondary"], c["textMuted"]
    accent, ok, warn, err = c["accent"], c["success"], c["warning"], c["error"]

    def group(bg: str, alt: str, fg: str = text) -> dict[str, str]:
        return {
            "BackgroundNormal": rgb(bg), "BackgroundAlternate": rgb(alt),
            "ForegroundNormal": rgb(fg), "ForegroundInactive": rgb(sec),
            "ForegroundActive": rgb(accent), "ForegroundLink": rgb(accent),
            "ForegroundVisited": rgb(sec), "ForegroundNegative": rgb(err),
            "ForegroundNeutral": rgb(warn), "ForegroundPositive": rgb(ok),
            "DecorationFocus": rgb(accent), "DecorationHover": rgb(hover),
        }

    groups = {
        "Colors:Window": group(surface, tile),
        "Colors:View": group(well, surface),
        "Colors:Button": group(tile, hover),
        "Colors:Selection": {**group(accent, accent, c["onAccent"]), "ForegroundInactive": rgb(c["onAccent"])},
        "Colors:Tooltip": group(tile, surface),
        "Colors:Complementary": group(well, surface),
        "Colors:Header": group(surface, tile),
        "Colors:Header][Inactive": group(surface, tile),
    }
    lines = [
        "[General]", "ColorScheme=UlingDots", "Name=UlingDots",
        "shadeSortColumn=false", "",
        "[KDE]", "contrast=4", "",
        "[ColorEffects:Disabled]", "Color=56,56,56", "ColorAmount=0", "ColorEffect=0",
        "ContrastAmount=0.55", "ContrastEffect=1", "IntensityAmount=0.1", "IntensityEffect=2", "",
        "[ColorEffects:Inactive]", "ChangeSelectionColor=false", "Enable=false", "",
    ]
    for name, keys in groups.items():
        lines.append(f"[{name}]")
        lines += [f"{k}={v}" for k, v in keys.items()]
        lines.append("")
    lines += [
        "[WM]", f"activeBackground={rgb(surface)}", f"activeForeground={rgb(text)}",
        f"inactiveBackground={rgb(surface)}", f"inactiveForeground={rgb(muted)}",
        f"activeBlend={rgb(surface)}", f"inactiveBlend={rgb(surface)}", "",
    ]
    out.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=".UlingDots.", dir=out.parent)
    try:
        with os.fdopen(fd, "w") as stream:
            stream.write("\n".join(lines))
        os.chmod(name, 0o644)
        os.replace(name, out)
    finally:
        if os.path.exists(name):
            os.unlink(name)
    print(f"wrote {out}")
    if not args.no_apply and shutil.which("plasma-apply-colorscheme"):
        # plasma-apply-colorscheme skips a scheme that is already set, so bounce through Breeze
        # to make it copy the regenerated colours into kdeglobals.
        subprocess.run(["plasma-apply-colorscheme", "BreezeDark"], check=True, capture_output=True)
        subprocess.run(["plasma-apply-colorscheme", "UlingDots"], check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
