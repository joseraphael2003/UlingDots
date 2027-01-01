pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Singleton {
    id: root
    readonly property string helper: Quickshell.shellDir + "/../../scripts/desktop-settings.py"
    // False when our Hyprland config is not loaded (shell-only session): nothing may touch
    // Hyprland or hypridle; accent, text size and reduced motion still apply to the shell.
    readonly property bool managed: Quickshell.env("ULING_DOTS_SESSION") === "1"
    readonly property string managedReason: "Needs the full UlingDots desktop (install.sh)"
    readonly property bool busy: request.length > 0
    readonly property bool confirming: ticket.length > 0
    // Effective values for options without an override, read from the compositor by the helper.
    property var inputDefaults: ({})
    property var idleDefaults: ({})
    property var monitors: [] // physical outputs, including the ones that are turned off
    property bool monitorsLoading: true
    property string monitorsError: ""
    // null until the pointer page asks: [{ name: base name, label, kind: "mouse" | "touchpad" | "other" }]
    property var pointerDevices: null
    property string inputError: ""
    property string displayError: ""
    property string idleError: ""
    property string resetError: ""
    property string shortcutsError: ""
    property string workspacesError: ""
    property string appearanceError: ""
    property string accessibilityError: ""
    property int secondsLeft: 0
    property string ticket: ""
    property string request: ""
    property string errorKey: ""
    property var candidate: ({})
    property double deadline: 0
    property int _editCount: 0 // edits in the running request
    property var _exit: null
    property var _output: null
    property bool _monitorRefreshQueued: false
    property var _queue: [] // at most one waiting { action, edits, errorProperty } per action

    function inputValue(key) { return Settings.inputOverrides[key] ?? inputDefaults[key]; }
    function deviceValue(name, key) {
        return Settings.inputOverrides.devices?.[name]?.[key] ?? inputDefaults.devices?.[name]?.[key]
            ?? (key === "accelProfile" ? "flat" : 0);
    }
    // Minutes. The "Battery" keys follow the plugged-in value until they are set.
    function idleValue(key) {
        const own = Settings.idleOverrides[key] ?? idleDefaults[key];
        return own ?? (key.endsWith("Battery") ? idleValue(key.slice(0, -7)) : 0);
    }

    function refreshMonitors() {
        if (!managed) {
            monitorsLoading = false;
            return;
        }
        if (monitorQuery.running) {
            _monitorRefreshQueued = true;
        } else {
            monitorsLoading = true;
            monitorQuery.running = true;
        }
    }

    function refreshPointerDevices() {
        if (managed)
            deviceQuery.running = true;
    }

    // Changes made while the helper is busy wait here. Each is a function from the group's saved
    // value to its new one, applied when its turn comes, so quick edits add up and a rejected
    // edit does not spoil the next.
    function _request(action, edit, errorProperty) {
        if (!managed) {
            root[errorProperty] = managedReason;
            return;
        }
        if (request === "reset")
            return;
        // Reset is the way out of an invalid file, and a display trial can always be reverted.
        if (Settings.loadError && action !== "reset" && action !== "revert") {
            root[errorProperty] = Settings.loadError;
            return;
        }
        const waiting = _queue.find(entry => entry.action === action);
        const entry = { action, errorProperty, edits: (waiting ? waiting.edits : []).concat([edit]) };
        _queue = _queue.filter(other => other !== waiting).concat([entry]);
        _startNext();
    }

    // Outer gaps and title bar height as the compositor uses them; null until known.
    property var windowMetrics: null

    // Apps outside the shell and the lock screen follow the wallpaper colour too.
    Connections {
        target: Theme
        function onWallpaperTintChanged() {
            if (root.managed && Settings.appearance.surface === "wallpaper")
                root.applyLook({});
        }
    }

    function _savedValue(action) {
        switch (action) {
        case "input": return Settings.inputOverrides;
        case "idle": return Settings.idleOverrides;
        case "shortcuts": return { overrides: Settings.shortcutOverrides,
            workspaces: { enabled: Settings.workspacesEnabled, rules: Settings.workspaceRules } };
        case "appearance": return Settings.savedLook;
        case "accessibility": return { textScale: Settings.textScale, reducedMotion: Settings.reducedMotion, cursorSize: Settings.cursorSize };
        }
        return {};
    }

    function _startNext() {
        if (busy)
            return;
        // A display trial must be kept or reverted before anything else is written.
        const index = confirming ? _queue.findIndex(entry => entry.action === "keep" || entry.action === "revert") : 0;
        const entry = _queue[index];
        if (!entry)
            return;
        _queue = _queue.filter(other => other !== entry);
        const next = entry.edits.reduce((value, edit) => edit(value), _savedValue(entry.action));
        if (entry.action !== "keep" && entry.action !== "revert")
            candidate = next;
        errorKey = entry.errorProperty;
        _editCount = entry.edits.length;
        root[errorKey] = "";
        _exit = null;
        _output = null;
        request = entry.action;
        const payload = entry.action === "appearance" && Theme.wallpaperTint ? Object.assign({ tint: Theme.wallpaperTint }, next) : next;
        worker.command = ["python3", helper, entry.action, typeof payload === "string" ? payload : JSON.stringify(payload)];
        worker.running = true;
    }

    function applyInput(key, value) {
        _request("input", saved => Object.assign({}, saved, { [key]: value }), "inputError");
    }

    // Layout edits work on the list as it is at their turn, so quick ones add up. They live here
    // because a page's own functions are gone if it closes while an edit still waits.
    readonly property int maxLayouts: 4

    function _editLayouts(edit) {
        _request("input", saved => Object.assign({}, saved, {
            kbLayouts: edit((saved.kbLayouts ?? inputDefaults.kbLayouts ?? []).slice())
        }), "inputError");
    }

    function _layoutIndex(list, layout, variant) {
        return list.findIndex(item => item.layout === layout && (item.variant ?? "") === variant);
    }

    function addLayout(layout, variant) {
        _editLayouts(list => list.length >= maxLayouts || _layoutIndex(list, layout, variant) >= 0
            ? list : list.concat([{ layout, variant }]));
    }

    function removeLayout(layout, variant) {
        _editLayouts(list => {
            const index = _layoutIndex(list, layout, variant);
            if (index >= 0 && list.length > 1)
                list.splice(index, 1);
            return list;
        });
    }

    function moveLayout(layout, variant, delta) {
        _editLayouts(list => {
            const index = _layoutIndex(list, layout, variant);
            const target = index + delta;
            if (index >= 0 && target >= 0 && target < list.length)
                list.splice(target, 0, list.splice(index, 1)[0]);
            return list;
        });
    }

    function applyDevice(name, key, value) {
        _request("input", saved => {
            const devices = saved.devices ?? {};
            return Object.assign({}, saved, { devices: Object.assign({}, devices,
                { [name]: Object.assign({}, devices[name], { [key]: value }) }) });
        }, "inputError");
    }

    // One trial for the whole layout. `monitors` is the complete displays.overrides object;
    // `primary` is the preferred screen, which may be disconnected.
    function previewDisplays(monitors, primary) {
        if (!confirming && request !== "displays")
            _request("displays", () => ({ monitors, primary }), "displayError");
    }

    // The shell moves with the trial; the selection is saved on Keep.
    readonly property string previewPrimaryScreen: confirming ? (candidate.primary ?? "") : ""

    function keep() {
        if (!confirming || busy)
            return;
        if (Settings.loadError) { // the layout could not be saved, so do not leave it active
            revert();
            displayError = Settings.loadError;
        } else {
            _request("keep", () => ticket, "displayError");
        }
    }

    function revert() {
        if (confirming && !busy)
            _request("revert", () => ticket, "displayError");
    }

    function applyIdle(key, value) {
        _request("idle", saved => Object.assign({}, saved, { [key]: value }), "idleError");
    }

    function applyShortcuts(next) {
        _request("shortcuts", saved => Object.assign({}, saved, { overrides: next }), "shortcutsError");
    }

    // { enabled } or { rules }. Goes with the shortcuts: switched off, their keys are free.
    function applyWorkspaces(changes) {
        _request("shortcuts", saved => Object.assign({}, saved, { workspaces: Object.assign({}, saved.workspaces, changes) }), "workspacesError");
    }

    // Look changes: { appearance: {…}, windows: {…}, contrast }, each part optional. The shell
    // shows them at once; other apps follow, and the change is saved, when the helper is done.
    // previewLook() is for a control still being dragged and is undone by the next applyLook().
    function _withLook(look, changes) {
        return {
            appearance: Object.assign({}, look.appearance, changes.appearance),
            windows: Object.assign({}, look.windows, changes.windows),
            contrast: changes.contrast ?? look.contrast
        };
    }

    property var _lookEdits: [] // changes not saved yet, oldest first
    function _showLook(extra) {
        const all = extra ? _lookEdits.concat([extra]) : _lookEdits;
        Settings.lookDraft = all.length ? all.reduce(_withLook, Settings.savedLook) : null;
    }

    function previewLook(changes) {
        if (!Settings.loadError)
            _showLook(changes);
    }

    function cancelPreview() {
        _showLook(null);
    }

    function applyLook(changes) {
        if (Settings.loadError) {
            appearanceError = Settings.loadError;
            return;
        }
        if (!managed) {
            appearanceError = "";
            Settings.lookDraft = null;
            if (!_saveLook(_withLook(Settings.savedLook, changes)))
                appearanceError = "The change could not be saved.";
            return;
        }
        if (request === "reset")
            return;
        _lookEdits = _lookEdits.concat([changes]);
        _showLook(null);
        _request("appearance", saved => _withLook(saved, changes), "appearanceError");
    }

    function _saveLook(next) {
        const mode = () => Theme.schemes[Settings.savedLook.appearance.scheme ?? "dark"]?.tokens.mode ?? "dark";
        const before = mode();
        if (!Settings.setLook(next))
            return false;
        if (mode() !== before)
            Wallpaper.followMode(mode());
        return true;
    }

    function applyAccent(id) {
        applyLook({ appearance: { accents: Object.assign({}, Settings.appearance.accents, { [Theme.scheme]: id }) } });
    }

    // Every scheme keeps its own accent; the first time it gets the one closest to the current.
    function applyScheme(id) {
        const accents = Settings.appearance.accents;
        applyLook({ appearance: { scheme: id, theme: "",
            accents: accents[id] ? accents : Object.assign({}, accents, { [id]: Theme.nearestAccentId(id) }) } });
    }

    // An older look is saved in its new form once: the accent of v0.1, a font set that is gone.
    readonly property bool _moveLook: Settings.ready && Settings.legacyLook && !Settings.loadError && Theme.ready
    on_MoveLookChanged: if (_moveLook) Qt.callLater(() => applyLook({}))

    function applyAccessibility(key, value) {
        if (!managed) {
            accessibilityError = "";
            if (key === "cursorSize") {
                accessibilityError = managedReason;
                return;
            }
            if (!Settings.set("accessibility." + key, value))
                accessibilityError = "The change is active but could not be saved.";
            return;
        }
        _request("accessibility", saved => Object.assign({}, saved, { [key]: value }), "accessibilityError");
    }

    // Why "Reset all settings" is unavailable; empty when it is.
    readonly property string resetBlocked: Timers.loadError ? "Alarms could not be loaded, so focus settings cannot be reset."
        : !Timers.ready ? "Alarms are still loading."
        : Timers.active ? "Finish or reset the focus timer first." : ""

    function reset() {
        if (busy || confirming || resetBlocked)
            return;
        if (!managed) {
            _restoreIcons();
            Settings.reset();
            Wallpaper.reset();
            Timers.resetPreferences();
            return;
        }
        _request("reset", () => "", "resetError");
    }

    // KDE keeps the app icon theme; this puts back the one from before our first change.
    function _restoreIcons() {
        Quickshell.execDetached(["python3", Quickshell.shellDir + "/../../scripts/settings-apps.py", "restore-icon-theme"]);
    }

    function _finish() {
        if (_exit === null || _output === null)
            return;
        const action = request;
        let result;
        try { result = JSON.parse(_output); }
        catch (e) { result = { error: _output.trim() || "The settings helper did not return a result." }; }
        const failed = _exit !== 0 || !!result.error;
        if (action === "appearance") // edits still waiting run on top of what is saved now
            _lookEdits = _lookEdits.slice(_editCount);
        if (failed)
            root[errorKey] = result.error || "The settings helper failed.";
        else
            _saved(action, result);
        if (action === "appearance")
            _showLook(null);
        if (action === "keep" || action === "revert")
            ticket = "";
        request = "";
        if (["displays", "keep", "revert", "reset"].includes(action))
            refreshMonitors();
        _startNext();
    }

    function _saved(action, result) {
        const save = (path, value) => {
            if (!Settings.set(path, value))
                root[errorKey] = "The change is active but could not be saved.";
        };
        switch (action) {
        case "displays":
            deadline = result.deadline * 1000;
            secondsLeft = Math.max(0, Math.ceil((deadline - Date.now()) / 1000));
            ticket = result.ticket;
            break;
        case "keep":
            save("displays.overrides", candidate.monitors);
            if (candidate.primary)
                save("displays.primaryScreen", candidate.primary);
            break;
        case "input": save("input.overrides", candidate); break;
        case "idle": save("idle.overrides", candidate); break;
        case "shortcuts":
            save("shortcuts.overrides", candidate.overrides);
            save("workspaces.enabled", candidate.workspaces.enabled);
            save("workspaces.rules", candidate.workspaces.rules);
            break;
        case "appearance":
            windowMetrics = result.windows ?? windowMetrics;
            if (!_saveLook(candidate))
                root[errorKey] = "The change is active but could not be saved.";
            break;
        case "accessibility":
            for (const key in candidate)
                save("accessibility." + key, candidate[key]);
            break;
        case "reset":
            _lookEdits = [];
            _restoreIcons();
            Settings.reset();
            Wallpaper.reset();
            Timers.resetPreferences();
            session.running = true;
            break;
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: root.confirming
        onTriggered: {
            root.secondsLeft = Math.max(0, Math.ceil((root.deadline - Date.now()) / 1000));
            if (!root.secondsLeft)
                root.revert();
        }
    }

    Timer {
        id: monitorDebounce
        interval: 150
        onTriggered: root.refreshMonitors()
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!root.managed)
                return;
            if (["monitoradded", "monitoraddedv2", "monitorremoved", "configreloaded"].includes(event.name))
                monitorDebounce.restart();
            if (event.name === "configreloaded" && root.pointerDevices)
                root.refreshPointerDevices();
            // Hyprland loads and unloads plugins after a reload, and then reloads once more.
            if (event.name === "configreloaded" && root._glass)
                lensQuery.running = true;
        }
    }

    // Panels get their thin fill only while the glass plugin is really there.
    readonly property bool _glass: managed && Theme.ready && !!Theme.t.glass
    on_GlassChanged: {
        Theme.lensLoaded = false;
        if (_glass)
            lensQuery.running = true;
    }
    Process {
        id: lensQuery
        command: ["hyprctl", "-j", "plugin", "list"]
        stdout: StdioCollector {
            onStreamFinished: Theme.lensLoaded = root._glass && /"name": *"hyprglass"/i.test(text)
        }
    }

    Process {
        id: monitorQuery
        command: ["hyprctl", "monitors", "all", "-j"]
        onRunningChanged: {
            if (!running && root._monitorRefreshQueued) {
                root._monitorRefreshQueued = false;
                Qt.callLater(root.refreshMonitors);
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                root.monitorsLoading = false;
                let found;
                try {
                    found = JSON.parse(text).filter(m => m.name !== "FALLBACK" && !m.name.startsWith("HEADLESS-"));
                } catch (e) {
                    root.monitorsError = "Could not read the connected screens.";
                    return;
                }
                root.monitorsError = "";
                // The helper undoes a trial when a cable changes; end the countdown with it.
                const names = list => list.map(m => m.name).sort().join();
                const replugged = root.confirming && names(found) !== names(root.monitors);
                root.monitors = found;
                if (replugged)
                    root.revert();
            }
        }
    }

    Process {
        id: deviceQuery
        // Not "session": that one takes back a display trial that still waits for Keep.
        command: ["python3", root.helper, "pointers"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.pointerDevices = JSON.parse(text).pointers ?? root.pointerDevices ?? [];
                } catch (e) {
                    root.pointerDevices = root.pointerDevices ?? [];
                }
            }
        }
    }

    Process {
        id: session
        command: ["python3", root.helper, "session"]
        running: root.managed
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const result = JSON.parse(text);
                    if (result.error) {
                        root.idleError = result.error;
                    } else {
                        root.idleDefaults = result.idle;
                        root.inputDefaults = result.input;
                        root.windowMetrics = result.windows;
                    }
                } catch (e) {
                    root.idleError = "Could not read the default input and idle settings.";
                }
            }
        }
    }

    Process {
        id: worker
        stdout: StdioCollector {
            onStreamFinished: {
                root._output = text;
                root._finish();
            }
        }
        onExited: code => {
            root._exit = code;
            root._finish();
        }
    }
}
