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
        link.command = root.image ? ["ln", "-sfn", "--", root.image, root.currentLink] : ["rm", "-f", "--", root.currentLink];
        link.running = true;
    }

    Process {
        id: link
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
