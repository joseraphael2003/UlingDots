.pragma library

// Turns tokens.json and the user's choices into one token tree. scripts/theme.py does the same
// for everything outside the shell; `ipc call theme dump` and `theme.py dump` must match.

function isObject(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v);
}

// Objects merge, everything else replaces. Neither input is changed.
function merge(a, b) {
    const out = Object.assign({}, a);
    for (const k in b)
        out[k] = isObject(b[k]) && isObject(out[k]) ? merge(out[k], b[k]) : b[k];
    return out;
}

// ---- colour maths ([r, g, b] in 0..255) ---------------------------------------------------

function rgb(value) {
    if (/^#[0-9a-fA-F]{6}$/.test(value))
        return [1, 3, 5].map(i => parseInt(value.slice(i, i + 2), 16));
    const m = /^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)/.exec(value);
    return [Number(m[1]), Number(m[2]), Number(m[3])];
}

function alpha(value) {
    const m = /^rgba\(.*,\s*([\d.]+)\s*\)$/.exec(value);
    return m ? Number(m[1]) : 1;
}

function byte(v) {
    return Math.max(0, Math.min(255, Math.floor(v + 0.5)));
}

function hex(c) {
    return "#" + c.map(v => byte(v).toString(16).padStart(2, "0")).join("").toUpperCase();
}

function rgba(c, a) {
    return `rgba(${c.map(byte).join(",")},${a.toFixed(2)})`;
}

// `t` of the way from a to b.
function mix(a, b, t) {
    return a.map((v, i) => v + (b[i] - v) * t);
}

function luminance(c) {
    const l = c.map(v => v / 255 <= 0.04045 ? v / 255 / 12.92 : Math.pow((v / 255 + 0.055) / 1.055, 2.4));
    return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2];
}

function contrast(a, b) {
    const x = luminance(a), y = luminance(b);
    return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
}

function toHsl(c) {
    const [r, g, b] = c.map(v => v / 255);
    const hi = Math.max(r, g, b), lo = Math.min(r, g, b), d = hi - lo, l = (hi + lo) / 2;
    if (d === 0)
        return [0, 0, l];
    const s = d / (1 - Math.abs(2 * l - 1));
    const h = hi === r ? ((g - b) / d + 6) % 6 : hi === g ? (b - r) / d + 2 : (r - g) / d + 4;
    return [h * 60, s, l];
}

function fromHsl(hsl) {
    const [h, s, l] = hsl;
    const a = s * Math.min(l, 1 - l);
    return [0, 8, 4].map(n => {
        const k = (n + h / 30) % 12;
        return 255 * (l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)));
    });
}

// White or black, whichever is readable on the colour; white when both are.
function onAccentFor(c) {
    return contrast(c, [255, 255, 255]) >= 4.5 ? "#FFFFFF" : "#000000";
}

// Under light text the fill darkens, under dark text it lightens, so hovering never costs
// contrast. A near-black fill has nothing left to darken and lightens a little instead.
function hoverOf(accent, onAccent) {
    const c = rgb(accent), light = luminance(rgb(onAccent)) > 0.5;
    return hex(light && Math.max(...c) >= 64 ? mix(c, [0, 0, 0], 0.10) : mix(c, [255, 255, 255], 0.10));
}

// The colour with only its lightness moved, just far enough for 4.5:1 on every background.
function readable(value, backgrounds, dark) {
    const hsl = toHsl(rgb(value));
    let out = rgb(value).map(byte);
    while (backgrounds.some(bg => contrast(out, bg) < 4.5) && (dark ? hsl[2] < 1 : hsl[2] > 0)) {
        hsl[2] = Math.max(0, Math.min(1, hsl[2] + (dark ? 0.005 : -0.005)));
        out = fromHsl(hsl).map(byte);
    }
    return hex(out);
}

// ---- choices ------------------------------------------------------------------------------

const HEX = /^#[0-9a-fA-F]{6}$/;
const NEUTRAL = -1;

function hueOf(accent) {
    if (typeof accent.hue === "number")
        return accent.hue;
    const [h, s] = toHsl(rgb(accent.accent));
    return s < 0.12 ? NEUTRAL : h;
}

function hueDistance(a, b) {
    if (a === NEUTRAL || b === NEUTRAL)
        return a === b ? 0 : 360;
    const d = Math.abs(a - b) % 360;
    return Math.min(d, 360 - d);
}

function customAccent(value) {
    const accent = value.toUpperCase();
    return { id: accent, name: "Custom", accent, onAccent: onAccentFor(rgb(accent)) };
}

// The saved choice in a scheme's list, a custom colour, or null.
function findAccent(scheme, choice) {
    if (typeof choice === "string" && HEX.test(choice))
        return customAccent(choice);
    return scheme.accents.find(p => p.id === choice) ?? null;
}

function nearestAccent(scheme, accent) {
    const hue = hueOf(accent);
    return scheme.accents.reduce((best, p) =>
        hueDistance(hueOf(p), hue) < hueDistance(hueOf(best), hue) ? p : best);
}

// The accent in use: the scheme's own choice, else the closest to the one chosen for Dark.
function pickAccent(tokens, schemeId, accents) {
    const scheme = tokens.schemes[schemeId];
    return findAccent(scheme, accents?.[schemeId])
        ?? nearestAccent(scheme, findAccent(tokens.schemes.dark, accents?.dark) ?? tokens.schemes.dark.accents[0]);
}

// Same rules as theme.py: exactly these fields, a known base, #RRGGBB colours.
const CUSTOM_COLORS = ["accent", "surface", "tile", "text", "textSecondary"];

function validTheme(tokens, theme) {
    return isObject(theme) && theme.version === 1 && typeof theme.name === "string"
        && theme.name.trim().length > 0 && Array.from(theme.name).length <= 40
        && typeof theme.base === "string" && Object.keys(tokens.schemes).includes(theme.base) && isObject(theme.colors)
        && Object.keys(theme).every(k => ["version", "name", "base", "colors"].includes(k))
        && Object.keys(theme.colors).every(k => CUSTOM_COLORS.includes(k) && typeof theme.colors[k] === "string" && HEX.test(theme.colors[k]));
}

// The five chosen colours and what follows from them.
function customTokens(t, colors) {
    const color = {}, settings = {}, out = { color, component: { settings } };
    const surface = rgb(colors.surface ?? t.color.surface);
    const text = rgb(colors.text ?? t.color.text);
    if (colors.surface) {
        color.surface = rgba(surface, alpha(t.color.surface));
        color.surfaceShell = rgba(surface, alpha(t.color.surfaceShell));
    }
    if (colors.surface || colors.text)
        settings.sectionFill = hex(mix(surface, text, 0.02));
    if (colors.tile) {
        color.tile = colors.tile.toUpperCase();
        settings.sectionPanelFill = color.tile;
    }
    if (colors.tile || colors.text)
        color.hover = hex(mix(rgb(colors.tile ?? t.color.tile), text, 0.08));
    if (colors.text) {
        color.text = colors.text.toUpperCase();
        out.hairline = {};
        for (const k of ["rest", "focus", "divider"])
            out.hairline[k] = rgba(text, alpha(t.hairline[k]));
        out.dots = { unlit: rgba(text, alpha(t.dots.unlit)) };
    }
    if (colors.textSecondary) {
        const secondary = rgb(colors.textSecondary);
        color.textSecondary = colors.textSecondary.toUpperCase();
        color.textMuted = hex(mix(secondary, surface, 0.3));
        color.strong = { textSecondary: hex(mix(secondary, text, 0.4)), textMuted: color.textSecondary };
    }
    return out;
}

// The scheme's surfaces with the hue and chroma of `tint`; lightness stays.
function tinted(value, tint) {
    const [h, s] = toHsl(rgb(tint));
    const own = toHsl(rgb(value));
    const c = fromHsl([h, s < 0.05 ? own[1] : Math.min(s, 0.18), own[2]]);
    return s < 0.05 ? value : value[0] === "#" ? hex(c) : rgba(c, alpha(value));
}

// choices: { scheme, accents, surface, typography, fonts, theme, contrast, tint }
function resolve(tokens, choices, installedFamilies) {
    const theme = validTheme(tokens, choices.theme) ? choices.theme : null;
    const known = (map, id, fallback) => typeof id === "string" && Object.keys(map).includes(id) ? id : fallback;
    const schemeId = theme ? theme.base : known(tokens.schemes, choices.scheme, "dark");
    const surface = tokens.surfaces[known(tokens.surfaces, choices.surface, "default")];
    const legacyTypography = ["swiss", "industrial", "editorial"].includes(choices.typography) ? "uling" : choices.typography;
    const typography = tokens.typography[known(tokens.typography, legacyTypography, "uling")];
    let t = merge(tokens, tokens.schemes[schemeId].tokens);

    if (surface.alpha) {
        const a = surface.alpha[schemeId];
        t = merge(t, { color: { surface: rgba(rgb(t.color.surface), a.surface), surfaceShell: rgba(rgb(t.color.surfaceShell), a.shell) } });
    }
    if (surface.blur)
        t = merge(t, { blur: Object.assign({}, surface.blur, { brightness: surface.blur.brightness?.[t.mode] ?? t.blur.brightness }) });
    if (surface.lens)
        t = merge(t, { glass: { mode: t.mode, lens: surface.lens, fill: surface.fill[schemeId] } });
    if (surface.tint && choices.tint) {
        t = merge(t, { color: {}, component: { settings: {} } });
        for (const k of ["surface", "surfaceShell", "tile", "hover", "well"])
            t.color[k] = tinted(t.color[k], choices.tint);
        for (const k of ["sectionFill", "sectionPanelFill"])
            t.component.settings[k] = tinted(t.component.settings[k], choices.tint);
    }
    t = merge(t, typography.tokens);
    // Own fonts.
    const fonts = isObject(choices.fonts) ? choices.fonts : {};
    const own = ["ui", "hero", "numeral", "mono"].filter(role => typeof fonts[role] === "string"
        && /^[0-9A-Za-z\u00aa-\uffff ._+&'()-]{1,80}$/.test(fonts[role]));
    if (own.length) {
        // A QML list, not an Array.
        const installed = installedFamilies ? Array.from(installedFamilies, name => String(name).toLowerCase()) : null;
        for (const role of own) {
            const font = { family: fonts[role] };
            if (role === "hero")
                font.title = t.font.ui.sizes.title; // the set's size suits its own face
            if (!installed || installed.includes(fonts[role].toLowerCase()))
                t = merge(t, { font: { [role]: font } });
        }
    }
    if (theme)
        t = merge(t, customTokens(t, theme.colors));
    if (surface.strongText || choices.contrast)
        t = merge(t, { color: { textSecondary: t.color.strong.textSecondary, textMuted: t.color.strong.textMuted } });
    if (choices.contrast)
        t = merge(t, { hairline: { rest: t.hairline.focus, divider: t.hairline.rest } });

    const accent = theme?.colors.accent ? customAccent(theme.colors.accent) : pickAccent(tokens, schemeId, choices.accents);
    const backgrounds = [t.color.tile, t.color.hover, t.color.surface, t.component.settings.sectionFill, t.component.settings.sectionPanelFill].map(rgb);
    const ink = value => readable(value, backgrounds, t.mode === "dark");
    t = merge(t, { scheme: schemeId, accentPreset: accent, color: {
        accent: accent.accent, onAccent: accent.onAccent, accentHover: hoverOf(accent.accent, accent.onAccent),
        accentText: ink(accent.accent), errorText: ink(t.color.error), warningText: ink(t.color.warning), successText: ink(t.color.success)
    } });
    // The catalogue stays in tokens.json; the result is only the theme in use.
    delete t.schemes;
    delete t.surfaces;
    delete t.typography;
    return t;
}
