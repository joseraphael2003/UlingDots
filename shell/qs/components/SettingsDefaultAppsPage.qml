import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services

ColumnLayout {
    id: root

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property string appsHelper: Quickshell.shellDir + "/../../scripts/settings-apps.py"
    readonly property int choiceWidth: (metrics.sliderWidth ?? 200) + (metrics.stepValueWidth ?? 56) + (metrics.controlGap ?? 8)
    readonly property var roles: [
        { id: "browser", label: "Web browser", note: "Links and HTML files" },
        { id: "mail", label: "Mail", note: "mailto: links" },
        { id: "files", label: "Files", note: "Folders and directories" },
        { id: "pdf", label: "PDF viewer", note: "PDF documents" },
        { id: "images", label: "Images", note: "PNG, JPEG, WebP and other common formats" },
        { id: "video", label: "Video", note: "MP4, WebM, MKV and other common formats" },
        { id: "audio", label: "Audio", note: "MP3, OGG, FLAC, WAV and other common formats" },
        { id: "text", label: "Text files", note: "Plain text, Markdown, JSON and scripts" }
    ]

    property var appsData: null
    property bool loading: true
    property bool loaded: false
    property string loadError: ""
    property string setError: ""
    property string settingRole: ""
    property var _listExit: null
    property var _listOut: null
    property var _setExit: null
    property var _setOut: null
    property bool _reloadQueued: false

    spacing: metrics.sectionGap ?? 16

    Component.onCompleted: loadApps()

    function loadApps() {
        if (listProc.running) {
            _reloadQueued = true;
            return;
        }
        loading = true;
        loadError = "";
        _listExit = null;
        _listOut = null;
        listProc.running = true;
    }

    function _finishList() {
        if (_listExit === null || _listOut === null)
            return;
        const code = _listExit;
        const out = _listOut;
        _listExit = null;
        _listOut = null;
        loading = false;
        if (code !== 0) {
            let message = "Could not load default applications.";
            try {
                const parsed = JSON.parse(out);
                if (parsed?.error)
                    message = String(parsed.error);
            } catch (e) {}
            loadError = message;
        } else {
            try {
                const parsed = JSON.parse(out);
                if (!parsed || typeof parsed !== "object" || parsed.error)
                    throw new Error(parsed?.error || "Invalid response from settings-apps.py");
                appsData = parsed;
                loaded = true;
                loadError = "";
            } catch (e) {
                loadError = "Could not load default applications: " + e.message;
            }
        }
        if (_reloadQueued) {
            _reloadQueued = false;
            loadApps();
        }
    }

    function _finishSet() {
        if (_setExit === null || _setOut === null)
            return;
        const code = _setExit;
        const out = _setOut;
        _setExit = null;
        _setOut = null;
        settingRole = "";
        if (code !== 0) {
            let message = "Could not change default application.";
            try {
                const parsed = JSON.parse(out);
                if (parsed?.error)
                    message = String(parsed.error);
            } catch (e) {}
            setError = message;
            return;
        }
        setError = "";
        loadApps();
    }

    function _roleState(roleId) {
        const entry = appsData?.[roleId];
        if (!entry)
            return { value: "", mixed: false, unset: true, candidates: [] };
        const candidates = (entry.candidates ?? []).map(c => ({ label: c.name || c.id, value: c.id }));
        const types = entry.types ?? [];
        const defaults = entry.defaults ?? ({});
        const values = types.length > 0 ? types.map(t => String(defaults[t] ?? "")) : Object.keys(defaults).map(k => String(defaults[k] ?? ""));
        if (values.length === 0)
            return { value: "", mixed: false, unset: true, candidates: candidates };
        const first = values[0];
        const allSame = values.every(v => v === first);
        if (!allSame)
            return { value: "", mixed: true, unset: false, candidates: candidates };
        if (!first)
            return { value: "", mixed: false, unset: true, candidates: candidates };
        return { value: first, mixed: false, unset: false, candidates: candidates };
    }

    function _selectedDisplayValue(state) {
        if (state.mixed)
            return "Mixed";
        if (state.unset)
            return "Not set";
        return state.value;
    }

    function _terminalCandidates() {
        const entry = appsData?.terminal;
        return (entry?.candidates ?? []).map(c => ({ label: c.name || c.id, value: c.id }));
    }

    function setRole(roleId, desktopId) {
        if (roleId === "terminal" || !desktopId || settingRole.length > 0 || setProc.running || SettingsSystem.confirming)
            return;
        setError = "";
        settingRole = roleId;
        _setExit = null;
        _setOut = null;
        setProc.command = ["python3", root.appsHelper, "set", roleId, desktopId];
        setProc.running = true;
    }

    Process {
        id: listProc
        command: ["python3", root.appsHelper, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                root._listOut = text;
                root._finishList();
            }
        }
        onExited: code => {
            root._listExit = code;
            root._finishList();
        }
    }

    Process {
        id: setProc
        stdout: StdioCollector {
            onStreamFinished: {
                root._setOut = text;
                root._finishSet();
            }
        }
        onExited: code => {
            root._setExit = code;
            root._finishSet();
        }
    }

    SettingsError { message: root.setError }

    SettingsSection {
        title: "Default apps"

        SettingsRow {
            visible: root.loading && !root.loaded
            divider: false
            label: "Loading default applications…"
        }

        SettingsRow {
            visible: root.loadError.length > 0
            divider: root.loading && !root.loaded
            label: root.loadError
            note: "Check that settings-apps.py and xdg-mime are available."

            SettingsAction {
                text: "Retry"
                enabled: !root.loading && !SettingsSystem.confirming
                onClicked: root.loadApps()
            }
        }

        Repeater {
            model: root.loaded ? root.roles : []

            delegate: SettingsRow {
                id: roleRow
                required property var modelData
                required property int index
                readonly property var roleState: root._roleState(modelData.id)

                divider: index > 0 || root.loadError.length > 0
                label: modelData.label
                note: roleState.mixed ? "Mixed defaults across file types" : modelData.note

                SettingsChoice {
                    label: roleRow.modelData.label
                    Layout.preferredWidth: root.choiceWidth
                    enabled: !SettingsSystem.confirming && root.settingRole.length === 0 && roleRow.roleState.candidates.length > 0
                    model: roleRow.roleState.candidates
                    selectedValue: root._selectedDisplayValue(roleRow.roleState)
                    onSelected: desktopId => root.setRole(roleRow.modelData.id, desktopId)
                }
            }
        }

        SettingsRow {
            visible: root.loaded
            label: "Terminal"
            note: "Used by Super+Return"

            SettingsChoice {
                label: "Terminal"
                Layout.preferredWidth: root.choiceWidth
                enabled: Settings.ready && !SettingsSystem.confirming && root._terminalCandidates().length > 0
                model: root._terminalCandidates()
                selectedValue: Settings.terminalApp || "Not set"
                onSelected: desktopId => Settings.set("apps.terminal", desktopId)
            }
        }
    }
}
