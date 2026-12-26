import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services

ColumnLayout {
    id: root

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property string aboutHelper: Quickshell.shellDir + "/../../scripts/settings-about.py"
    readonly property string resetConfirmNote: "Resets shell, input, display, power, appearance, notification, accessibility and focus preferences and the wallpaper; keeps alarms, networks, sound, default apps and system time."

    property bool confirmingReset: false
    property bool loading: true
    property string loadError: ""
    property string copyStatus: ""
    property var info: null
    property var _aboutExit: null
    property var _aboutOut: null

    spacing: metrics.sectionGap ?? 16

    Component.onCompleted: loadInfo()

    function loadInfo() {
        if (aboutProc.running)
            return;
        loading = true;
        loadError = "";
        _aboutExit = null;
        _aboutOut = null;
        aboutProc.running = true;
    }

    function _finishAbout() {
        if (_aboutExit === null || _aboutOut === null)
            return;
        const code = _aboutExit;
        const out = _aboutOut;
        _aboutExit = null;
        _aboutOut = null;
        loading = false;
        if (code !== 0) {
            loadError = "Could not load system information.";
            return;
        }
        try {
            const parsed = JSON.parse(out);
            if (!parsed || typeof parsed !== "object")
                throw new Error("invalid JSON");
            info = parsed;
            loadError = "";
        } catch (e) {
            loadError = "Could not load system information.";
        }
    }

    function copyDiagnostics() {
        if (!info || !info.diagnostics || copyProc.running)
            return;
        copyStatus = "";
        copyProc.stdinEnabled = true;
        copyProc.command = ["wl-copy"];
        copyProc.running = true;
    }

    Process {
        id: aboutProc
        command: ["python3", root.aboutHelper]
        stdout: StdioCollector {
            onStreamFinished: {
                root._aboutOut = text;
                root._finishAbout();
            }
        }
        onExited: code => {
            root._aboutExit = code;
            root._finishAbout();
        }
    }

    Process {
        id: copyProc
        stdinEnabled: true
        onStarted: {
            if (root.info && root.info.diagnostics)
                write(root.info.diagnostics);
            stdinEnabled = false;
        }
        onExited: code => {
            root.copyStatus = code === 0 ? "Copied" : "Copy failed";
            copyStatusTimer.restart();
        }
    }

    Timer {
        id: copyStatusTimer
        interval: 2000
        onTriggered: root.copyStatus = ""
    }

    SettingsError { message: root.loadError }

    SettingsSection {
        title: "System"

        SettingsRow {
            visible: root.loading && !root.info
            divider: false
            label: "Loading system details…"
        }

        SettingsRow {
            visible: !!root.info
            divider: false
            label: "OS"
            SettingsValue { wide: true; text: root.info?.os ?? "Unknown" }
        }

        SettingsRow {
            visible: !!root.info
            label: "Kernel"
            SettingsValue { wide: true; text: root.info?.kernel ?? "Unknown" }
        }

        SettingsRow {
            visible: !!root.info
            label: "CPU"
            SettingsValue { wide: true; text: root.info?.cpu ?? "Unknown" }
        }

        SettingsRow {
            visible: !!root.info
            label: "Memory"
            SettingsValue { wide: true; text: root.info?.ram ?? "Unknown" }
        }

        Repeater {
            model: root.info?.gpus ?? []
            delegate: SettingsRow {
                required property var modelData
                label: "GPU"
                note: modelData.driver && modelData.driver !== "Unknown" ? "Driver: " + modelData.driver : ""
                SettingsValue { wide: true; text: modelData.name }
            }
        }

        Repeater {
            model: root.info?.displays ?? []
            delegate: SettingsRow {
                required property var modelData
                label: "Display · " + modelData.name
                note: modelData.mode
                SettingsValue { wide: true; text: modelData.label }
            }
        }

        SettingsRow {
            visible: !!root.info
            label: "Hyprland"
            SettingsValue { wide: true; text: root.info?.hyprland ?? "Unknown" }
        }

        SettingsRow {
            visible: !!root.info
            label: "Quickshell"
            SettingsValue { wide: true; text: root.info?.quickshell ?? "Unknown" }
        }

        SettingsRow {
            visible: !!root.info
            label: "Disk use"
            SettingsValue { wide: true; text: root.info?.disk ?? "Unknown" }
        }

        SettingsRow {
            visible: !!root.info
            label: "Diagnostics"
            note: root.copyStatus.length > 0 ? root.copyStatus : "Excludes host name, user name, serials, MACs, IPs, SSIDs and home paths"
            SettingsAction {
                text: "Copy diagnostics"
                enabled: !!root.info?.diagnostics && !copyProc.running && !SettingsSystem.confirming
                onClicked: root.copyDiagnostics()
            }
        }
    }

    SettingsSection {
        title: "Maintenance"

        SettingsRow {
            label: "Config folder"
            note: "Open the folder containing settings.json"
            divider: false
            SettingsAction {
                text: "Open config folder"
                onClicked: Settings.openConfigFolder()
            }
        }

        SettingsRow {
            label: "Desktop shell"
            note: "Reload UlingDots without restarting the session"
            SettingsAction {
                text: "Reload shell"
                enabled: Settings.ready && !Settings.saving && !SettingsSystem.busy && !SettingsSystem.confirming
                onClicked: Quickshell.reload(true)
            }
        }

        SettingsRow {
            label: "Reset all settings"
            note: SettingsSystem.resetBlocked.length > 0
                ? SettingsSystem.resetBlocked
                : root.confirmingReset
                    ? root.resetConfirmNote
                    : "Restore default settings and wallpaper"

            SettingsAction {
                text: "Cancel"
                visible: root.confirmingReset && SettingsSystem.resetBlocked.length === 0
                onClicked: {
                    root.confirmingReset = false;
                    resetButton.forceActiveFocus();
                }
            }

            SettingsAction {
                id: resetButton
                text: root.confirmingReset ? "Confirm reset" : "Reset all settings"
                danger: true
                enabled: Settings.ready && !SettingsSystem.busy && !SettingsSystem.confirming && SettingsSystem.resetBlocked.length === 0
                onClicked: {
                    if (root.confirmingReset)
                        SettingsSystem.reset();
                    root.confirmingReset = !root.confirmingReset;
                    forceActiveFocus();
                }
            }
        }
    }

    SettingsError { message: SettingsSystem.resetError }
}
