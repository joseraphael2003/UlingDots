import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16
    property var bindings: []
    property string errorMessage: ""
    property var targetWindow: null
    // Default key string of the row waiting for a new combination ("" = not recording).
    property string recordingKey: ""
    property string warningMessage: ""
    readonly property bool canEdit: SettingsSystem.managed && Settings.ready && !SettingsSystem.busy && !SettingsSystem.confirming
    readonly property var keyNames: ({
        "super": "Super", "super_l": "Super L", "super_r": "Super R",
        "shift": "Shift", "shift_l": "Shift L", "shift_r": "Shift R",
        "ctrl": "Ctrl", "control": "Ctrl", "control_l": "Ctrl L", "control_r": "Ctrl R",
        "alt": "Alt", "alt_l": "Alt L", "alt_r": "Alt R",
        "return": "Enter", "kp_enter": "Enter", "escape": "Esc",
        "left": "Left", "right": "Right", "up": "Up", "down": "Down",
        "prior": "PgUp", "page_up": "PgUp", "next": "PgDn", "page_down": "PgDn",
        "mouse:272": "Left drag", "mouse:273": "Right drag",
        "mouse_down": "Scroll down", "mouse_up": "Scroll up",
        "comma": ",", "period": ".", "minus": "-", "equal": "=", "slash": "/",
        "space": "Space", "tab": "Tab", "print": "Print",
        "xf86audioraisevolume": "Vol Up", "xf86audiolowervolume": "Vol Down",
        "xf86audiomute": "Mute", "xf86audiomicmute": "Mic Mute",
        "xf86audionext": "Next Track", "xf86audioprev": "Prev Track",
        "xf86audioplay": "Play", "xf86audiopause": "Pause", "xf86audiostop": "Stop",
        "xf86audiorewind": "Rewind", "xf86audioforward": "Forward",
        "xf86monbrightnessup": "Brightness Up", "xf86monbrightnessdown": "Brightness Down",
        "backspace": "Backspace", "delete": "Delete", "insert": "Insert", "home": "Home", "end": "End", "pause": "Pause",
        "backslash": "\\", "bracketleft": "[", "bracketright": "]", "semicolon": ";", "apostrophe": "'", "grave": "`"
    })

    function normalizeKey(raw) {
        const key = String(raw).trim();
        const known = keyNames[key.toLowerCase()];
        if (known !== undefined)
            return known;
        if (/^xf86/i.test(key))
            return key.replace(/^xf86/i, "").replace(/([a-z])([A-Z])/g, "$1 $2");
        return key;
    }

    function keyTokens(keys) {
        return String(keys || "").split(/\s*\+\s*/).filter(k => k.length > 0).map(normalizeKey);
    }

    function formatKeys(keys) {
        return keyTokens(keys).join(" + ");
    }

    // The keys a row currently answers to: its override when there is one ("" = unbound), else its default.
    function effectiveKeysFor(defaultKeys) {
        const overrides = Settings.shortcutOverrides;
        return Object.prototype.hasOwnProperty.call(overrides, defaultKeys) ? overrides[defaultKeys] : defaultKeys;
    }

    function isOverridden(defaultKeys) {
        return Settings.canonicalKey(effectiveKeysFor(defaultKeys)) !== Settings.canonicalKey(defaultKeys);
    }

    // Description of another shortcut that already uses `candidate`, or "".
    // Skips the sleeping workspaces group when workspaces are turned off.
    function findConflict(defaultKeys, candidate) {
        const wanted = Settings.canonicalKey(candidate);
        for (const bind of bindings) {
            if (bind.keys === defaultKeys)
                continue;
            if (!Settings.workspacesEnabled && bind.group === "workspaces")
                continue;
            const eff = effectiveKeysFor(bind.keys);
            if (eff && Settings.canonicalKey(eff) === wanted)
                return bind.description;
        }
        return "";
    }

    readonly property var shiftedSymbols: ({
        [Qt.Key_Exclam]: "1", [Qt.Key_At]: "2", [Qt.Key_NumberSign]: "3", [Qt.Key_Dollar]: "4", [Qt.Key_Percent]: "5",
        [Qt.Key_AsciiCircum]: "6", [Qt.Key_Ampersand]: "7", [Qt.Key_Asterisk]: "8", [Qt.Key_ParenLeft]: "9",
        [Qt.Key_ParenRight]: "0", [Qt.Key_Underscore]: "minus", [Qt.Key_Plus]: "equal", [Qt.Key_BraceLeft]: "bracketleft",
        [Qt.Key_BraceRight]: "bracketright", [Qt.Key_Bar]: "backslash", [Qt.Key_Colon]: "semicolon",
        [Qt.Key_QuoteDbl]: "apostrophe", [Qt.Key_Less]: "comma", [Qt.Key_Greater]: "period", [Qt.Key_Question]: "slash",
        [Qt.Key_AsciiTilde]: "grave"
    })
    readonly property var namedKeys: ({
        [Qt.Key_Return]: "Return", [Qt.Key_Enter]: "Return", [Qt.Key_Tab]: "Tab", [Qt.Key_Backtab]: "Tab",
        [Qt.Key_Space]: "space", [Qt.Key_Backspace]: "BackSpace", [Qt.Key_Delete]: "Delete", [Qt.Key_Insert]: "Insert",
        [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_PageUp]: "Prior", [Qt.Key_PageDown]: "Next",
        [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down",
        [Qt.Key_Comma]: "comma", [Qt.Key_Period]: "period", [Qt.Key_Minus]: "minus", [Qt.Key_Equal]: "equal",
        [Qt.Key_Slash]: "slash", [Qt.Key_Backslash]: "backslash", [Qt.Key_BracketLeft]: "bracketleft",
        [Qt.Key_BracketRight]: "bracketright", [Qt.Key_Semicolon]: "semicolon", [Qt.Key_Apostrophe]: "apostrophe",
        [Qt.Key_QuoteLeft]: "grave", [Qt.Key_Print]: "Print", [Qt.Key_Pause]: "Pause", [Qt.Key_Escape]: "Escape"
    })
    // Keys that are fine without a modifier: they never type text anywhere.
    readonly property var standaloneKeys: ({
        [Qt.Key_VolumeUp]: "XF86AudioRaiseVolume", [Qt.Key_VolumeDown]: "XF86AudioLowerVolume",
        [Qt.Key_VolumeMute]: "XF86AudioMute", [Qt.Key_MediaPlay]: "XF86AudioPlay", [Qt.Key_MediaPause]: "XF86AudioPause",
        [Qt.Key_MediaTogglePlayPause]: "XF86AudioPlay", [Qt.Key_MediaStop]: "XF86AudioStop",
        [Qt.Key_MediaNext]: "XF86AudioNext", [Qt.Key_MediaPrevious]: "XF86AudioPrev",
        [Qt.Key_MonBrightnessUp]: "XF86MonBrightnessUp", [Qt.Key_MonBrightnessDown]: "XF86MonBrightnessDown",
        [Qt.Key_MicMute]: "XF86AudioMicMute"
    })
    readonly property var modifierKeys: [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_Super_L,
        Qt.Key_Super_R, Qt.Key_Hyper_L, Qt.Key_Hyper_R, Qt.Key_CapsLock, Qt.Key_NumLock, Qt.Key_ScrollLock]

    // Qt key event -> Hyprland key string, or { cancel } / { ignore } / { invalid: reason }.
    function qtEventToHyprKey(event) {
        const key = event.key;
        if (modifierKeys.includes(key))
            return { ignore: true };
        const mods = [];
        if (event.modifiers & Qt.MetaModifier)
            mods.push("SUPER");
        if (event.modifiers & Qt.ControlModifier)
            mods.push("CTRL");
        if (event.modifiers & Qt.AltModifier)
            mods.push("ALT");
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        if (key === Qt.Key_Escape && !mods.length && !shift)
            return { cancel: true };
        let name = "";
        let standalone = false;
        if (shift && shiftedSymbols[key] !== undefined)
            name = shiftedSymbols[key];
        else if (standaloneKeys[key] !== undefined)
            name = standaloneKeys[key], standalone = true;
        else if (key >= Qt.Key_A && key <= Qt.Key_Z)
            name = String.fromCharCode(key);
        else if (key >= Qt.Key_0 && key <= Qt.Key_9)
            name = String.fromCharCode(key);
        else if (key >= Qt.Key_F1 && key <= Qt.Key_F35)
            name = "F" + (key - Qt.Key_F1 + 1), standalone = true;
        else if (namedKeys[key] !== undefined)
            name = namedKeys[key], standalone = key === Qt.Key_Print;
        if (!name)
            return { invalid: "That key can't be used for a shortcut." };
        if (!mods.length && !standalone)
            return { invalid: "Add Super, Ctrl or Alt to that key." };
        if (shift)
            mods.push("SHIFT");
        return { keys: mods.concat([name]).join(" + ") };
    }

    function startRecording(defaultKeys) {
        if (!canEdit)
            return;
        warningMessage = "";
        recordingKey = defaultKeys;
        forceActiveFocus();
    }

    function stopRecording() {
        recordingKey = "";
        warningMessage = "";
    }

    function save(next) {
        warningMessage = "";
        SettingsSystem.applyShortcuts(next);
    }

    function applyRebind(defaultKeys, newKeys) {
        recordingKey = "";
        if (Settings.canonicalKey(newKeys) === Settings.canonicalKey(effectiveKeysFor(defaultKeys)))
            return;
        const conflict = findConflict(defaultKeys, newKeys);
        if (conflict) {
            warningMessage = formatKeys(newKeys) + " is already used by " + conflict + ". Nothing was changed.";
            return;
        }
        const next = Object.assign({}, Settings.shortcutOverrides);
        if (Settings.canonicalKey(newKeys) === Settings.canonicalKey(defaultKeys))
            delete next[defaultKeys];
        else
            next[defaultKeys] = newKeys;
        save(next);
    }

    function applyReset(defaultKeys) {
        recordingKey = "";
        const conflict = findConflict(defaultKeys, defaultKeys);
        if (conflict) {
            warningMessage = formatKeys(defaultKeys) + " is now used by " + conflict + ". Nothing was changed.";
            return;
        }
        const next = Object.assign({}, Settings.shortcutOverrides);
        delete next[defaultKeys];
        save(next);
    }

    function applyUnbind(defaultKeys) {
        recordingKey = "";
        save(Object.assign({}, Settings.shortcutOverrides, { [defaultKeys]: "" }));
    }

    readonly property var matches: {
        const query = search.text.trim().toLowerCase();
        if (!query)
            return bindings;
        return bindings.filter(row => {
            const eff = effectiveKeysFor(row.keys);
            return (row.keys + " " + keyTokens(row.keys).join(" ") + " " + eff + " " + keyTokens(eff).join(" ") + " " + row.description)
                .toLowerCase().includes(query);
        });
    }

    ShortcutInhibitor {
        window: root.targetWindow
        enabled: root.recordingKey !== "" && root.targetWindow !== null
        onCancelled: root.stopRecording()
    }

    Keys.onPressed: event => {
        if (!recordingKey)
            return;
        event.accepted = true;
        if (event.isAutoRepeat)
            return;
        const result = qtEventToHyprKey(event);
        if (result.ignore)
            return;
        if (result.cancel) {
            stopRecording();
        } else if (result.invalid) {
            warningMessage = result.invalid;
        } else {
            applyRebind(recordingKey, result.keys);
        }
    }

    Keys.onReleased: event => {
        if (recordingKey)
            event.accepted = true;
    }

    onActiveFocusChanged: {
        if (!activeFocus && recordingKey)
            stopRecording();
    }

    SettingsWarning { message: !SettingsSystem.managed ? SettingsSystem.managedReason : "" }

    SettingsField {
        id: search
        Layout.fillWidth: true
        fieldName: "Search shortcuts"
        placeholderText: "Search shortcuts"
        iconName: "search"
        clearable: true
    }

    SettingsWarning { message: root.warningMessage }

    SettingsError { message: root.errorMessage || SettingsSystem.shortcutsError }

    SettingsSection {
        title: "Shortcuts"
        SettingsRow {
            divider: false
            visible: root.matches.length === 0
            label: reader.running ? "Reading shortcuts…" : "No matching shortcuts"
        }
        Repeater {
            model: root.matches
            delegate: SettingsShortcutRow {
                id: shortcutRow
                required property var modelData
                required property int index
                readonly property string effective: root.effectiveKeysFor(modelData.keys)
                divider: index > 0
                description: modelData.description
                effectiveTokens: root.keyTokens(effective)
                defaultDisplay: root.formatKeys(modelData.keys)
                locked: modelData.locked === true
                sleeping: !Settings.workspacesEnabled && modelData.group === "workspaces"
                overridden: root.isOverridden(modelData.keys)
                unbound: effective === ""
                recording: root.recordingKey === modelData.keys
                canEdit: root.canEdit
                onToggleRecord: {
                    if (root.recordingKey === modelData.keys)
                        root.stopRecording();
                    else
                        root.startRecording(modelData.keys);
                }
                onCancelRecord: root.stopRecording()
                onResetClicked: root.applyReset(modelData.keys)
                onUnbindClicked: root.applyUnbind(modelData.keys)
            }
        }
    }

    Process {
        id: reader
        command: ["python3", Quickshell.shellDir + "/../../scripts/settings-shortcuts.py"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.bindings = JSON.parse(text); }
                catch (e) { root.errorMessage = "Could not read the shortcut definitions."; }
            }
        }
        onExited: code => {
            if (code !== 0)
                root.errorMessage = "Could not read the shortcut definitions.";
        }
    }
}
