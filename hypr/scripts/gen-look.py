#!/usr/bin/env python3
"""Generate hypr/look.lua from shell/tokens.json for UlingDots (Hyprland 0.57+)."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
TOKENS_PATH = ROOT_DIR / "shell" / "tokens.json"
OUT_PATH = ROOT_DIR / "hypr" / "look.lua"

HEX_RE = re.compile(r"^#([0-9a-fA-F]{6})$")
RGBA_RE = re.compile(
    r"^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)(?:\s*,\s*([\d.]+))?\s*\)$"
)


def parse_color(value: str) -> tuple[int, int, int, float]:
    """Parse #RRGGBB, rgb(r,g,b), or rgba(r,g,b,a) into (r, g, b, alpha)."""
    value = value.strip()
    m_hex = HEX_RE.match(value)
    if m_hex:
        h = m_hex.group(1)
        return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 1.0

    m_rgba = RGBA_RE.match(value)
    if m_rgba:
        r = max(0, min(255, round(float(m_rgba.group(1)))))
        g = max(0, min(255, round(float(m_rgba.group(2)))))
        b = max(0, min(255, round(float(m_rgba.group(3)))))
        a = 1.0 if m_rgba.group(4) is None else max(0.0, min(1.0, float(m_rgba.group(4))))
        return r, g, b, a

    raise ValueError(f"Unsupported color format: {value!r}")


def to_hypr_rgba(value: str, alpha_override: float | None = None) -> str:
    """Convert CSS hex/rgba color string to Hyprland 8-hex rgba(rrggbbaa)."""
    r, g, b, a = parse_color(value)
    if alpha_override is not None:
        a = max(0.0, min(1.0, alpha_override))
    a_byte = max(0, min(255, round(a * 255)))
    return f"rgba({r:02x}{g:02x}{b:02x}{a_byte:02x})"


def extract_alpha(value: str) -> float:
    """Extract normalized alpha [0.0..1.0] from a token color string."""
    return parse_color(value)[3]


def ms_to_speed(ms: int | float) -> str:
    """Convert milliseconds to Hyprland speed units (1 unit = 100 ms)."""
    units = ms / 100.0
    text = f"{units:.3f}".rstrip("0").rstrip(".")
    return text if "." in text else f"{text}.0"


def format_float(value: float) -> str:
    """Format a float cleanly without unnecessary trailing zeroes."""
    text = f"{value:.4f}".rstrip("0").rstrip(".")
    return text if "." in text else f"{text}.0"


def validate_motion(motion: dict) -> None:
    """Ensure overshoot is disabled and all cubic-bezier y control points stay in [0, 1]."""
    if motion.get("overshoot") is not False:
        raise ValueError("UlingDots tokens require motion.overshoot == false")

    for name, pts in motion["ease"].items():
        if len(pts) != 4:
            raise ValueError(f"Expected 4 control values for ease.{name}, got {pts!r}")
        for idx in (1, 3):
            if not (0.0 <= pts[idx] <= 1.0):
                raise ValueError(
                    f"Bezier ease.{name} y-point {pts[idx]} is outside [0, 1] (overshoot)"
                )


def generate_lua(tokens: dict) -> str:
    """Render look.lua contents from parsed tokens.json."""
    color = tokens["color"]
    hairline = tokens["hairline"]
    radius = tokens["radius"]
    elevation = tokens["elevation"]
    layout = tokens["layout"]
    motion = tokens["motion"]
    font = tokens["font"]

    validate_motion(motion)

    # Derived colors
    border_active = to_hypr_rgba(hairline["focus"])
    border_inactive = to_hypr_rgba(hairline["rest"])
    accent = to_hypr_rgba(color["accent"])
    tile = to_hypr_rgba(color["tile"])
    text = to_hypr_rgba(color["text"])
    text_muted = to_hypr_rgba(color["textMuted"])
    shadow_active = to_hypr_rgba(elevation["popupShadow"]["color"])
    shadow_inactive = to_hypr_rgba(elevation["popupShadow"]["color"], alpha_override=0.25)

    # Derived geometry
    border_size = int(hairline["width"])
    island_gap = int(layout["island"]["gap"])
    gaps_in = island_gap // 2  # 4 px per window side -> 8 px total inner gap
    gaps_out_top = (
        int(layout["island"]["topGap"])
        + int(layout["island"]["height"])
        + int(layout["popup"]["gapBelowIsland"])
    )
    gaps_out_side = int(layout["island"]["sideGap"])
    gaps_out_bottom = int(layout["dock"]["bottomGap"])

    rounding = int(radius["tile"])
    shadow_range = int(elevation["popupShadow"]["blur"])
    shadow_offset_y = int(elevation["popupShadow"]["y"])
    dim_scrim = format_float(extract_alpha(elevation["modalScrim"]["color"]))

    # Derived motion speeds (1 unit = 100 ms)
    spd_instant = ms_to_speed(motion["instant"])
    spd_exit = ms_to_speed(motion["exit"])
    spd_quick = ms_to_speed(motion["quick"])
    spd_standard = ms_to_speed(motion["standard"])

    e_enter = motion["ease"]["enter"]
    e_exit = motion["ease"]["exit"]
    e_linear = motion["ease"]["linear"]

    ui_font = font["ui"]["family"]
    ui_caption_size = int(font["ui"]["sizes"]["caption"])

    return f"""-- GENERATED FILE — do not edit by hand.
-- Source: shell/tokens.json via hypr/scripts/gen-look.py
-- Regenerate: python3 hypr/scripts/gen-look.py

hl.config({{
    general = {{
        border_size            = {border_size},
        gaps_in                = {gaps_in},
        gaps_out               = {{ top = {gaps_out_top}, right = {gaps_out_side}, bottom = {gaps_out_bottom}, left = {gaps_out_side} }},
        resize_on_border       = true,
        extend_border_grab_area = 8,
        allow_tearing          = false,

        col = {{
            active_border   = "{border_active}",
            inactive_border = "{border_inactive}",
        }},
    }},

    decoration = {{
        rounding           = {rounding},
        rounding_power     = 2.0,
        active_opacity     = 1.0,
        inactive_opacity   = 1.0,
        fullscreen_opacity = 1.0,

        dim_inactive       = false,
        dim_modal          = true,
        dim_special        = {dim_scrim},
        dim_around         = {dim_scrim},

        shadow = {{
            enabled        = true,
            range          = {shadow_range},
            render_power   = 3,
            sharp          = false,
            color          = "{shadow_active}",
            color_inactive = "{shadow_inactive}",
            offset         = {{ 0, {shadow_offset_y} }},
            scale          = 1.0,
        }},

        glow = {{
            enabled = false,
        }},

        wobble = {{
            enabled = false,
        }},

        motion_blur = {{
            enabled = false,
        }},

        blur = {{
            enabled                   = true,
            size                      = 7,
            passes                    = 3,
            new_optimizations         = true,
            xray                      = false,
            ignore_opacity            = true,
            noise                     = 0.015,
            contrast                  = 0.88,
            brightness                = 0.85,
            vibrancy                  = 0.12,
            vibrancy_darkness         = 0.20,
            special                   = false,
            popups                    = true,
            popups_ignorealpha        = 0.5,
            input_methods             = true,
            input_methods_ignorealpha = 0.5,
        }},
    }},

    group = {{
        col = {{
            border_active          = "{border_active}",
            border_inactive        = "{border_inactive}",
            border_locked_active   = "{accent}",
            border_locked_inactive = "{border_inactive}",
        }},
        groupbar = {{
            font_family      = "{ui_font}",
            font_size        = {ui_caption_size},
            gradients        = false,
            height           = 18,
            indicator_height = 2,
            indicator_gap    = 2,
            rounding         = 6,
            text_color       = "{text}",
            text_color_inactive = "{text_muted}",
            col = {{
                active          = "{accent}",
                inactive        = "{tile}",
                locked_active   = "{accent}",
                locked_inactive = "{tile}",
            }},
        }},
    }},

    animations = {{
        enabled              = true,
        workspace_wraparound = false,
    }},
}})

-- Cubic-bezier motion curves from tokens.motion.ease (overshoot = false)
hl.curve("ulingEnter",  {{ type = "bezier", points = {{ {{{e_enter[0]}, {e_enter[1]}}}, {{{e_enter[2]}, {e_enter[3]}}} }} }})
hl.curve("ulingExit",   {{ type = "bezier", points = {{ {{{e_exit[0]}, {e_exit[1]}}}, {{{e_exit[2]}, {e_exit[3]}}} }} }})
hl.curve("ulingLinear", {{ type = "bezier", points = {{ {{{e_linear[0]}, {e_linear[1]}}}, {{{e_linear[2]}, {e_linear[3]}}} }} }})

-- Animations mapped from tokens.motion (1 speed unit = 100 ms; calm, zero overshoot)
hl.animation({{ leaf = "global",              enabled = true,  speed = {spd_standard}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "border",              enabled = true,  speed = {spd_instant}, bezier = "ulingLinear" }})
hl.animation({{ leaf = "borderangle",         enabled = false }})
hl.animation({{ leaf = "windows",             enabled = true,  speed = {spd_standard}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "windowsIn",           enabled = true,  speed = {spd_standard}, bezier = "ulingEnter",  style = "popin 96%" }})
hl.animation({{ leaf = "windowsOut",          enabled = true,  speed = {spd_exit}, bezier = "ulingExit",   style = "popin 96%" }})
hl.animation({{ leaf = "windowsMove",         enabled = true,  speed = {spd_standard}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "fade",                enabled = true,  speed = {spd_quick}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "fadeIn",              enabled = true,  speed = {spd_quick}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "fadeOut",             enabled = true,  speed = {spd_exit}, bezier = "ulingExit" }})
hl.animation({{ leaf = "fadeSwitch",          enabled = true,  speed = {spd_quick}, bezier = "ulingLinear" }})
hl.animation({{ leaf = "fadeShadow",          enabled = true,  speed = {spd_quick}, bezier = "ulingLinear" }})
hl.animation({{ leaf = "fadeDim",             enabled = true,  speed = {spd_quick}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "layers",              enabled = true,  speed = {spd_quick}, bezier = "ulingEnter",  style = "fade" }})
hl.animation({{ leaf = "layersIn",            enabled = true,  speed = {spd_quick}, bezier = "ulingEnter",  style = "fade" }})
hl.animation({{ leaf = "layersOut",           enabled = true,  speed = {spd_exit}, bezier = "ulingExit",   style = "fade" }})
hl.animation({{ leaf = "fadeLayersIn",        enabled = true,  speed = {spd_quick}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "fadeLayersOut",       enabled = true,  speed = {spd_exit}, bezier = "ulingExit" }})
hl.animation({{ leaf = "fadePopupsIn",        enabled = true,  speed = {spd_instant}, bezier = "ulingEnter" }})
hl.animation({{ leaf = "fadePopupsOut",       enabled = true,  speed = {spd_instant}, bezier = "ulingExit" }})
hl.animation({{ leaf = "workspaces",          enabled = true,  speed = {spd_standard}, bezier = "ulingEnter",  style = "fade" }})
hl.animation({{ leaf = "workspacesIn",        enabled = true,  speed = {spd_standard}, bezier = "ulingEnter",  style = "fade" }})
hl.animation({{ leaf = "workspacesOut",       enabled = true,  speed = {spd_exit}, bezier = "ulingExit",   style = "fade" }})
hl.animation({{ leaf = "specialWorkspace",    enabled = true,  speed = {spd_standard}, bezier = "ulingEnter",  style = "fade" }})
hl.animation({{ leaf = "specialWorkspaceIn",  enabled = true,  speed = {spd_standard}, bezier = "ulingEnter",  style = "fade" }})
hl.animation({{ leaf = "specialWorkspaceOut", enabled = true,  speed = {spd_exit}, bezier = "ulingExit",   style = "fade" }})
hl.animation({{ leaf = "zoomFactor",          enabled = true,  speed = {spd_standard}, bezier = "ulingEnter" }})

-- Layer rules for UlingDots Quickshell surfaces. ignore_alpha 0.2: low enough that the blur is
-- on from the first frames of the 140 ms layer fade (at 0.5 it snapped on halfway, a visible
-- stutter), high enough to skip the faint outer shadow halo.
hl.layer_rule({{
    name         = "uling-dots-islands-blur",
    match        = {{ namespace = "^uling-dots-islands$" }},
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "fade",
}})

hl.layer_rule({{
    name         = "uling-dots-dock-blur",
    match        = {{ namespace = "^uling-dots-dock$" }},
    blur         = true,
    blur_popups  = true,
    -- The dock slides/fades itself (QML); a layer fade would stack on it, and a high
    -- ignore_alpha would snap the blur off halfway through the fade.
    ignore_alpha = 0.2,
    animation    = "none",
}})

hl.layer_rule({{
    name         = "uling-dots-dock-menu-blur",
    match        = {{ namespace = "^uling-dots-dock-menu$" }},
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "fade",
}})

hl.layer_rule({{
    name         = "uling-dots-fullscreen-blur",
    match        = {{ namespace = "^uling-dots-(launcher|runner|switcher|popup-clipboard|widgets)$" }},
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "fade",
}})

hl.layer_rule({{
    name         = "uling-dots-popups-blur",
    match        = {{ namespace = "^uling-dots-(popup-(ai-usage|calendar|clock|dock-preview|media|menu|sysmonitor|tray|weather)|popover|osd|notif|toast|control|overlay).*$" }},
    blur         = true,
    blur_popups  = true,
    ignore_alpha = 0.2,
    animation    = "popin 94%",
}})
"""


def resolve_accent(tokens: dict, preset_id: str | None, accent: str | None, on_accent: str | None) -> None:
    """Apply an accent override to the in-memory tokens only (tokens.json is never written)."""
    color = tokens["color"]
    if preset_id:
        presets = {p["id"]: p for p in color.get("accentPresets", [])}
        if preset_id not in presets:
            raise ValueError(f"Unknown accent preset: {preset_id!r}")
        color["accent"] = presets[preset_id]["accent"]
        color["onAccent"] = presets[preset_id]["onAccent"]
    for key, value in (("accent", accent), ("onAccent", on_accent)):
        if value:
            if not HEX_RE.match(value):
                raise ValueError(f"Accent colours must be #RRGGBB, got {value!r}")
            color[key] = value


def generate_accent_override_lua(tokens: dict) -> str:
    """Only the accent-coloured options of look.lua, loadable after it (no curves/animations/rules)."""
    accent = to_hypr_rgba(tokens["color"]["accent"])
    return f"""-- Accent override generated by hypr/scripts/gen-look.py --override-only
hl.config({{
    group = {{
        col = {{
            border_locked_active = "{accent}",
        }},
        groupbar = {{
            col = {{
                active        = "{accent}",
                locked_active = "{accent}",
            }},
        }},
    }},
}})
"""


def write_atomically(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.write(text)
        os.chmod(name, 0o644)
        os.replace(name, path)
    finally:
        if os.path.exists(name):
            os.unlink(name)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--accent-preset", default=os.environ.get("ULING_DOTS_ACCENT_PRESET"))
    parser.add_argument("--accent", default=os.environ.get("ULING_DOTS_ACCENT"))
    parser.add_argument("--on-accent", default=os.environ.get("ULING_DOTS_ON_ACCENT"))
    parser.add_argument("-o", "--output", type=Path, help="write here instead of hypr/look.lua")
    parser.add_argument("--stdout", action="store_true", help="print instead of writing a file")
    parser.add_argument("--override-only", action="store_true",
                        help="emit only the accent-coloured options (to load after look.lua)")
    args = parser.parse_args(argv)

    tokens = json.loads(TOKENS_PATH.read_text(encoding="utf-8"))
    resolve_accent(tokens, args.accent_preset, args.accent, args.on_accent)
    lua_source = generate_accent_override_lua(tokens) if args.override_only else generate_lua(tokens)
    if args.override_only:
        if args.output and args.output.resolve() == OUT_PATH.resolve():
            raise ValueError("--override-only cannot overwrite hypr/look.lua")
        if args.stdout or args.output is None:
            sys.stdout.write(lua_source)
            return
    if args.stdout:
        sys.stdout.write(lua_source)
        return
    out = args.output or OUT_PATH
    write_atomically(out, lua_source)
    print(f"Wrote {out}")


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        print(f"gen-look: {error}", file=sys.stderr)
        sys.exit(2)
