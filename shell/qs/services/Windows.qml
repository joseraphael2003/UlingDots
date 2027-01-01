pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io

// Open windows from the Wayland compositor via Quickshell's native ToplevelManager,
// enriched with Hyprland IPC for pid, workspace visibility, monitor and Hyprland
// window addresses. Live Wayland state is used for active/fullscreen/maximized;
// minimized is derived from Hyprland's special:minimized workspace.
//
// windows: [{ id, appId, initialClass, desktopFile, title, pid, active, minimized, fullScreen, maximized, screen, appKey }]
//
// rects: geometry of every mapped window on a visible workspace, monitor-local logical px:
//   [{ id, screen, x, y, w, h, floating }]
//   overlaps(screenName, x, y, w, h) -> true if any of them intersects that box.
//   Source: Hyprland's request socket, asked on Hyprland events (debounced) and, while a
//   floating window is visible, every 150 ms (Hyprland sends no event while one is dragged
//   or resized).
Singleton {
    id: root

    readonly property string minimizedWorkspace: "special:minimized"

    readonly property var windows: _entries.map(e => e.window)
    readonly property var activeWindow: windows.find(w => w.active) ?? null
    readonly property string focusedMonitorName: Hyprland.focusedMonitor?.name ?? ""
    readonly property var mruWindows: {
        // Bind to focus sequence and persistent Hyprland focus history so order stays live.
        const seqMap = _lastFocused;
        const _seq = _focusSeq;
        const _hist = _focusHistory;
        const copy = windows.slice();
        copy.sort((a, b) => {
            if (a.active !== b.active)
                return a.active ? -1 : 1;
            const sa = seqMap[a.id] ?? 0;
            const sb = seqMap[b.id] ?? 0;
            if (sa !== sb)
                return sb - sa;
            const ha = a.focusHistoryId ?? 999999;
            const hb = b.focusHistoryId ?? 999999;
            if (ha !== hb)
                return ha - hb;
            if (a.minimized !== b.minimized)
                return a.minimized ? 1 : -1;
            return 0;
        });
        return copy;
    }
    // Any visible (not minimised) fullscreen / maximised window on a visible workspace, per screen name.
    readonly property var fullscreenScreens: _entries
        .filter(e => e.visible && e.window.fullScreen && !e.window.minimized && e.window.screen)
        .map(e => e.window.screen)
    readonly property var maximizedScreens: _entries
        .filter(e => e.visible && e.window.maximized && !e.window.minimized && e.window.screen)
        .map(e => e.window.screen)
    property var rects: []

    function overlaps(screenName, x, y, w, h) {
        return rects.some(r => r.screen === screenName && r.x < x + w && x < r.x + r.w && r.y < y + h && y < r.y + r.h);
    }

    function _refreshRects() {
        rectQuery.connected = true;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            rectDebounce.restart();
        }
    }
    // Monitors arrive asynchronously at startup; window rects need them for offsets.
    readonly property int _monitorCount: Hyprland.monitors.values.length
    on_MonitorCountChanged: rectDebounce.restart()
    property var _lastFocused: Object.create(null)
    property var _focusHistory: Object.create(null)
    property var _workAreaMax: Object.create(null)
    property int _focusSeq: 0

    onActiveWindowChanged: {
        if (activeWindow && activeWindow.id)
            _lastFocused[activeWindow.id] = ++_focusSeq;
    }

    onWindowsChanged: {
        const keys = Object.keys(_lastFocused);
        if (!keys.length)
            return;
        const alive = Object.create(null);
        for (const w of windows)
            alive[w.id] = true;
        for (const k of keys) {
            if (!alive[k])
                delete _lastFocused[k];
        }
    }

    Component.onCompleted: {
        if (activeWindow && activeWindow.id)
            _lastFocused[activeWindow.id] = ++_focusSeq;
    }

    Timer {
        id: rectDebounce
        interval: 20
        onTriggered: root._refreshRects()
    }
    Timer {
        interval: 150
        repeat: true
        running: root.rects.some(r => r.floating)
        onTriggered: root._refreshRects()
    }
    // A reply that never completes must not block the next request.
    Timer {
        interval: 1000
        running: rectQuery.connected
        onTriggered: rectQuery.connected = false
    }
    Socket {
        id: rectQuery
        property string reply: ""
        path: Hyprland.requestSocketPath
        connected: true
        onConnectedChanged: {
            if (!connected)
                return;
            reply = "";
            write("j/clients");
            flush();
        }
        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                rectQuery.reply += data;
                let clients;
                try {
                    clients = JSON.parse(rectQuery.reply);
                } catch (e) {
                    return; // more to come
                }
                // Closing first: Quickshell logs a warning each time Hyprland does it.
                rectQuery.connected = false;
                // monitor id -> { name, x, y, visible workspace names }
                const mons = {};
                for (const m of Hyprland.monitors.values) {
                    const o = m.lastIpcObject ?? {};
                    const scale = (m.scale && m.scale > 0) ? m.scale : 1;
                    mons[m.id] = {
                        name: m.name,
                        x: m.x,
                        y: m.y,
                        w: Math.round((m.width ?? 0) / scale),
                        h: Math.round((m.height ?? 0) / scale),
                        ws: [m.activeWorkspace?.name, o.specialWorkspace?.name].filter(Boolean)
                    };
                }
                const next = [];
                const nextHistory = Object.create(null);
                const nextWorkAreaMax = Object.create(null);
                let historyChanged = false;
                for (const c of clients) {
                    const addr = windowAddress(c.address);
                    if (addr && c.focusHistoryID !== undefined) {
                        const hid = Number(c.focusHistoryID);
                        nextHistory[addr] = hid;
                        if (root._focusHistory[addr] !== hid)
                            historyChanged = true;
                    }
                    const mon = mons[c.monitor];
                    if (addr && mon && c.floating && c.mapped && !c.hidden
                            && !isMinimizedWorkspace(c.workspace?.name)) {
                        // Match snap.lua's work_area() using live compositor gaps and bar height.
                        const wm = SettingsSystem.windowMetrics;
                        const gapL = wm?.gapsOut?.left ?? 12;
                        const gapR = wm?.gapsOut?.right ?? 12;
                        const gapB = wm?.gapsOut?.bottom ?? 12;
                        const barH = wm?.barHeight ?? 30;
                        const reservedTop = 42;
                        const lx = c.at[0] - mon.x;
                        const ly = c.at[1] - mon.y;
                        const lw = c.size[0];
                        const lh = c.size[1];
                        const tol = 1;
                        if (Math.abs(lx - gapL) <= tol
                            && Math.abs(ly - (reservedTop + barH)) <= tol
                            && Math.abs(lw - (mon.w - gapL - gapR)) <= tol
                            && Math.abs(lh - (mon.h - reservedTop - barH - gapB)) <= tol) {
                            nextWorkAreaMax[addr] = true;
                        }
                    }
                    if (!mon || !c.mapped || c.hidden || !mon.ws.includes(c.workspace?.name))
                        continue;
                    next.push({
                        id: addr, screen: mon.name,
                        x: c.at[0] - mon.x, y: c.at[1] - mon.y, w: c.size[0], h: c.size[1],
                        floating: !!c.floating
                    });
                }
                if (Object.keys(nextHistory).length !== Object.keys(root._focusHistory).length)
                    historyChanged = true;
                if (historyChanged)
                    root._focusHistory = nextHistory;
                let maxChanged = Object.keys(nextWorkAreaMax).length !== Object.keys(root._workAreaMax).length;
                if (!maxChanged) {
                    for (const k in nextWorkAreaMax) {
                        if (!root._workAreaMax[k]) {
                            maxChanged = true;
                            break;
                        }
                    }
                }
                if (maxChanged)
                    root._workAreaMax = nextWorkAreaMax;
                if (JSON.stringify(next) !== JSON.stringify(root.rects))
                    root.rects = next;
            }
        }
    }

    readonly property bool available: !!(Hyprland.monitors.values.length > 0
        || Hyprland.focusedMonitor
        || ToplevelManager.toplevels.values.length > 0)

    // Internal entries: [{ visible, window }]. Windows on hidden workspaces stay in the
    // dock but do not contribute to fullscreenScreens / maximizedScreens.
    readonly property var _entries: {
        const toplevels = ToplevelManager.toplevels.values;
        const hyprToplevels = Hyprland.toplevels.values;
        const out = [];
        for (let i = 0; i < toplevels.length; i++) {
            const tl = toplevels[i];
            if (!tl)
                continue;
            const hl = hyprlandToplevelFor(tl, hyprToplevels);
            const ipc = hl?.lastIpcObject ?? null;
            const appId = tl.appId || ipc?.class || "";
            const title = tl.title || hl?.title || "";
            const id = hl?.address || ("wl-" + i);
            const identity = windowIdentity(appId, title, ipc);
            const initialClass = String(ipc?.initialClass || ipc?.class || appId || "").trim();
            const workspace = hl?.workspace ?? null;
            const minimized = isMinimizedWorkspace(workspace?.name);
            const visible = workspace ? (!!workspace.active || hl?.monitor?.activeWorkspace === workspace) : true;
            const tlScreens = tl.screens;
            const screen = hl?.monitor?.name
                || (tlScreens && tlScreens.length > 0 ? tlScreens[0].name : "");
            const addr = windowAddress(id);
            const focusHistoryId = (ipc && ipc.focusHistoryID !== undefined)
                ? Number(ipc.focusHistoryID)
                : (addr && _focusHistory[addr] !== undefined ? _focusHistory[addr] : 999999);
            const workspaceId = (workspace && !minimized && workspace.id !== undefined)
                ? Number(workspace.id)
                : 0;
            const workspaceName = workspace ? String(workspace.name ?? "") : "";
            out.push({
                visible: visible,
                window: {
                    id: id,
                    appId: appId,
                    initialClass: initialClass,
                    desktopFile: identity.desktopFile,
                    title: title,
                    pid: ipc && ipc.pid !== undefined ? Number(ipc.pid) : 0,
                    active: !!tl.activated,
                    minimized: minimized,
                    fullScreen: !!tl.fullscreen,
                    maximized: !!tl.maximized || (!minimized && !!_workAreaMax[addr]),
                    screen: screen || "",
                    appKey: identity.appKey || id.toLowerCase(),
                    workspaceId: workspaceId,
                    workspaceName: workspaceName,
                    focusHistoryId: focusHistoryId
                }
            });
        }
        return out;
    }

    function isMinimizedWorkspace(name) {
        return String(name ?? "").toLowerCase() === minimizedWorkspace;
    }

    // Hex Hyprland window address without the "0x" prefix, or "" when invalid.
    function windowAddress(value) {
        const raw = String(value ?? "").trim().toLowerCase();
        const hex = raw.startsWith("0x") ? raw.slice(2) : raw;
        return /^[0-9a-f]+$/.test(hex) ? hex : "";
    }

    function windowSelector(address) {
        return "address:0x" + address;
    }

    // Map a Wayland Toplevel to its HyprlandToplevel IPC object via the attached
    // HyprlandToplevel address, falling back to the IPC wayland handle.
    function hyprlandToplevelFor(tl, list) {
        if (!tl)
            return null;
        const attached = tl.HyprlandToplevel ?? null;
        const attachedAddress = windowAddress(attached?.address ?? "");
        if (attachedAddress) {
            for (let i = 0; i < list.length; i++) {
                const hl = list[i];
                if (hl && windowAddress(hl.address) === attachedAddress)
                    return hl;
            }
        }
        if (attached?.handle)
            return attached.handle;
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].wayland === tl)
                return list[i];
        }
        return null;
    }

    // Resolve a desktop entry from an app id / desktop file name. Tries the exact id
    // first (desktop entry ids may themselves end in ".desktop", e.g. org.telegram.desktop),
    // then heuristic matching (which covers StartupWMClass) and a trailing ".desktop" strip.
    function desktopEntryFor(value) {
        const raw = String(value ?? "").trim();
        if (!raw)
            return null;
        // Reading applications also starts the async desktop entry scan.
        const apps = DesktopEntries.applications.values;
        let entry = DesktopEntries.byId(raw);
        if (entry)
            return entry;
        entry = DesktopEntries.heuristicLookup(raw);
        if (entry)
            return entry;
        const stripped = raw.replace(/\.desktop$/i, "");
        if (stripped !== raw) {
            entry = DesktopEntries.byId(stripped);
            if (entry)
                return entry;
            entry = DesktopEntries.heuristicLookup(stripped);
            if (entry)
                return entry;
        }
        const rawLower = raw.toLowerCase();
        const strippedLower = stripped.toLowerCase();
        for (let i = 0; i < apps.length; i++) {
            const app = apps[i];
            if (!app)
                continue;
            const sc = (app.startupClass || "").toLowerCase();
            if (sc && (sc === rawLower || sc === strippedLower))
                return app;
            const idLower = (app.id || "").toLowerCase();
            if (idLower && (idLower === rawLower || idLower === strippedLower))
                return app;
        }
        return null;
    }

    // Flatpaks without StartupWMClass can expose their --command binary as the
    // window class. Keep this fallback narrow and reject ambiguous desktop entries.
    function flatpakEntryFor(value) {
        const raw = String(value ?? "").trim();
        if (!raw)
            return null;
        const target = raw.replace(/\.desktop$/i, "").toLowerCase();
        const apps = DesktopEntries.applications.values;
        let match = null;
        for (let i = 0; i < apps.length; i++) {
            const app = apps[i];
            const exec = app?.execString ?? "";
            if (!/^(?:flatpak run|\/usr\/bin\/flatpak run)(?:\s|$)/.test(exec))
                continue;
            const m = /--command=(\S+)/.exec(exec);
            if (!m || m[1].split("/").pop().toLowerCase() !== target)
                continue;
            if (match)
                return null;
            match = app;
        }
        return match;
    }

    // Canonical app key: lowercased desktop entry id when resolvable, else the
    // lowercased app id / desktop file name without a trailing ".desktop".
    function canonicalAppKey(value) {
        const raw = String(value ?? "").trim();
        if (!raw)
            return "";
        const entry = desktopEntryFor(raw);
        if (entry && entry.id)
            return entry.id.toLowerCase();
        return raw.replace(/\.desktop$/i, "").toLowerCase();
    }

    function windowIdentity(appId, title, ipc) {
        // The native Settings window shares Quickshell's process-wide Wayland app id.
        // Match the title as well; do not alias other Quickshell windows or desktop entries.
        if (appId === "org.quickshell" && title === "Settings")
            return { appKey: "uling-dots-settings", desktopFile: "uling-dots-settings" };
        const candidates = [appId, ipc?.class, ipc?.initialClass];
        for (let i = 0; i < candidates.length; i++) {
            const raw = String(candidates[i] ?? "").trim();
            if (!raw)
                continue;
            const entry = desktopEntryFor(raw);
            if (entry && entry.id) {
                return {
                    appKey: entry.id.toLowerCase(),
                    desktopFile: entry.id
                };
            }
        }
        for (let i = 0; i < candidates.length; i++) {
            const raw = String(candidates[i] ?? "").trim();
            if (!raw)
                continue;
            const entry = flatpakEntryFor(raw);
            if (entry && entry.id) {
                return {
                    appKey: entry.id.toLowerCase(),
                    desktopFile: entry.id
                };
            }
        }
        const fallback = String(candidates.find(c => c) ?? "").trim().replace(/\.desktop$/i, "");
        return {
            appKey: fallback.toLowerCase(),
            desktopFile: ""
        };
    }

    function appDisplayName(win) {
        if (!win)
            return "App";
        const entry = desktopEntryFor(win.desktopFile || win.appId || win.appKey || "");
        if (entry?.name)
            return entry.name;
        const raw = win.appId || win.appKey || "App";
        const seg = raw.split(".").pop() || raw;
        return seg.charAt(0).toUpperCase() + seg.slice(1);
    }

    function isSettingsIcon(value) {
        const s = String(value ?? "").trim().toLowerCase();
        if (!s)
            return false;
        return s === "uling-dots-settings"
            || s === "uling-dots-settings.desktop"
            || s === "uling-dots-settings.svg"
            || s.endsWith("/uling-dots-settings.svg");
    }

    // 8-tooth gear icon for UlingDots Settings in the active accent, with neutral plate
    // flipping automatically when accent-to-plate contrast falls below 3.5:1.
    function settingsGearSource(accentOverride, modeOverride) {
        const accentHex = (typeof accentOverride === "string" && /^#[0-9a-fA-F]{6}$/.test(accentOverride))
            ? accentOverride : (Theme.accentHex || "#2F6AFF");
        const isLight = (modeOverride || Theme.mode) === "light";
        let plate = isLight ? "#F4F5F8" : "#111216";
        let stroke = isLight ? "#000" : "#fff";
        if (Theme.contrast(accentHex, plate) < 3.5) {
            plate = isLight ? "#111216" : "#F4F5F8";
            stroke = isLight ? "#fff" : "#000";
        }
        const gearPath = "M 58.8 36.5 L 59.2 26.3 L 68.8 26.3 L 69.2 36.5 "
            + "L 79.7 40.8 L 87.3 34.0 L 94.0 40.7 L 87.2 48.3 "
            + "L 91.5 58.8 L 101.7 59.2 L 101.7 68.8 L 91.5 69.2 "
            + "L 87.2 79.7 L 94.0 87.3 L 87.3 94.0 L 79.7 87.2 "
            + "L 69.2 91.5 L 68.8 101.7 L 59.2 101.7 L 58.8 91.5 "
            + "L 48.3 87.2 L 40.7 94.0 L 34.0 87.3 L 40.8 79.7 "
            + "L 36.5 69.2 L 26.3 68.8 L 26.3 59.2 L 36.5 58.8 "
            + "L 40.8 48.3 L 34.0 40.7 L 40.7 34.0 L 48.3 40.8 Z";
        const svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">'
            + `<rect x="4" y="4" width="120" height="120" rx="28" fill="${plate}"/>`
            + `<rect x="5" y="5" width="118" height="118" rx="27" fill="none" stroke="${stroke}" stroke-opacity="0.17" stroke-width="2"/>`
            + `<path d="${gearPath}" fill="${accentHex}" stroke="${accentHex}" stroke-width="3" stroke-linejoin="round"/>`
            + `<circle cx="64" cy="64" r="13" fill="${plate}"/>`
            + '</svg>';
        return "data:image/svg+xml," + svg.replace(/#/g, "%23");
    }

    function appIconSource(win) {
        if (!win)
            return Quickshell.iconPath("application-x-executable", "application-x-executable");
        if (isSettingsIcon(win.appKey) || isSettingsIcon(win.desktopFile))
            return settingsGearSource();
        const entry = desktopEntryFor(win.desktopFile || win.appId || win.appKey || "");
        const iconName = entry?.icon ?? "";
        if (isSettingsIcon(iconName))
            return settingsGearSource();
        if (iconName.startsWith("/"))
            return "file://" + iconName;
        if (iconName.length > 0)
            return Quickshell.iconPath(iconName, "application-x-executable");
        return Quickshell.iconPath(win.appId || win.appKey || "", "application-x-executable");
    }

    // Windows grouped by canonical app key.
    function windowsFor(appKey) {
        const key = canonicalAppKey(appKey);
        return windows.filter(w => w.appKey === key);
    }

    function mostRecentWindowFor(appKey) {
        const list = windowsFor(appKey);
        if (!list.length)
            return null;
        const act = list.find(w => w.active);
        if (act)
            return act;
        let best = list[0];
        let bestSeq = _lastFocused[best.id] ?? 0;
        for (let i = 1; i < list.length; i++) {
            const w = list[i];
            const seq = _lastFocused[w.id] ?? 0;
            if (seq > bestSeq || (seq === bestSeq && !w.minimized && best.minimized)) {
                best = w;
                bestSeq = seq;
            }
        }
        return best;
    }

    function toplevelById(id) {
        if (!id)
            return null;
        const toplevels = ToplevelManager.toplevels.values;
        const hyprToplevels = Hyprland.toplevels.values;
        for (let i = 0; i < toplevels.length; i++) {
            const tl = toplevels[i];
            if (!tl)
                continue;
            const hl = hyprlandToplevelFor(tl, hyprToplevels);
            const key = hl?.address || ("wl-" + i);
            if (key === id)
                return tl;
        }
        return null;
    }

    function windowInfoById(id) {
        const tl = toplevelById(id);
        if (!tl)
            return null;
        const hl = hyprlandToplevelFor(tl, Hyprland.toplevels.values);
        let address = windowAddress(hl?.address ?? "");
        if (!address)
            address = windowAddress(tl.HyprlandToplevel?.address ?? "");
        return {
            toplevel: tl,
            hyprland: hl,
            address: address
        };
    }

    function isMinimizedToplevel(tl, hl) {
        const workspaceName = hl?.workspace?.name
            ?? tl?.HyprlandToplevel?.workspace?.name
            ?? "";
        return isMinimizedWorkspace(workspaceName);
    }

    function focusedWorkspaceArg() {
        let ws = Hyprland.focusedMonitor?.activeWorkspace ?? null;
        if (!ws && !isMinimizedWorkspace(Hyprland.focusedWorkspace?.name))
            ws = Hyprland.focusedWorkspace ?? null;
        if (!ws)
            return null;
        const id = Number(ws.id);
        if (Number.isInteger(id) && id > 0)
            return String(id);
        const name = String(ws.name ?? "");
        if (!name || isMinimizedWorkspace(name))
            return null;
        return '"' + name.replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n") + '"';
    }

    function focusWindow(address) {
        Hyprland.dispatch('hl.dsp.focus({ window = "' + windowSelector(address) + '" })');
        // Hyprland 0.57 does not raise a floating window on focus; without this a focused
        // window can stay behind another (Alt+Tab, dock clicks).
        Hyprland.dispatch('hl.dsp.window.alter_zorder({ mode = "top", window = "' + windowSelector(address) + '" })');
    }

    function activate(id) {
        const win = windowInfoById(id);
        if (!win)
            return;
        if (!win.address) {
            win.toplevel.activate();
            return;
        }
        if (isMinimizedToplevel(win.toplevel, win.hyprland)) {
            const selector = windowSelector(win.address);
            const ws = focusedWorkspaceArg();
            if (ws !== null) {
                Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + ws
                    + ', window = "' + selector + '" })');
            }
            Hyprland.dispatch('hl.dsp.window.tag({ tag = "-minimized", window = "' + selector + '" })');
        }
        focusWindow(win.address);
    }

    function minimize(id) {
        const win = windowInfoById(id);
        if (!win)
            return;
        if (!win.address) {
            win.toplevel.minimized = true;
            return;
        }
        const selector = windowSelector(win.address);
        Hyprland.dispatch('hl.dsp.window.tag({ tag = "+minimized", window = "' + selector + '" })');
        Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + minimizedWorkspace
            + '", follow = false, window = "' + selector + '" })');
    }

    function maximize(id) {
        const win = windowInfoById(id);
        if (!win)
            return;
        if (!win.address) {
            win.toplevel.maximized = !win.toplevel.maximized;
            return;
        }
        if (isMinimizedToplevel(win.toplevel, win.hyprland))
            activate(id);
        Hyprland.dispatch('hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", window = "'
            + windowSelector(win.address) + '" })');
    }

    function close(id) {
        const tl = toplevelById(id);
        if (tl)
            tl.close();
    }

    // Click on a dock icon: focus the app; if it is already focused, cycle or minimise it.
    function toggleApp(appKey) {
        const list = windowsFor(appKey);
        if (!list.length)
            return false;
        const i = list.findIndex(w => w.active);
        if (i === -1)
            activate(list[0].id);
        else if (list.length === 1)
            minimize(list[0].id);
        else
            activate(list[(i + 1) % list.length].id);
        return true;
    }
}
