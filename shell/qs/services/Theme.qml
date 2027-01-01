pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

import "themeResolver.js" as Resolver

// The theme in use: shell/tokens.json (the single source of truth, read live) with the user's
// choices merged in. scripts/theme.py resolves the same for everything outside the shell.
Singleton {
    id: root

    // Parsed tokens.json with the whole catalogue (schemes, surfaces, typography).
    property var _tokens: null
    // Settings binds the user's choices here (Theme must not import Settings: Settings reads Theme).
    property var choices: ({})
    // #RRGGBB of the wallpaper, for the wallpaper surface style.
    property string wallpaperTint: ""
    // The theme being edited, shown before it is saved.
    property var themeDraft: null
    readonly property string customName: _custom?.name ?? ""
    property var _custom: null // content of the custom theme file in use, checked by the resolver
    readonly property var _resolved: _tokens
        ? Resolver.resolve(_tokens, Object.assign({}, choices, { theme: themeDraft ?? _custom, tint: wallpaperTint || null }), Qt.fontFamilies()) : ({})
    // Resolved tokens; empty object until the file has loaded. Compared as text, so an unrelated
    // settings change does not make the whole shell re-evaluate.
    readonly property string _text: JSON.stringify(_resolved)
    readonly property var t: JSON.parse(_text)
    readonly property bool ready: t.color !== undefined

    // dots | segmented | level: how meters, sliders, graphs and glyphs are drawn.
    readonly property string style: choices.style ?? "dots"
    readonly property string mode: t.mode ?? "dark"
    readonly property string scheme: t.scheme ?? "dark"
    property real textScale: 1
    property bool reducedMotion: false

    // The catalogue, for the pages that offer it and for validating saved choices.
    readonly property var schemes: _tokens?.schemes ?? ({})
    readonly property var surfaces: _tokens?.surfaces ?? ({})
    readonly property var typographies: _tokens?.typography ?? ({})
    readonly property var accentPresets: schemes[scheme]?.accents ?? []
    readonly property var activeAccentPreset: t.accentPreset ?? null
    readonly property string accentHex: t.color?.accent ?? ""

    // Resolved tokens for other choices (previews of schemes, accents and styles).
    function preview(overrides) {
        return _tokens ? Resolver.resolve(_tokens, Object.assign({}, choices, { theme: themeDraft ?? _custom, tint: wallpaperTint || null }, overrides), Qt.fontFamilies()) : ({});
    }

    // Preset of `schemeId` closest in hue to the accent in use.
    function nearestAccentId(schemeId: string): string {
        const scheme = schemes[schemeId];
        return scheme && t.accentPreset ? Resolver.nearestAccent(scheme, t.accentPreset).id : "";
    }

    function contrast(a: string, b: string): real {
        return Resolver.contrast(Resolver.rgb(a), Resolver.rgb(b));
    }

    // The colour with only its lightness moved, just far enough for 4.5:1 on every background.
    function readable(value: string, backgrounds, dark: bool): string {
        return Resolver.readable(value, backgrounds.map(Resolver.rgb), dark);
    }

    function dump(): string {
        const sorted = v => Array.isArray(v) ? v.map(sorted) : v && typeof v === "object"
            ? Object.keys(v).sort().reduce((out, k) => Object.assign(out, { [k]: sorted(v[k]) }), {}) : v;
        return JSON.stringify(sorted(t), null, 2);
    }

    // Alpha channel of an "rgba(r,g,b,a)" token (1 for rgb()/hex, `fallback` when unparsable).
    function alphaOf(value, fallback) {
        if (typeof value !== "string")
            return fallback;
        const m = value.match(/^rgba\(\s*[\d.]+\s*,\s*[\d.]+\s*,\s*[\d.]+\s*,\s*([\d.]+)\s*\)$/);
        if (m)
            return Number(m[1]);
        return /^(#[0-9a-fA-F]{6}|rgb\()/.test(value) ? 1 : fallback;
    }

    // The current accent at the given alpha (derived tints such as snap preview and process bars).
    function accentAlpha(alpha) {
        return Qt.rgba(color.accent.r, color.accent.g, color.accent.b, alpha);
    }

    // "#RRGGBB" passes through; "rgba(r,g,b,a)" becomes a QML color.
    function c(value) {
        if (typeof value !== "string")
            return "transparent";
        const m = value.match(/^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+))?\s*\)$/);
        if (!m)
            return value;
        return Qt.rgba(m[1] / 255, m[2] / 255, m[3] / 255, m[4] === undefined ? 1 : Number(m[4]));
    }

    // Cubic-bezier easing for NumberAnimation: easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curve("enter")
    function curve(name) {
        const e = t.motion?.ease?.[name] ?? [0, 0, 1, 1];
        return [e[0], e[1], e[2], e[3], 1, 1];
    }

    property bool lensLoaded: false // set by SettingsSystem: Hyprland has the glass plugin loaded
    readonly property bool lens: lensLoaded && !!t.glass

    readonly property QtObject color: QtObject {
        readonly property color well: root.c(root.t.color?.well)
        readonly property color surface: root.c(root.t.color?.surface)
        readonly property color surfaceShell: root.c(root.t.color?.surfaceShell)
        // Cards and pills on layers with a lens (hypr/glass.lua). The lens keeps text readable, so
        // the fill can be thin; without it these are surface and surfaceShell.
        readonly property color panel: root.lens ? Qt.alpha(surface, root.t.glass.fill.surface) : surface
        readonly property color panelShell: root.lens ? Qt.alpha(surfaceShell, root.t.glass.fill.shell) : surfaceShell
        readonly property color tile: root.c(root.t.color?.tile)
        readonly property color hover: root.c(root.t.color?.hover)
        readonly property color textMuted: root.c(root.t.color?.textMuted)
        readonly property color textSecondary: root.c(root.t.color?.textSecondary)
        readonly property color text: root.c(root.t.color?.text)
        readonly property color accent: root.c(root.t.color?.accent)
        readonly property color accentHover: root.c(root.t.color?.accentHover)
        readonly property color textOnAccent: root.c(root.t.color?.onAccent)   // not "onAccent": QML reads on<Name> as a signal handler
        readonly property color success: root.c(root.t.color?.success)
        readonly property color warning: root.c(root.t.color?.warning)
        readonly property color error: root.c(root.t.color?.error)
        // Coloured text: the same colours, only as light or dark as reading needs. Never for fills or icons.
        readonly property color accentText: root.c(root.t.color?.accentText)
        readonly property color successText: root.c(root.t.color?.successText)
        readonly property color warningText: root.c(root.t.color?.warningText)
        readonly property color errorText: root.c(root.t.color?.errorText)
        readonly property var aiUsage: ({
            claude: root.c(root.t.color?.aiUsage?.claude),
            codex: root.c(root.t.color?.aiUsage?.codex),
            antigravity: root.c(root.t.color?.aiUsage?.antigravity)
        })
        // Calendar categories (dots, range lines, agenda stripe only): calendar["class"] etc.
        readonly property var calendar: {
            const src = root.t.color?.calendar ?? {};
            const out = {};
            for (const k in src)
                out[k] = root.c(src[k]);
            return out;
        }
        readonly property color hairline: root.c(root.t.hairline?.rest)
        readonly property color hairlineFocus: root.c(root.t.hairline?.focus)
        readonly property color divider: root.c(root.t.hairline?.divider)
        readonly property color dotUnlit: root.c(root.t.dots?.unlit)
        readonly property color popupShadow: root.c(root.t.elevation?.popupShadow?.color)
    }

    readonly property QtObject font: QtObject {
        readonly property string hero: root.t.font?.hero?.family ?? "Space Grotesk"
        readonly property string ui: root.t.font?.ui?.family ?? "Space Grotesk"
        readonly property string mono: root.t.font?.mono?.family ?? "Space Mono"
        readonly property string numeral: root.t.font?.numeral?.family ?? "Uling Dots"
        readonly property string icon: root.t.icon?.family ?? "Material Symbols Rounded"
    }

    // Hero numbers (clocks, temperatures, timers). Uling Dots needs bold below 24 px to stay legible.
    readonly property string numeralFamily: font.numeral
    function numeralWeight(size: real, family: var): int {
        return (family || font.numeral) !== "Uling Dots" ? Font.Medium : size < 24 ? Font.Bold : Font.Normal;
    }

    // Raw token groups for everything else (sizes, radii, layout, motion, dots, component).
    readonly property var radius: t.radius ?? ({})
    readonly property var space: t.space ?? ({})
    readonly property var layout: t.layout ?? ({})
    readonly property var motion: {
        const src = t.motion ?? {};
        if (!reducedMotion)
            return src;
        const out = {};
        for (const k in src)
            out[k] = typeof src[k] === "number" ? 0 : src[k];
        return out;
    }
    readonly property var dots: t.dots ?? ({})
    readonly property var component: t.component ?? ({})
    readonly property var elevation: t.elevation ?? ({})
    readonly property var tracking: t.font?.tracking ?? ({})
    readonly property real hairlineWidth: t.hairline?.width ?? 1
    readonly property color popupShadowColor: color.popupShadow
    function _scaled(sizes) {
        const out = {};
        for (const k in sizes)
            out[k] = Math.round(sizes[k] * textScale);
        return out;
    }
    readonly property var fontSizes: ({
        ui: _scaled(t.font?.ui?.sizes ?? {}),
        mono: _scaled(t.font?.mono?.sizes ?? {}),
        display: t.font?.displaySizes ?? {},
        heading: Math.round((t.font?.hero?.title ?? t.font?.ui?.sizes?.title ?? 15) * textScale) // popup titles, in font.hero
    })
    readonly property var iconSizes: t.icon?.sizes ?? ({})
    readonly property int iconWeight: choices.symbols === "bold" ? (t.icon?.boldWeight ?? 600) : (t.icon?.axes?.wght ?? 400)

    FileView {
        path: Quickshell.shellDir + "/../tokens.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const parsed = JSON.parse(text());
                Resolver.resolve(parsed, {});
                root._tokens = parsed;
            } catch (e) {
                console.warn("Theme: tokens.json is not valid, keeping previous tokens:", e);
            }
        }
        onLoadFailed: err => console.warn("Theme: cannot read tokens.json:", err)
    }

    // A custom theme (~/.config/uling-dots/themes/<id>.json). A missing or broken file falls back
    // to the chosen scheme.
    readonly property string _customId: /^[a-z0-9-]{1,40}$/.test(choices.theme ?? "") ? choices.theme : ""
    on_CustomIdChanged: if (!_customId) _custom = null

    FileView {
        path: root._customId ? Quickshell.env("HOME") + "/.config/uling-dots/themes/" + root._customId + ".json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                root._custom = text().length <= 65536 ? JSON.parse(text()) : null;
            } catch (e) {
                root._custom = null;
            }
        }
        onLoadFailed: root._custom = null
    }
}
