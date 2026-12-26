import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property string layoutsHelper: Quickshell.shellDir + "/../../scripts/xkb-layouts.py"
    readonly property bool canEdit: SettingsSystem.managed && Settings.ready && !SettingsSystem.confirming
    readonly property var layouts: SettingsSystem.inputValue("kbLayouts") ?? []
    readonly property bool atCap: layouts.length >= SettingsSystem.maxLayouts
    readonly property var switchOptions: [
        { label: "None", value: "none" },
        { label: "Super + Space", value: "grp:win_space_toggle" },
        { label: "Alt + Shift", value: "grp:alt_shift_toggle" },
        { label: "Caps Lock", value: "grp:caps_toggle" }
    ]

    property var allLayouts: []
    property var labelMap: ({})
    property bool layoutsLoading: true
    property string layoutsError: ""

    readonly property bool pickerOpen: layoutSearch.activeFocus || layoutSearch.text.trim().length > 0
    readonly property var filteredLayouts: {
        const query = layoutSearch.text.trim().toLowerCase();
        const active = new Set(root.layouts.map(item => root.layoutKey(item)));
        return root.allLayouts.filter(item => {
            if (active.has(root.layoutKey(item)))
                return false;
            if (!query)
                return true;
            return item.label.toLowerCase().includes(query)
                || item.layout.toLowerCase().includes(query)
                || (item.variant && item.variant.toLowerCase().includes(query));
        });
    }

    function layoutKey(item) {
        return String(item.layout ?? "") + "/" + String(item.variant ?? "");
    }

    function layoutTitle(item) {
        const key = layoutKey(item);
        return labelMap[key] ?? (item.variant ? item.layout + " (" + item.variant + ")" : item.layout);
    }

    function layoutSubtitle(item) {
        return item.variant ? item.layout + " · " + item.variant : item.layout;
    }

    function addLayout(item) {
        if (!canEdit || atCap)
            return;
        SettingsSystem.addLayout(item.layout, item.variant ?? "");
        layoutSearch.text = "";
    }

    Process {
        id: layoutQuery
        command: ["python3", root.layoutsHelper]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                root.layoutsLoading = false;
                let parsed;
                try {
                    parsed = JSON.parse(text);
                } catch (e) {
                    root.layoutsError = "Could not load available keyboard layouts.";
                    return;
                }
                if (!Array.isArray(parsed)) {
                    root.layoutsError = "Could not load available keyboard layouts.";
                    return;
                }
                const map = {};
                for (let i = 0; i < parsed.length; ++i) {
                    const entry = parsed[i];
                    map[root.layoutKey(entry)] = entry.label;
                }
                root.layoutsError = "";
                root.labelMap = map;
                root.allLayouts = parsed;
            }
        }
        onExited: code => {
            if (code !== 0 && root.allLayouts.length === 0) {
                root.layoutsLoading = false;
                root.layoutsError = "Could not load available keyboard layouts.";
            }
        }
    }

    SettingsWarning { message: !SettingsSystem.managed ? SettingsSystem.managedReason : "" }

    SettingsSection {
        title: "Layouts"

        Repeater {
            model: root.layouts
            delegate: SettingsRow {
                id: layoutRow
                required property var modelData
                required property int index
                readonly property string title: root.layoutTitle(modelData)

                divider: index > 0
                label: title
                note: root.layoutSubtitle(modelData)

                SettingsAction {
                    iconName: "arrow_upward"
                    variant: "ghost"
                    enabled: root.canEdit && layoutRow.index > 0
                    Accessible.name: "Move " + layoutRow.title + " up"
                    onClicked: SettingsSystem.moveLayout(layoutRow.modelData.layout, layoutRow.modelData.variant ?? "", -1)
                }

                SettingsAction {
                    iconName: "arrow_downward"
                    variant: "ghost"
                    enabled: root.canEdit && layoutRow.index < root.layouts.length - 1
                    Accessible.name: "Move " + layoutRow.title + " down"
                    onClicked: SettingsSystem.moveLayout(layoutRow.modelData.layout, layoutRow.modelData.variant ?? "", 1)
                }

                SettingsAction {
                    iconName: "close"
                    variant: "ghost"
                    danger: true
                    enabled: root.canEdit && root.layouts.length > 1
                    Accessible.name: "Remove " + layoutRow.title
                    onClicked: SettingsSystem.removeLayout(layoutRow.modelData.layout, layoutRow.modelData.variant ?? "")
                }
            }
        }

        SettingsRow {
            visible: SettingsSystem.managed && root.layouts.length === 0
            divider: false
            label: "No keyboard layouts configured"
        }

        SettingsRow {
            label: "Add layout"
            note: root.atCap
                ? `Maximum of ${root.maxLayouts} layouts reached`
                : "Search by language, code or variant"

            SettingsField {
                id: layoutSearch
                fieldName: "Search keyboard layouts"
                iconName: "search"
                placeholderText: "Search layouts…"
                clearable: true
                enabled: root.canEdit && !root.atCap
            }
        }

        ListView {
            id: layoutPicker
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, root.metrics.pickerMaxHeight ?? 192)
            Layout.topMargin: root.metrics.navGap ?? 4
            Layout.bottomMargin: root.metrics.navGap ?? 4
            visible: !root.atCap && root.pickerOpen && root.filteredLayouts.length > 0
            model: root.filteredLayouts
            spacing: root.metrics.pickerListGap ?? 2
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Controls.ScrollBar.vertical: Controls.ScrollBar {
                id: pickerBar
                policy: Controls.ScrollBar.AsNeeded
                visible: size < 0.999
                hoverEnabled: true
                contentItem: Rectangle {
                    implicitWidth: root.metrics.scrollBarWidth ?? 4
                    radius: Theme.radius.pill ?? 999
                    color: Theme.color.textMuted
                    opacity: pickerBar.active || pickerBar.hovered ? (root.metrics.scrollBarOpacity ?? 0.55) : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                }
                background: null
            }

            delegate: RowLayout {
                id: candidateRow
                required property var modelData
                width: layoutPicker.width - (pickerBar.visible ? pickerBar.width + (root.metrics.navGap ?? 4) : 0)
                height: root.metrics.pickerRowHeight ?? 32
                spacing: root.metrics.controlGap ?? 8

                Text {
                    Layout.fillWidth: true
                    text: candidateRow.modelData.label
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    elide: Text.ElideRight
                }

                Text {
                    text: root.layoutSubtitle(candidateRow.modelData)
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                }

                SettingsAction {
                    text: "Add"
                    enabled: root.canEdit && !root.atCap
                    Accessible.name: "Add " + candidateRow.modelData.label
                    onClicked: root.addLayout(candidateRow.modelData)
                }
            }
        }

        SettingsRow {
            visible: !root.atCap && (root.layoutsLoading || root.layoutsError.length > 0 || (root.pickerOpen && root.filteredLayouts.length === 0))
            label: root.layoutsLoading ? "Loading layouts…"
                : root.layoutsError.length > 0 ? root.layoutsError
                : "No matching layouts"
            note: root.layoutsError.length > 0 ? "Check that xkeyboard-config is installed" : ""
        }

        SettingsRow {
            label: "Switch shortcut"
            note: "Cycle through active keyboard layouts"

            SettingsChoice {
                label: "Layout switch shortcut"
                enabled: root.canEdit
                model: root.switchOptions
                selectedValue: SettingsSystem.inputValue("kbSwitch") ?? "none"
                onSelected: next => SettingsSystem.applyInput("kbSwitch", next)
            }
        }
    }

    SettingsSection {
        title: "Typing"

        SettingsRow {
            label: "Repeat rate"
            divider: false

            SettingsSlider {
                label: "Repeat rate"
                enabled: root.canEdit
                value: Number(SettingsSystem.inputValue("repeatRate") ?? 25)
                minimum: 1
                maximum: 100
                step: 1
                format: v => Math.round(v) + " Hz"
                error: SettingsSystem.inputError
                onCommitted: v => SettingsSystem.applyInput("repeatRate", Math.round(v))
            }
        }

        SettingsRow {
            label: "Repeat delay"

            SettingsSlider {
                label: "Repeat delay"
                enabled: root.canEdit
                value: Number(SettingsSystem.inputValue("repeatDelay") ?? 600)
                minimum: 100
                maximum: 2000
                step: 50
                format: v => Math.round(v) + " ms"
                error: SettingsSystem.inputError
                onCommitted: v => SettingsSystem.applyInput("repeatDelay", Math.round(v))
            }
        }

        SettingsRow {
            label: "Try it here"
            note: "Hold a key to test repeat rate and delay"

            SettingsField {
                fieldName: "Try repeat rate and delay"
                placeholderText: "Type here to test"
                clearable: true
            }
        }
    }

    SettingsError { message: SettingsSystem.inputError }
}
