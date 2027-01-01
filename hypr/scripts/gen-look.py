#!/usr/bin/env python3
"""Generate hypr/look.lua from shell/tokens.json for UlingDots (Hyprland 0.57+)."""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
THEME_PATH = ROOT_DIR / "scripts" / "theme.py"
OUT_PATH = ROOT_DIR / "hypr" / "look.lua"

WINDOW_DEFAULTS = {"titleBars": True, "barHeight": 30, "titleAlign": "center", "buttonSide": "right",
                   "buttonStyle": "dots", "rounding": 12, "border": 1, "accentBorder": False, "gaps": "standard"}
GLYPH_BUTTON_SIZE = 18  # fits the lowest bar (24 px) and leaves an 11 px glyph (hyprbars: 0.62 * size)
DIM_NAMESPACE = ("^uling-dots-(launcher|runner|switcher|dock-menu|"
                 "popup-(ai-usage|calendar|clock|clipboard|dock-preview|media|menu|sysmonitor|tray|weather)|"
                 "popover|notif|control|overlay).*$")


def theme_module():
    spec = importlib.util.spec_from_file_location("uling_theme", THEME_PATH)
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


def window_options(data: dict) -> dict:
    """desktop-settings.py has checked these."""
    return {**WINDOW_DEFAULTS, **data.get("windows", {})}


def dim_of(data: dict) -> bool:
    dim = data.get("dim", False)
    if type(dim) is not bool:
        raise ValueError("dim must be true or false")
    return dim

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


def lua_string(value: str) -> str:
    return '"' + ''.join(f"\\{b:03d}" if b < 32 or b >= 127 else '\\' + chr(b) if b in (34, 92) else chr(b)
                         for b in str(value).encode()) + '"'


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

    ui_font = lua_string(font["ui"]["family"])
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
            size                      = {int(tokens["blur"]["size"])},
            passes                    = {int(tokens["blur"]["passes"])},
            new_optimizations         = true,
            xray                      = false,
            ignore_opacity            = true,
            noise                     = 0.015,
            contrast                  = 0.88,
            brightness                = {format_float(float(tokens["blur"]["brightness"]))},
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
            font_family      = {ui_font},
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


def gaps_for(tokens: dict, preset: str) -> tuple[int, int, int, int]:
    """(inner, side, bottom, top). The top always clears the islands."""
    island, dock, popup = tokens["layout"]["island"], tokens["layout"]["dock"], tokens["layout"]["popup"]
    top = int(island["topGap"]) + int(island["height"]) + int(popup["gapBelowIsland"])
    if preset == "standard":
        return int(island["gap"]) // 2, int(island["sideGap"]), int(dock["bottomGap"]), top
    inner, outer = {"none": (0, 0), "tight": (2, 6), "spacious": (8, 20)}[preset]
    return inner, outer, outer, top


def generate_override_lua(tokens: dict, windows: dict, dim: bool) -> str:
    """Everything look.lua sets that depends on the resolved theme or the window choices."""
    color = tokens["color"]
    hairline = tokens["hairline"]
    elevation = tokens["elevation"]
    font = tokens["font"]
    accent = to_hypr_rgba(color["accent"])
    border_active = accent if windows["accentBorder"] else to_hypr_rgba(hairline["focus"])
    border_inactive = to_hypr_rgba(hairline["rest"])
    tile = to_hypr_rgba(color["tile"])
    text = to_hypr_rgba(color["text"])
    text_muted = to_hypr_rgba(color["textMuted"])
    shadow_active = to_hypr_rgba(elevation["popupShadow"]["color"])
    shadow_inactive = to_hypr_rgba(elevation["popupShadow"]["color"], alpha_override=0.625 * extract_alpha(elevation["popupShadow"]["color"]))
    dim_scrim = format_float(extract_alpha(elevation["modalScrim"]["color"]))
    gaps_in, gaps_side, gaps_bottom, gaps_top = gaps_for(tokens, windows["gaps"])
    rounding = int(windows["rounding"])
    ui_font = lua_string(font["ui"]["family"])
    ui_caption_size = int(font["ui"]["sizes"]["caption"])
    blur = tokens["blur"]
    source = f"""-- Theme override generated by hypr/scripts/gen-look.py --override-only
hl.config({{
    general = {{
        border_size = {int(windows["border"])},
        gaps_in     = {gaps_in},
        gaps_out    = {{ top = {gaps_top}, right = {gaps_side}, bottom = {gaps_bottom}, left = {gaps_side} }},
        col = {{
            active_border   = "{border_active}",
            inactive_border = "{border_inactive}",
        }},
    }},

    decoration = {{
        rounding   = {rounding},
        dim_special = {dim_scrim},
        dim_around  = {dim_scrim},
        shadow = {{
            range          = {int(elevation["popupShadow"]["blur"])},
            color          = "{shadow_active}",
            color_inactive = "{shadow_inactive}",
            offset         = {{ 0, {int(elevation["popupShadow"]["y"])} }},
        }},
        blur = {{
            size       = {int(blur["size"])},
            passes     = {int(blur["passes"])},
            brightness = {format_float(float(blur["brightness"]))},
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
            font_family         = {ui_font},
            font_size           = {ui_caption_size},
            rounding            = {rounding // 2},
            text_color          = "{text}",
            text_color_inactive = "{text_muted}",
            col = {{
                active          = "{accent}",
                inactive        = "{tile}",
                locked_active   = "{accent}",
                locked_inactive = "{tile}",
            }},
        }},
    }},
}})
"""
    if dim:
        source += f"""
hl.layer_rule({{
    name       = "uling-dots-popups-dim",
    match      = {{ namespace = "{DIM_NAMESPACE}" }},
    dim_around = true,
}})
"""
    return source


def hypr_color(value: str, opaque: bool = False) -> str:
    r, g, b, a = parse_color(value)
    if opaque:
        a = 1.0
    if a >= 1.0:
        return f"rgb({r:02x}{g:02x}{b:02x})"
    return f"rgba({r:02x}{g:02x}{b:02x}{max(0, min(255, round(a * 255))):02x})"


def accent_collides(tokens: dict, theme: object) -> bool:
    preset = tokens.get("accentPreset")
    if not isinstance(preset, dict):
        return False
    if preset.get("warnCollide") or preset.get("errCollide"):
        return True
    if preset.get("name") == "Custom":
        hue = theme.hue_of(preset)
        warning = theme.hue_of({"accent": tokens["color"]["warning"]})
        error = theme.hue_of({"accent": tokens["color"]["error"]})
        return min(theme.hue_distance(hue, warning), theme.hue_distance(hue, error)) <= 20
    return False


def readable_ink(value: str, theme: object) -> str:
    return "#FFFFFF" if theme.contrast(theme.rgb(value), [255, 255, 255]) >= 4.5 else "#000000"


def generate_bars_lua(tokens: dict, windows: dict, theme: object) -> str:
    """The hypr-theme.lua table read by hypr/bars.lua; literals only."""
    color = tokens["color"]
    style = windows["buttonStyle"]
    max_colour = color["text"] if accent_collides(tokens, theme) else color["accent"]
    if style == "mono":
        colours, icons, sizes, fgs = [color["textMuted"]] * 3, ["", "", ""], [12, 12, 12], [color["text"]] * 3
    elif style == "glyphs":
        colours = [color["error"], max_colour, color["warning"]]
        icons = ["×", "+", "−"]  # close, maximize, minimize (add order follows the aligned side)
        sizes = [GLYPH_BUTTON_SIZE] * 3
        fgs = [readable_ink(value, theme) for value in colours]
    else:
        colours = [color["error"], max_colour, color["warning"]]
        icons, sizes, fgs = ["", "", ""], [12, 12, 12], [color["text"]] * 3
    def lua(value: object) -> str:
        if isinstance(value, bool):
            return "true" if value else "false"
        if isinstance(value, (int, float)):
            return str(value)
        return json.dumps(value, ensure_ascii=False)
    buttons = ",\n".join(
        f'        {{ color = {lua(hypr_color(colour))}, fg = {lua(hypr_color(fg))}, icon = {lua(icon)}, size = {size} }}'
        for colour, fg, icon, size in zip(colours, fgs, icons, sizes))
    glass = ""
    if "glass" in tokens:
        lens = tokens["glass"]["lens"]
        lens_values = ",\n".join([f"            {key} = {lua(value)}" for key, value in lens.items() if key != "bar"]
                                 + ["            bar = { " + ", ".join(f"{key} = {lua(value)}" for key, value in lens["bar"].items()) + " }"]
                                 # What the glass keeps readable, and the colour it uses for that.
                                 + [f"            {key} = 0x{hypr_color(color[name], opaque=True)[4:-1]}ff"
                                    for key, name in (("text_color", "textMuted"), ("adaptive_color", "surface"))])
        glass = f"""    glass = {{
        mode = {lua(tokens["glass"]["mode"])},
        lens = {{
{lens_values}
        }},
    }},
"""
    return f"""return {{
    enabled = {lua(windows["titleBars"])},
    height = {int(windows["barHeight"])},
    titleAlign = {lua(windows["titleAlign"])},
    buttonSide = {lua(windows["buttonSide"])},
    buttonStyle = {lua(style)},
    font = {lua(tokens["font"]["ui"]["family"])},
    sizes = {{
        barText = 10,
        padding = 12,
        buttonPadding = 10,
    }},
    colors = {{
        bar = {lua(hypr_color(color["surface"], opaque=True))},
        title = {lua(hypr_color(color["textSecondary"]))},
        inactiveButton = {lua(hypr_color(color["textMuted"]))},
    }},
    buttons = {{
{buttons}
    }},
{glass}}}
"""


def lock_rgba(value: str, theme: object) -> str:
    r, g, b = (theme.byte(v) for v in theme.rgb(value))
    a = theme.alpha(value)
    return f"rgba({r}, {g}, {b}, {'1.0' if a == 1 else f'{a:g}'})"


def generate_lock_conf(tokens: dict, theme: object) -> str:
    """hyprlock variables. The lock stays dark with light text; only accent, fonts and numerals follow."""
    dark_tokens = theme.resolve({})
    dark = dark_tokens["color"]
    accent = tokens["color"]["accent"]
    if not isinstance(accent, str) or not HEX_RE.match(accent):
        raise ValueError(f"Accent colours must be #RRGGBB, got {accent!r}")
    if theme.contrast(theme.rgb(accent), [0, 0, 0]) < 4.5:
        accent = theme.readable(accent, [[0, 0, 0]], True)
    markup = lambda value: "##" + theme.to_hex(theme.rgb(value))[1:]
    return "\n".join([
        f"$accent = {lock_rgba(accent, theme)}",
        f"$error = {lock_rgba(dark['error'], theme)}",
        f"$warning = {lock_rgba(dark['warning'], theme)}",
        f"$text = {lock_rgba(dark['text'], theme)}",
        f"$textSecondary = {lock_rgba(dark['textSecondary'], theme)}",
        f"$textMuted = {lock_rgba(dark['textMuted'], theme)}",
        f"$hairline = {lock_rgba(dark_tokens['hairline']['focus'], theme)}",
        "$well = rgba(0, 0, 0, 1.0)",
        f"$textMutedMarkup = {markup(dark['textMuted'])}",
        f"$textSecondaryMarkup = {markup(dark['textSecondary'])}",
        f"$errorMarkup = {markup(dark['error'])}",
        f"$fontUi = {tokens['font']['ui']['family']}",
        f"$fontMono = {tokens['font']['mono']['family']}",
        f"$numeralFont = {tokens['font']['numeral']['family']}",
        "$wallpaperBrightness = 0.45",
    ]) + "\n"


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
    parser.add_argument("--tokens", metavar="FILE|-",
                        help="resolved tokens as JSON ('-' reads stdin); default: the built-in theme")
    parser.add_argument("-o", "--output", type=Path, help="write here instead of hypr/look.lua")
    parser.add_argument("--stdout", action="store_true", help="print instead of writing a file")
    parser.add_argument("--override-only", action="store_true",
                        help="emit the theme and window options to load after look.lua")
    parser.add_argument("--bars", action="store_true", help="emit hypr-theme.lua for hypr/bars.lua")
    parser.add_argument("--lock", action="store_true", help="emit hyprlock-theme.conf variables")
    args = parser.parse_args(argv)

    if args.bars and args.lock:
        raise ValueError("--bars and --lock cannot be combined")
    if (args.bars or args.lock) and args.override_only:
        raise ValueError("--override-only cannot be combined with --bars or --lock")
    tokens, theme = load_input(args.tokens)
    if args.override_only:
        lua_source = generate_override_lua(tokens, window_options(tokens), dim_of(tokens))
    elif args.bars:
        lua_source = generate_bars_lua(tokens, window_options(tokens), theme)
    elif args.lock:
        lua_source = generate_lock_conf(tokens, theme)
    else:
        lua_source = generate_lua(tokens)
    partial = args.override_only or args.bars or args.lock
    if args.stdout or partial and args.output is None:
        sys.stdout.write(lua_source)
        return
    out = args.output or OUT_PATH
    if out.resolve() == OUT_PATH.resolve() and partial:
        raise ValueError("only the full look can overwrite hypr/look.lua")
    write_atomically(out, lua_source)
    print(f"Wrote {out}")


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        print(f"gen-look: {error}", file=sys.stderr)
        sys.exit(2)
