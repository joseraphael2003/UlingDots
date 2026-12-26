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
    property var pointerDevices: [] // { name: base name, label }
    property string inputError: ""
    property string displayError: ""
    property string idleError: ""
    property string resetError: ""
    property string shortcutsError: ""
    property string appearanceError: ""
    property string accessibilityError: ""
    property int secondsLeft: 0
    property string ticket: ""
    property string request: ""
    property string errorKey: ""
    property var candidate: ({})
    property double deadline: 0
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

    function _savedValue(action) {
        switch (action) {
        case "input": return Settings.inputOverrides;
        case "idle": return Settings.idleOverrides;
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
        root[errorKey] = "";
        _exit = null;
        _output = null;
        request = entry.action;
        worker.command = ["python3", helper, entry.action, typeof next === "string" ? next : JSON.stringify(next)];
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
        _request("shortcuts", () => next, "shortcutsError");
    }

    function applyAccent(presetId) {
        if (!managed) {
            appearanceError = "";
            if (!Settings.set("appearance.accent", presetId))
                appearanceError = "The change is active but could not be saved.";
            return;
        }
        _request("appearance", () => ({ accent: presetId }), "appearanceError");
    }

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
            Settings.reset();
            Wallpaper.reset();
            Timers.resetPreferences();
            return;
        }
        _request("reset", () => "", "resetError");
    }

    function _finish() {
        if (_exit === null || _output === null)
            return;
        const action = request;
        let result;
        try { result = JSON.parse(_output); }
        catch (e) { result = { error: _output.trim() || "The settings helper did not return a result." }; }
        const failed = _exit !== 0 || !!result.error;
        if (failed)
            root[errorKey] = result.error || "The settings helper failed.";
        else
            _saved(action, result);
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
        case "shortcuts": save("shortcuts.overrides", candidate); break;
        case "appearance": save("appearance.accent", candidate.accent); break;
        case "accessibility":
            for (const key in candidate)
                save("accessibility." + key, candidate[key]);
            break;
        case "reset":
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
            if (event.name === "configreloaded")
                root.refreshPointerDevices();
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
        command: ["hyprctl", "devices", "-j"]
        running: root.managed
        stdout: StdioCollector {
            onStreamFinished: {
                let mice;
                try { mice = JSON.parse(text).mice; } catch (e) { return; }
                const names = new Set(mice.map(m => m.name)
                    .filter(name => !name.startsWith("ydotoold-virtual") && !/-consumer-control(-\d+)?$/.test(name))
                    .map(name => name.replace(/-\d+$/, "")));
                root.pointerDevices = Array.from(names, name => ({
                    name,
                    label: name.replace(/^[0-9a-z]+:[0-9a-z-]+:[0-9a-z]+-/, "").replace(/[-/_]+/g, " ")
                        .replace(/\b[a-z]/g, letter => letter.toUpperCase())
                }));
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
