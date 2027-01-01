pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Desktop wallpaper: one image for every screen, optionally overridden per screen.
//
//   Wallpaper.pathFor(screenName)  image for that screen ("" = none, plain background)
//   Wallpaper.set(path)            all screens (clears per-screen overrides)
//   Wallpaper.setScreen(path, n)   only screen n
//
// Saved in ~/.local/state/uling-dots/wallpaper.json. `current` (a symlink next to it)
// always points at the all-screens image; hyprlock reads it at lock time.
Singleton {
    id: root

    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/uling-dots"
    readonly property string currentLink: stateDir + "/wallpaper-current"

    property string image: ""
    property var screens: ({}) // screen name -> path
    readonly property bool hasScreenOverrides: Object.keys(root.screens).length > 0

    function pathFor(screenName: string): string {
        return root.screens[screenName] ?? root.image;
    }

    function set(path: string): void {
        root.image = path;
        root.screens = {};
        root._save();
    }

    // Back to the bundled image, as after installing.
    function reset(): void {
        root.set(Quickshell.env("HOME") + "/.local/share/uling-dots/shell/assets/wallpaper/uling-dots.png");
    }

    // The bundled picture comes in dark and light. Switching between a dark and a light scheme
    // swaps it wherever it is used; the user's own pictures stay.
    readonly property string _bundledDark: "/shell/assets/wallpaper/uling-dots.png"
    readonly property string _bundledLight: "/shell/assets/wallpaper/uling-dots-light.png"

    function _bundledFor(path: string, mode: string): string {
        const from = mode === "light" ? _bundledDark : _bundledLight;
        return path.endsWith(from) ? path.slice(0, -from.length) + (mode === "light" ? _bundledLight : _bundledDark) : path;
    }

    function followMode(mode: string): void {
        const next = {};
        for (const name in root.screens)
            next[name] = root._bundledFor(root.screens[name], mode);
        const image = root._bundledFor(root.image, mode);
        if (image === root.image && JSON.stringify(next) === JSON.stringify(root.screens))
            return;
        root.image = image;
        root.screens = next;
        root._save();
    }

    // Back to one image on every screen: keeps the global image, or adopts the first per-screen one.
    function clearScreenOverrides(): void {
        const fallback = root.image || Object.values(root.screens).find(p => typeof p === "string" && p.length > 0) || "";
        root.set(fallback);
    }

    function setScreen(path: string, screenName: string): void {
        const s = Object.assign({}, root.screens);
        s[screenName] = path;
        root.screens = s;
        root._save();
    }

    function _save(): void {
        store.setText(JSON.stringify({ image: root.image, screens: root.screens }, null, 2));
        // The lock screen stays dark, so it gets the dark one of the two bundled pictures.
        link.command = root.image ? ["ln", "-sfn", "--", root._bundledFor(root.image, "dark"), root.currentLink] : ["rm", "-f", "--", root.currentLink];
        link.running = true;
    }

    Process {
        id: link
    }

    // Wallpaper tint for the "wallpaper" surface style: extracts dominant colours from the
    // primary screen's wallpaper via Quickshell's ColorQuantizer, only while active.
    readonly property bool _tintEnabled: Settings.appearance.surface === "wallpaper"
    readonly property string _tintPath: _tintEnabled ? root.pathFor(Config.resolvedPrimaryScreen) : ""
    readonly property string _tintSource: _tintPath ? ("file://" + _tintPath) : ""

    function _toHex2(v: real): string {
        const s = Math.max(0, Math.min(255, Math.round(v * 255))).toString(16).toUpperCase();
        return s.length < 2 ? "0" + s : s;
    }

    function _saturationOf(c): real {
        const mx = Math.max(c.r, c.g, c.b);
        const mn = Math.min(c.r, c.g, c.b);
        return mx <= 0 ? 0 : (mx - mn) / mx;
    }

    function _pickTint(colors): string {
        if (!colors || colors.length === 0)
            return "";
        let best = null;
        let bestSat = 0;
        for (let i = 0; i < colors.length; ++i) {
            const c = colors[i];
            if (!c)
                continue;
            const sat = root._saturationOf(c);
            if (sat > bestSat) {
                bestSat = sat;
                best = c;
            }
        }
        // A grey or near-grey picture gives no tint.
        if (!best || bestSat < 0.08)
            return "";
        return "#" + root._toHex2(best.r) + root._toHex2(best.g) + root._toHex2(best.b);
    }

    ColorQuantizer {
        id: tintQuantizer
        source: root._tintSource
        depth: 3
        rescaleSize: 64
        onColorsChanged: {
            if (root._tintEnabled)
                Theme.wallpaperTint = root._pickTint(colors);
        }
    }

    on_TintEnabledChanged: {
        if (!_tintEnabled)
            Theme.wallpaperTint = "";
        else if (tintQuantizer.colors && tintQuantizer.colors.length > 0)
            Theme.wallpaperTint = root._pickTint(tintQuantizer.colors);
    }

    on_TintSourceChanged: {
        if (!_tintSource)
            Theme.wallpaperTint = "";
    }

    FileView {
        id: store
        path: root.stateDir + "/wallpaper.json"
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.image = d.image ?? "";
                root.screens = d.screens ?? {};
            } catch (e) {}
        }
    }
}
