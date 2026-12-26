pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Design tokens, read live from shell/tokens.json (the single source of truth).
// Edit tokens.json and the shell picks the change up without a restart.
Singleton {
    id: root

    // Parsed tokens.json; empty object until the file has loaded.
    property var t: ({})
    readonly property bool ready: t.color !== undefined

    // Accent override: Settings binds this to the saved preset id (Theme must not import Settings:
    // Settings reads Theme). Everything that reads Theme.color.accent / textOnAccent follows live.
    property string accentPresetId: ""
    property real textScale: 1
    property bool reducedMotion: false
    readonly property var accentPresets: t.color?.accentPresets ?? []
    readonly property var activeAccentPreset: {
        const list = accentPresets;
        const found = list.find(p => p.id === accentPresetId);
        if (found)
            return found;
        return list.length > 0 ? list[0] : { id: "blue", name: "Electric Blue", accent: t.color?.accent, onAccent: t.color?.onAccent };
    }
    readonly property string accentHex: activeAccentPreset?.accent ?? t.color?.accent ?? ""
    readonly property string textOnAccentHex: activeAccentPreset?.onAccent ?? t.color?.onAccent ?? ""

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

    readonly property QtObject color: QtObject {
        readonly property color well: root.c(root.t.color?.well)
        readonly property color surface: root.c(root.t.color?.surface)
        readonly property color surfaceShell: root.c(root.t.color?.surfaceShell)
        readonly property color tile: root.c(root.t.color?.tile)
        readonly property color hover: root.c(root.t.color?.hover)
        readonly property color textMuted: root.c(root.t.color?.textMuted)
        readonly property color textSecondary: root.c(root.t.color?.textSecondary)
        readonly property color text: root.c(root.t.color?.text)
        readonly property color accent: root.c(root.accentHex)
        readonly property color textOnAccent: root.c(root.textOnAccentHex)   // not "onAccent": QML reads on<Name> as a signal handler
        readonly property color success: root.c(root.t.color?.success)
        readonly property color warning: root.c(root.t.color?.warning)
        readonly property color error: root.c(root.t.color?.error)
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
        readonly property string display: root.t.font?.display?.family ?? "Uling Dots"
        readonly property string ui: root.t.font?.ui?.family ?? "Space Grotesk"
        readonly property string mono: root.t.font?.mono?.family ?? "Space Mono"
        readonly property string icon: root.t.icon?.family ?? "Material Symbols Rounded"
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
        display: t.font?.displaySizes ?? {}
    })
    readonly property var iconSizes: t.icon?.sizes ?? ({})

    FileView {
        path: Quickshell.shellDir + "/../tokens.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                root.t = JSON.parse(text());
            } catch (e) {
                console.warn("Theme: tokens.json is not valid JSON, keeping previous tokens:", e);
            }
        }
        onLoadFailed: err => console.warn("Theme: cannot read tokens.json:", err)
    }
}
