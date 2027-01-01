import QtQuick
import QtQuick.Layouts
import qs.services

ColumnLayout {
    id: root
    spacing: Theme.component.settings?.sectionGap ?? 16

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property bool canEdit: SettingsSystem.managed && Settings.ready && !SettingsSystem.confirming
    property var mouseDevices: []
    property var touchpadDevices: []
    property var otherDevices: []
    property bool otherExpanded: false

    readonly property var accelOptions: [
        { label: "Flat", value: "flat" },
        { label: "Adaptive", value: "adaptive" }
    ]

    function _listKey(list) {
        return list.map(d => String(d?.name ?? "") + "\0" + String(d?.label ?? "") + "\0" + String(d?.kind ?? "")).join("\n");
    }

    function _syncDevices() {
        const raw = SettingsSystem.pointerDevices;
        if (raw === null || raw === undefined)
            return;
        const mice = [];
        const pads = [];
        const others = [];
        for (let i = 0; i < raw.length; ++i) {
            const d = raw[i];
            if (!d || !d.name)
                continue;
            if (d.kind === "mouse")
                mice.push(d);
            else if (d.kind === "touchpad")
                pads.push(d);
            else
                others.push(d);
        }
        if (_listKey(mice) !== _listKey(mouseDevices))
            mouseDevices = mice;
        if (_listKey(pads) !== _listKey(touchpadDevices))
            touchpadDevices = pads;
        if (_listKey(others) !== _listKey(otherDevices))
            otherDevices = others;
        if (otherDevices.length === 0)
            otherExpanded = false;
    }

    function roundTenth(value) {
        return Math.round(Number(value) * 10) / 10;
    }

    function speedToPercent(raw) {
        const pct = Math.round((Number(raw ?? 0) + 1) * 50);
        return Math.max(0, Math.min(100, pct));
    }

    function percentToSpeed(pct) {
        const rounded = Math.round((Number(pct) / 50 - 1) * 100) / 100;
        return Object.is(rounded, -0) ? 0 : rounded;
    }

    Component.onCompleted: {
        _syncDevices();
        SettingsSystem.refreshPointerDevices();
    }

    Connections {
        target: SettingsSystem
        function onPointerDevicesChanged() {
            root._syncDevices();
        }
    }

    SettingsWarning { message: !SettingsSystem.managed ? SettingsSystem.managedReason : "" }

    SettingsSection {
        title: "Mouse"

        Repeater {
            model: root.mouseDevices
            delegate: ColumnLayout {
                id: mouseEntry
                required property var modelData
                required property int index
                readonly property string deviceName: String(modelData?.name ?? "")
                readonly property string deviceLabel: String(modelData?.label ?? deviceName)
                readonly property bool showName: root.mouseDevices.length >= 2

                Layout.fillWidth: true
                spacing: 0

                SettingsRow {
                    label: "Pointer speed"
                    note: mouseEntry.showName ? mouseEntry.deviceLabel + " · 50% is default" : "50% is default"
                    divider: mouseEntry.index > 0

                    SettingsSlider {
                        label: (mouseEntry.showName ? mouseEntry.deviceLabel : "Mouse") + " pointer speed"
                        enabled: root.canEdit
                        value: root.speedToPercent(SettingsSystem.deviceValue(mouseEntry.deviceName, "sensitivity"))
                        minimum: 0
                        maximum: 100
                        step: 5
                        defaultValue: 50
                        format: v => Math.round(v) + "%"
                        error: SettingsSystem.inputError
                        onCommitted: v => SettingsSystem.applyDevice(mouseEntry.deviceName, "sensitivity", root.percentToSpeed(v))
                    }
                }

                SettingsRow {
                    label: "Acceleration"
                    note: mouseEntry.showName ? mouseEntry.deviceLabel : "Flat keeps speed constant; adaptive scales with movement"

                    SettingsChoice {
                        label: (mouseEntry.showName ? mouseEntry.deviceLabel : "Mouse") + " acceleration"
                        enabled: root.canEdit
                        model: root.accelOptions
                        selectedValue: SettingsSystem.deviceValue(mouseEntry.deviceName, "accelProfile") ?? "flat"
                        onSelected: next => SettingsSystem.applyDevice(mouseEntry.deviceName, "accelProfile", next)
                    }
                }
            }
        }

        SettingsRow {
            label: "Left-handed"
            note: "Swap primary and secondary mouse buttons"
            divider: root.mouseDevices.length > 0

            SettingsSwitch {
                label: "Left-handed mouse buttons"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("leftHanded")
                onToggled: next => SettingsSystem.applyInput("leftHanded", next)
            }
        }

        SettingsRow {
            label: "Natural scroll"

            SettingsSwitch {
                label: "Mouse natural scroll"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("mouseNaturalScroll")
                onToggled: next => SettingsSystem.applyInput("mouseNaturalScroll", next)
            }
        }

        SettingsRow {
            label: "Scroll speed"

            SettingsSlider {
                label: "Mouse scroll speed"
                enabled: root.canEdit
                value: Number(SettingsSystem.inputValue("mouseScrollFactor") ?? 1)
                minimum: 0.1
                maximum: 3
                step: 0.1
                format: v => Number(v).toFixed(1) + "×"
                error: SettingsSystem.inputError
                onCommitted: v => SettingsSystem.applyInput("mouseScrollFactor", root.roundTenth(v))
            }
        }
    }

    SettingsSection {
        title: "Touchpad"

        Repeater {
            model: root.touchpadDevices
            delegate: ColumnLayout {
                id: padEntry
                required property var modelData
                required property int index
                readonly property string deviceName: String(modelData?.name ?? "")
                readonly property string deviceLabel: String(modelData?.label ?? deviceName)
                readonly property bool showName: root.touchpadDevices.length >= 2

                Layout.fillWidth: true
                spacing: 0

                SettingsRow {
                    label: "Pointer speed"
                    note: padEntry.showName ? padEntry.deviceLabel + " · 50% is default" : "50% is default"
                    divider: padEntry.index > 0

                    SettingsSlider {
                        label: (padEntry.showName ? padEntry.deviceLabel : "Touchpad") + " pointer speed"
                        enabled: root.canEdit
                        value: root.speedToPercent(SettingsSystem.deviceValue(padEntry.deviceName, "sensitivity"))
                        minimum: 0
                        maximum: 100
                        step: 5
                        defaultValue: 50
                        format: v => Math.round(v) + "%"
                        error: SettingsSystem.inputError
                        onCommitted: v => SettingsSystem.applyDevice(padEntry.deviceName, "sensitivity", root.percentToSpeed(v))
                    }
                }

                SettingsRow {
                    label: "Acceleration"
                    note: padEntry.showName ? padEntry.deviceLabel : "Flat keeps speed constant; adaptive scales with movement"

                    SettingsChoice {
                        label: (padEntry.showName ? padEntry.deviceLabel : "Touchpad") + " acceleration"
                        enabled: root.canEdit
                        model: root.accelOptions
                        selectedValue: SettingsSystem.deviceValue(padEntry.deviceName, "accelProfile") ?? "flat"
                        onSelected: next => SettingsSystem.applyDevice(padEntry.deviceName, "accelProfile", next)
                    }
                }
            }
        }

        SettingsRow {
            label: "Natural scroll"
            divider: root.touchpadDevices.length > 0

            SettingsSwitch {
                label: "Touchpad natural scroll"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("touchpadNaturalScroll")
                onToggled: next => SettingsSystem.applyInput("touchpadNaturalScroll", next)
            }
        }

        SettingsRow {
            label: "Scroll speed"

            SettingsSlider {
                label: "Touchpad scroll speed"
                enabled: root.canEdit
                value: Number(SettingsSystem.inputValue("touchpadScrollFactor") ?? 0.3)
                minimum: 0.1
                maximum: 3
                step: 0.1
                format: v => Number(v).toFixed(1) + "×"
                error: SettingsSystem.inputError
                onCommitted: v => SettingsSystem.applyInput("touchpadScrollFactor", root.roundTenth(v))
            }
        }

        SettingsRow {
            label: "Tap to click"

            SettingsSwitch {
                label: "Tap to click"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("tapToClick")
                onToggled: next => SettingsSystem.applyInput("tapToClick", next)
            }
        }

        SettingsRow {
            label: "Disable while typing"

            SettingsSwitch {
                label: "Disable touchpad while typing"
                enabled: root.canEdit
                checked: !!SettingsSystem.inputValue("disableWhileTyping")
                onToggled: next => SettingsSystem.applyInput("disableWhileTyping", next)
            }
        }

        SettingsRow {
            label: "Three-finger workspace swipe"
            note: Settings.workspacesEnabled ? "" : "Off in Workspaces"

            SettingsSwitch {
                label: "Three-finger workspace swipe"
                enabled: root.canEdit && Settings.workspacesEnabled
                checked: !!SettingsSystem.inputValue("workspaceSwipe")
                onToggled: next => SettingsSystem.applyInput("workspaceSwipe", next)
            }
        }
    }

    Rectangle {
        Layout.fillWidth: true
        visible: root.otherDevices.length > 0
        implicitHeight: otherBody.implicitHeight
        color: Theme.c(root.metrics.sectionPanelFill)
        radius: Theme.radius.tile ?? 12

        ColumnLayout {
            id: otherBody
            anchors.fill: parent
            anchors.leftMargin: root.metrics.rowPadX ?? 12
            anchors.rightMargin: anchors.leftMargin
            spacing: 0

            Item {
                id: otherHeader
                Layout.fillWidth: true
                implicitHeight: Math.max(root.metrics.rowHeight ?? 44, otherHeaderRow.implicitHeight + 2 * (root.metrics.rowPadY ?? 8))
                activeFocusOnTab: true

                Accessible.role: Accessible.Button
                Accessible.name: "Show other devices (" + root.otherDevices.length + ")"
                Accessible.description: root.otherExpanded ? "Expanded" : "Collapsed"
                Accessible.onPressAction: root.otherExpanded = !root.otherExpanded

                Keys.onSpacePressed: if (!event.isAutoRepeat) root.otherExpanded = !root.otherExpanded
                Keys.onReturnPressed: if (!event.isAutoRepeat) root.otherExpanded = !root.otherExpanded
                Keys.onEnterPressed: if (!event.isAutoRepeat) root.otherExpanded = !root.otherExpanded

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius.control ?? 8
                    color: "transparent"
                    border.width: otherHeader.activeFocus ? Theme.hairlineWidth : 0
                    border.color: Theme.color.text
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.otherExpanded = !root.otherExpanded
                }

                RowLayout {
                    id: otherHeaderRow
                    anchors.fill: parent
                    anchors.topMargin: root.metrics.rowPadY ?? 8
                    anchors.bottomMargin: anchors.topMargin
                    spacing: root.metrics.rowPadX ?? 12

                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: "Show other devices (" + root.otherDevices.length + ")"
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        font.features: ({ "tnum": 1 })
                    }

                    Icon {
                        name: root.otherExpanded ? "expand_less" : "expand_more"
                        size: Theme.iconSizes.menu ?? 16
                        color: Theme.color.textSecondary
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                visible: root.otherExpanded
                spacing: 0

                Repeater {
                    model: root.otherDevices
                    delegate: ColumnLayout {
                        id: otherEntry
                        required property var modelData
                        readonly property string deviceName: String(modelData?.name ?? "")
                        readonly property string deviceLabel: String(modelData?.label ?? deviceName)

                        Layout.fillWidth: true
                        spacing: 0

                        SettingsRow {
                            label: "Pointer speed"
                            note: otherEntry.deviceLabel + " · 50% is default"

                            SettingsSlider {
                                label: otherEntry.deviceLabel + " pointer speed"
                                enabled: root.canEdit
                                value: root.speedToPercent(SettingsSystem.deviceValue(otherEntry.deviceName, "sensitivity"))
                                minimum: 0
                                maximum: 100
                                step: 5
                                defaultValue: 50
                                format: v => Math.round(v) + "%"
                                error: SettingsSystem.inputError
                                onCommitted: v => SettingsSystem.applyDevice(otherEntry.deviceName, "sensitivity", root.percentToSpeed(v))
                            }
                        }

                        SettingsRow {
                            label: "Acceleration"
                            note: otherEntry.deviceLabel

                            SettingsChoice {
                                label: otherEntry.deviceLabel + " acceleration"
                                enabled: root.canEdit
                                model: root.accelOptions
                                selectedValue: SettingsSystem.deviceValue(otherEntry.deviceName, "accelProfile") ?? "flat"
                                onSelected: next => SettingsSystem.applyDevice(otherEntry.deviceName, "accelProfile", next)
                            }
                        }
                    }
                }
            }
        }
    }

    SettingsError { message: SettingsSystem.inputError }
}
