import QtQuick
import QtQuick.Layouts
import qs.services

// Screen arrangement and per-screen options. Edits collect in a draft until Apply, which starts
// the 15 s Keep/Revert trial. Geometry is in logical (scaled, rotated) pixels, top-left at 0x0.
ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16
    property var guard: null // the window's leave-page guard
    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool canEdit: SettingsSystem.managed && Settings.ready && !SettingsSystem.confirming && SettingsSystem.request !== "displays"
    readonly property var scales: [1, 1.25, 1.5, 2] // what the helper accepts
    readonly property var monitors: SettingsSystem.monitors
    readonly property var names: monitors.map(m => m.name)
    readonly property string outputs: names.slice().sort().join()
    readonly property bool ready: SettingsSystem.monitorsError === "" && monitors.length > 0
    readonly property var saved: SettingsSystem.confirming
        ? (SettingsSystem.candidate.monitors ?? {}) : Settings.monitorOverrides

    // What the compositor runs now, in the draft's shape.
    readonly property var base: {
        const screens = {};
        for (const monitor of monitors)
            screens[monitor.name] = screenState(monitor);
        const state = { outputs, primary: Config.primaryScreen, screens };
        write(state, canvas.normalise(rects(state)));
        return state;
    }
    // Unapplied edits; null while there are none. It only counts for the screens it was made with.
    property var draft: null
    readonly property var shown: draft?.outputs === outputs ? draft : base
    readonly property bool dirty: draft?.outputs === outputs
    property string notice: ""

    readonly property var active: names.filter(name => isActive(shown.screens[name]))
    readonly property string primary: active.includes(shown.primary) ? shown.primary : (active[0] ?? "")
    property string pickedName: ""
    readonly property string selectedName: names.includes(pickedName) ? pickedName : primary
    readonly property var selectedMonitor: monitors.find(m => m.name === selectedName) ?? null
    readonly property var current: shown.screens[selectedName]
        ?? ({ disabled: true, mirror: "", mode: "", scale: 1, transform: 0, vrr: false })
    readonly property bool lone: names.length === 1
    readonly property bool lastActive: active.length === 1 && active[0] === selectedName
    readonly property var modes: modesOf(selectedMonitor, current.mode)

    Component.onCompleted: SettingsSystem.refreshMonitors()

    function discard() {
        draft = null;
    }

    // An applied draft is no longer something to lose; it counts again if Apply fails.
    readonly property bool unsaved: dirty && SettingsSystem.request !== "displays"
    onUnsavedChanged: unsaved ? guard?.registerDirtyDraft(root, discard) : guard?.clearDirtyDraft(root)
    Component.onDestruction: guard?.clearDirtyDraft(root)

    onOutputsChanged: {
        if (draft) {
            draft = null;
            notice = "A screen was connected or disconnected, so unapplied changes were discarded.";
        }
    }

    Connections {
        target: SettingsSystem
        function onConfirmingChanged() {
            if (SettingsSystem.confirming)
                root.draft = null;
        }
    }

    function isActive(screen) {
        return !!screen && !screen.disabled && !screen.mirror;
    }

    // "WxH@R" strings; `current` is included even when the screen does not list it.
    function modesOf(monitor, current) {
        const list = Array.from(new Set((monitor?.availableModes ?? []).map(mode => mode.replace(/Hz$/, ""))));
        if (current && !list.includes(current))
            list.unshift(current);
        return list;
    }

    function resolutionOf(mode) {
        return mode.split("@")[0];
    }

    function rateOf(mode) {
        return Number(mode.split("@")[1]);
    }

    function nearestRate(list, rate) {
        return list.reduce((best, mode) => !best || Math.abs(rateOf(mode) - rate) < Math.abs(rateOf(best) - rate) ? mode : best, "");
    }

    function screenState(monitor) {
        const own = saved[monitor.name] ?? {};
        const off = !!monitor.disabled;
        // hyprctl names the mirrored screen by id; a screen that is off reports no usable values.
        const source = monitors.find(m => String(m.id) === String(monitor.mirrorOf) || m.name === monitor.mirrorOf);
        const available = modesOf(monitor, "");
        const resolution = `${monitor.width}x${monitor.height}`;
        let mode = off ? own.mode : nearestRate(available.filter(m => resolutionOf(m) === resolution), monitor.refreshRate);
        if (!mode)
            mode = off && available.length ? available[0]
                : `${resolution}@${Number(monitor.refreshRate).toFixed(2)}`;
        return {
            disabled: off,
            mirror: off ? "" : (source?.name ?? ""),
            mode,
            scale: off ? (own.scale ?? 1) : Number(Number(monitor.scale).toFixed(4)),
            transform: off ? (own.transform ?? 0) : monitor.transform,
            vrr: own.vrr ?? !!monitor.vrr,
            x: monitor.x,
            y: monitor.y
        };
    }

    function logicalSize(screen) {
        const [width, height] = resolutionOf(screen.mode).split("x").map(Number);
        const turned = screen.transform % 2 === 1;
        return { w: Math.round((turned ? height : width) / screen.scale), h: Math.round((turned ? width : height) / screen.scale) };
    }

    // The screens placed in the layout; mirrored and off screens have no place of their own.
    function rects(state) {
        return names.filter(name => isActive(state.screens[name])).map(name => Object.assign(
            { name, x: state.screens[name].x, y: state.screens[name].y }, logicalSize(state.screens[name])));
    }

    function write(state, list) {
        for (const name in state.screens) {
            const rect = list.find(r => r.name === name);
            state.screens[name].x = rect?.x ?? 0;
            state.screens[name].y = rect?.y ?? 0;
        }
    }

    function commit(next, list) {
        write(next, list);
        const same = next.primary === base.primary && JSON.stringify(next.screens) === JSON.stringify(base.screens);
        draft = same ? null : next;
        notice = "";
    }

    function copy() {
        return JSON.parse(JSON.stringify(shown));
    }

    // Changes one screen's options, then re-packs the layout around it.
    function change(name, edit) {
        if (!canEdit || !shown.screens[name])
            return;
        const next = copy();
        const before = rects(next);
        edit(next.screens[name]);
        for (const other in next.screens) {
            const screen = next.screens[other];
            if (screen.mirror && !isActive(next.screens[screen.mirror]))
                screen.mirror = "";
        }
        const after = rects(next);
        const old = before.find(r => r.name === name);
        const resized = after.find(r => r.name === name);
        // Screens right of or below a resized one move with that edge.
        if (old && resized) {
            for (const rect of after) {
                const was = before.find(r => r.name === rect.name);
                if (rect === resized || !was)
                    continue;
                if (was.x >= old.x + old.w)
                    rect.x += resized.w - old.w;
                if (was.y >= old.y + old.h)
                    rect.y += resized.h - old.h;
            }
        }
        const kept = after.filter(r => before.some(b => b.name === r.name))
            .sort((a, b) => (b.name === name) - (a.name === name) || a.x - b.x || a.y - b.y);
        // A screen coming back goes to the right of the others.
        for (const rect of after.filter(r => !kept.includes(r))) {
            rect.x = Math.max(0, ...kept.map(r => r.x + r.w));
            rect.y = kept.length ? Math.min(...kept.map(r => r.y)) : 0;
            kept.push(rect);
        }
        commit(next, canvas.normalise(canvas.pack(kept)));
    }

    function move(name, x, y) {
        if (!canEdit)
            return;
        const next = copy();
        const list = rects(next);
        const moving = list.find(r => r.name === name);
        if (!moving)
            return;
        const others = canvas.pack(list.filter(r => r !== moving));
        const spot = canvas.place(moving, others, x, y);
        commit(next, canvas.normalise(others.concat([Object.assign({}, moving, spot)])));
    }

    function makePrimary(name) {
        if (!canEdit)
            return;
        const next = copy();
        next.primary = name;
        commit(next, rects(next));
    }

    // The complete displays.overrides object; entries of disconnected screens stay as they are.
    function overrides() {
        const result = Object.assign({}, Settings.monitorOverrides);
        for (const name of names) {
            const screen = shown.screens[name];
            const was = base.screens[name];
            const entry = Object.assign({}, result[name]);
            const returning = was.disabled && !screen.disabled;
            const keep = (key, valid) => {
                if (valid && (entry[key] !== undefined || returning || screen[key] !== was[key]))
                    entry[key] = screen[key];
            };
            keep("mode", /^\d{3,5}x\d{3,5}@\d{2,3}(\.\d{1,3})?$/.test(screen.mode));
            keep("scale", scales.includes(screen.scale));
            keep("transform", screen.transform >= 0 && screen.transform <= 3);
            keep("vrr", true);
            // With one screen connected, the saved docked arrangement is not touched.
            if (!lone) {
                delete entry.disabled;
                delete entry.mirror;
                delete entry.position;
                if (screen.disabled)
                    entry.disabled = true;
                else if (screen.mirror)
                    entry.mirror = screen.mirror;
                else
                    entry.position = `${screen.x}x${screen.y}`;
            }
            if (Object.keys(entry).length)
                result[name] = entry;
        }
        return result;
    }

    function apply() {
        if (!canEdit || !dirty)
            return;
        // A preferred screen that is off or mirroring hands over to the one shown as primary.
        const preferred = names.includes(shown.primary) ? primary : shown.primary;
        notice = "";
        SettingsSystem.previewDisplays(overrides(), preferred);
    }

    Rectangle {
        Layout.fillWidth: true
        visible: SettingsSystem.confirming
        implicitHeight: confirmRow.implicitHeight + 2 * (root.metrics.shortcutBannerPadY ?? 8)
        radius: Theme.radius.control ?? 8
        color: Theme.c(root.metrics.warningFill)
        border.width: Theme.hairlineWidth
        border.color: Theme.c(root.metrics.warningBorder)
        Accessible.role: Accessible.AlertMessage
        Accessible.name: `Keep display changes? Reverting in ${SettingsSystem.secondsLeft} seconds`

        RowLayout {
            id: confirmRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: root.metrics.shortcutBannerPadX ?? 12
            anchors.rightMargin: anchors.leftMargin
            spacing: root.metrics.controlGap ?? 8

            Icon {
                name: "warning"
                size: Theme.iconSizes.menu ?? 16
                fill: 1
                color: Theme.color.warning
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    text: "Keep display changes?"
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                }

                Text {
                    Layout.fillWidth: true
                    text: `Reverting in ${SettingsSystem.secondsLeft} s`
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.features: ({ "tnum": 1 })
                }
            }

            SettingsAction {
                text: "Revert"
                enabled: !SettingsSystem.busy
                onClicked: SettingsSystem.revert()
            }

            SettingsAction {
                text: "Keep changes"
                variant: "primary"
                enabled: !SettingsSystem.busy && SettingsSystem.secondsLeft > 0
                onClicked: SettingsSystem.keep()
            }
        }
    }

    SettingsWarning { message: !SettingsSystem.managed ? SettingsSystem.managedReason : "" }
    SettingsError { message: SettingsSystem.displayError }
    SettingsWarning { message: root.notice }

    SettingsSection {
        title: "Displays"
        visible: !SettingsSystem.managed
        SettingsRow {
            divider: false
            label: "Managed by your Hyprland config"
            note: "Change your monitor rules in ~/.config/hypr"
        }
    }

    SettingsSection {
        title: "Connected displays"
        visible: SettingsSystem.managed && !root.ready && SettingsSystem.monitorsError === ""
        SettingsRow {
            label: SettingsSystem.monitorsLoading ? "Detecting displays…" : "No displays detected"
            note: SettingsSystem.monitorsLoading ? "" : "Refresh to query connected monitors"
            divider: false
            SettingsAction {
                text: "Refresh"
                visible: !SettingsSystem.monitorsLoading
                onClicked: SettingsSystem.refreshMonitors()
            }
        }
    }

    SettingsError { message: SettingsSystem.monitorsError }
    SettingsAction {
        text: "Retry"
        iconName: "refresh"
        visible: SettingsSystem.monitorsError !== ""
        onClicked: SettingsSystem.refreshMonitors()
    }

    SettingsDisplayCanvas {
        id: canvas
        Layout.fillWidth: true
        visible: root.ready
        names: root.names
        placed: {
            const result = {};
            for (const rect of root.rects(root.shown)) {
                const mode = root.shown.screens[rect.name].mode;
                result[rect.name] = { x: rect.x, y: rect.y, w: rect.w, h: rect.h,
                    detail: `${root.resolutionOf(mode).replace("x", "×")} · ${root.rateOf(mode)} Hz` };
            }
            return result;
        }
        parked: {
            const result = {};
            for (const name of root.names) {
                const screen = root.shown.screens[name];
                if (!root.isActive(screen))
                    result[name] = screen.disabled ? "Off" : "Mirrors " + screen.mirror;
            }
            return result;
        }
        primary: root.primary
        selectedName: root.selectedName
        editable: root.canEdit
        onPicked: name => root.pickedName = name
        onMoved: (name, x, y) => root.move(name, x, y)
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.ready
        spacing: root.metrics.controlGap ?? 8

        Text {
            Layout.fillWidth: true
            text: SettingsSystem.request === "displays" ? "Applying…"
                : root.dirty ? "Unapplied changes" : "Drag a screen, or select it and use the arrow keys"
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.color.textSecondary
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
        }

        SettingsAction {
            text: "Discard"
            variant: "ghost"
            enabled: root.dirty && root.canEdit
            onClicked: root.discard()
        }

        SettingsAction {
            text: "Apply"
            variant: "primary"
            enabled: root.dirty && root.canEdit
            onClicked: root.apply()
        }
    }

    SettingsSection {
        title: root.selectedName
        uppercaseTitle: false
        visible: root.ready

        SettingsRow {
            label: "On"
            note: root.lone ? "The only connected screen stays on"
                : root.lastActive ? "The last active screen stays on" : (root.selectedMonitor?.description ?? "")
            divider: false
            SettingsSwitch {
                label: root.selectedName + " on"
                enabled: root.canEdit && !root.lone && !root.lastActive
                checked: !root.current.disabled
                onToggled: next => root.change(root.selectedName, screen => {
                    screen.disabled = !next;
                    screen.mirror = "";
                })
            }
        }

        SettingsRow {
            label: "Resolution"
            SettingsChoice {
                label: root.selectedName + " resolution"
                enabled: root.canEdit && !root.current.disabled
                model: Array.from(new Set(root.modes.map(root.resolutionOf)),
                    value => ({ label: value.replace("x", "×"), value }))
                selectedValue: root.resolutionOf(root.current.mode)
                onSelected: next => root.change(root.selectedName, screen => {
                    screen.mode = root.nearestRate(root.modes.filter(m => root.resolutionOf(m) === next), root.rateOf(screen.mode));
                })
            }
        }

        SettingsRow {
            label: "Refresh rate"
            SettingsChoice {
                label: root.selectedName + " refresh rate"
                enabled: root.canEdit && !root.current.disabled
                model: root.modes.filter(m => root.resolutionOf(m) === root.resolutionOf(root.current.mode))
                    .map(value => ({ label: root.rateOf(value) + " Hz", value }))
                selectedValue: root.current.mode
                onSelected: next => root.change(root.selectedName, screen => screen.mode = next)
            }
        }

        SettingsRow {
            label: "Scale"
            SettingsChoice {
                label: root.selectedName + " scale"
                valueSuffix: "×"
                enabled: root.canEdit && !root.current.disabled
                model: root.scales.map(value => ({ label: value + "×", value }))
                selectedValue: root.current.scale
                onSelected: next => root.change(root.selectedName, screen => screen.scale = next)
            }
        }

        SettingsRow {
            label: "Rotation"
            SettingsChoice {
                label: root.selectedName + " rotation"
                enabled: root.canEdit && !root.current.disabled
                model: [0, 90, 180, 270].map((degrees, value) => ({ label: degrees + "°", value }))
                selectedValue: root.current.transform
                onSelected: next => root.change(root.selectedName, screen => screen.transform = next)
            }
        }

        SettingsRow {
            label: "Mirror"
            note: root.lastActive && !root.lone ? "The last active screen cannot mirror another" : ""
            SettingsChoice {
                label: root.selectedName + " mirrors"
                enabled: root.canEdit && !root.current.disabled && !root.lastActive && !root.lone
                model: [{ label: "None", value: "" }].concat(root.active.filter(name => name !== root.selectedName)
                    .map(value => ({ label: value, value })))
                selectedValue: root.current.mirror
                onSelected: next => root.change(root.selectedName, screen => screen.mirror = next)
            }
        }

        SettingsRow {
            label: "Variable refresh rate"
            note: root.selectedMonitor?.hardwareDetails?.vrrCapable === false ? "Not supported by this screen" : ""
            SettingsSwitch {
                label: root.selectedName + " variable refresh rate"
                enabled: root.canEdit && !root.current.disabled
                    && (root.current.vrr || root.selectedMonitor?.hardwareDetails?.vrrCapable !== false)
                checked: root.current.vrr
                onToggled: next => root.change(root.selectedName, screen => screen.vrr = next)
            }
        }

        SettingsRow {
            label: "Primary screen"
            note: "Default screen for shell widgets and panels"
            SettingsAction {
                text: root.primary === root.selectedName ? "Primary" : "Make primary"
                enabled: root.canEdit && root.primary !== root.selectedName && root.isActive(root.current)
                onClicked: root.makePrimary(root.selectedName)
            }
        }
    }
}
