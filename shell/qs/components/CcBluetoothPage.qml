import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import qs.services

// Bluetooth drill-in page matching 06-bluetooth.html (adapter toggle, connected/paired, scan wave, available pair).
ColumnLayout {
    id: root

    property int scanPhase: 0
    readonly property real scanDimAlpha: Theme.layout.dock?.radarDimAlpha ?? 0.20
    readonly property real scanMidAlpha: 7 / (Theme.dots.levels ?? 16)

    signal back()

    spacing: Theme.component.controlCenter?.gap ?? 12

    Timer {
        interval: 90
        repeat: true
        running: root.visible && BluetoothService.enabled && BluetoothService.discovering
        onTriggered: root.scanPhase = (root.scanPhase + 1) % 18
    }

    PageHeader {
        Layout.fillWidth: true
        title: "Bluetooth"
        onBackClicked: root.back()

        ToggleSwitch {
            checked: BluetoothService.enabled
            enabled: BluetoothService.available
            onToggled: next => BluetoothService.setEnabled(next)
        }
    }

    HDivider {}

    Text {
        visible: !BluetoothService.available || !BluetoothService.enabled
        Layout.leftMargin: 2
        text: !BluetoothService.available ? "No Bluetooth adapter detected" : "Bluetooth is turned off"
        textFormat: Text.PlainText
        color: Theme.color.textSecondary
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
        renderType: Text.NativeRendering
    }

    // Connected & Paired devices
    ColumnLayout {
        visible: BluetoothService.enabled && (BluetoothService.connectedDevices.length > 0 || BluetoothService.pairedDevices.length > 0)
        Layout.fillWidth: true
        spacing: Theme.component.controlCenter?.listGap ?? 4

        Text {
            Layout.leftMargin: 2
            Layout.bottomMargin: 2
            text: BluetoothService.connectedDevices.length > 0 ? "CONNECTED & PAIRED" : "PAIRED"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }

        // Connected rows
        Repeater {
            model: ScriptModel {
                values: BluetoothService.connectedDevices
            }

            Rectangle {
                id: connRow
                required property var modelData
                readonly property int batPct: BluetoothService.batteryPercent(modelData)
                readonly property int batDots: batPct >= 0 ? Math.max(1, Math.min(5, Math.round(batPct / 20))) : 0
                readonly property bool hovered: connMouse.containsMouse

                Layout.fillWidth: true
                implicitHeight: connInner.implicitHeight + 12
                radius: Theme.radius.control ?? 8
                color: hovered ? Theme.color.tile : Theme.color.hover

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                RowLayout {
                    id: connInner
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                        topMargin: 6
                        bottomMargin: 6
                    }
                    spacing: 10

                    Icon {
                        name: BluetoothService.deviceIcon(connRow.modelData)
                        size: Theme.iconSizes.control ?? 20
                        fill: 1
                        color: Theme.color.text
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        Text {
                            Layout.fillWidth: true
                            text: BluetoothService.displayName(connRow.modelData)
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.body ?? 13
                            elide: Text.ElideRight
                            lineHeight: 1.2
                            renderType: Text.NativeRendering
                        }

                        Text {
                            text: connRow.hovered
                                ? "CLICK TO DISCONNECT"
                                : BluetoothService.deviceKind(connRow.modelData)
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    DotGrid {
                        visible: connRow.batPct >= 0
                        cols: 5
                        rows: 1
                        pitch: Theme.dots.specs?.bar?.pitch ?? 4
                        dotSize: Theme.dots.specs?.bar?.size ?? 2
                        round: false
                        revision: connRow.batDots
                        lit: (x, y) => x < connRow.batDots ? 2 : 0
                    }

                    Text {
                        visible: connRow.batPct >= 0
                        text: `${connRow.batPct}%`
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    LedDot {
                        active: true
                    }
                }

                MouseArea {
                    id: connMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: BluetoothService.disconnectDevice(connRow.modelData)
                }
            }
        }

        // Paired but disconnected rows
        Repeater {
            model: ScriptModel {
                values: BluetoothService.pairedDevices
            }

            Rectangle {
                id: pairedRow
                required property var modelData
                readonly property bool isConnecting: modelData?.state === BluetoothDeviceState.Connecting
                readonly property bool hovered: pairedMouse.containsMouse

                Layout.fillWidth: true
                implicitHeight: Theme.component.controlCenter?.rowHeight ?? 36
                radius: Theme.radius.control ?? 8
                color: hovered ? Theme.color.hover : "transparent"

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                MouseArea {
                    id: pairedMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: BluetoothService.connectDevice(pairedRow.modelData)
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 10

                    Icon {
                        name: BluetoothService.deviceIcon(pairedRow.modelData)
                        size: Theme.iconSizes.control ?? 20
                        color: Theme.color.textSecondary
                    }

                    Text {
                        Layout.fillWidth: true
                        text: BluetoothService.displayName(pairedRow.modelData)
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        elide: Text.ElideRight
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    PillButton {
                        pill: true
                        text: pairedRow.isConnecting ? "Connecting" : "Connect"
                        onClicked: BluetoothService.connectDevice(pairedRow.modelData)
                    }
                }
            }
        }
    }

    HDivider {
        visible: BluetoothService.enabled && (BluetoothService.connectedDevices.length > 0 || BluetoothService.pairedDevices.length > 0)
    }

    // Scanning / Available Devices
    ColumnLayout {
        visible: BluetoothService.enabled
        Layout.fillWidth: true
        spacing: Theme.component.controlCenter?.listGap ?? 4

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 2
            Layout.rightMargin: 2
            Layout.bottomMargin: 2
            spacing: 8

            Text {
                text: BluetoothService.discovering ? "SCANNING" : "AVAILABLE"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            DotGrid {
                visible: BluetoothService.discovering
                cols: 18
                rows: 1
                pitch: Theme.dots.specs?.bar?.pitch ?? 4
                dotSize: Theme.dots.specs?.bar?.size ?? 2
                round: false
                revision: root.scanPhase
                lit: (x, y) => {
                    const d = Math.abs(x - root.scanPhase);
                    if (d === 0)
                        return 2;
                    if (d === 1)
                        return 1;
                    if (d === 2)
                        return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.scanMidAlpha);
                    if (d === 3)
                        return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.scanDimAlpha);
                    return 0;
                }
            }

            Item { Layout.fillWidth: true }

            PillButton {
                pill: true
                text: BluetoothService.discovering ? "Stop" : "Scan"
                active: BluetoothService.discovering
                onClicked: BluetoothService.toggleDiscovering()
            }
        }

        Text {
            visible: BluetoothService.availableDevices.length === 0
            Layout.leftMargin: 2
            text: BluetoothService.discovering ? "Searching for nearby devices..." : "No nearby devices found"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            renderType: Text.NativeRendering
        }

        Repeater {
            model: ScriptModel {
                values: BluetoothService.availableDevices
            }

            Rectangle {
                id: availRow
                required property var modelData
                readonly property bool pairingNow: !!(modelData?.pairing)
                readonly property bool hovered: availMouse.containsMouse

                Layout.fillWidth: true
                implicitHeight: Theme.component.controlCenter?.rowHeight ?? 36
                radius: Theme.radius.control ?? 8
                color: hovered ? Theme.color.hover : "transparent"

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                MouseArea {
                    id: availMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (availRow.pairingNow)
                            BluetoothService.cancelPair(availRow.modelData);
                        else
                            BluetoothService.pairDevice(availRow.modelData);
                    }
                }

                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 10

                    Icon {
                        name: BluetoothService.deviceIcon(availRow.modelData)
                        size: Theme.iconSizes.control ?? 20
                        color: Theme.color.textSecondary
                    }

                    Text {
                        Layout.fillWidth: true
                        text: BluetoothService.displayName(availRow.modelData)
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        elide: Text.ElideRight
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    PillButton {
                        pill: true
                        text: availRow.pairingNow ? "Cancel" : "Pair"
                        variant: availRow.pairingNow ? "ghost" : "default"
                        onClicked: {
                            if (availRow.pairingNow)
                                BluetoothService.cancelPair(availRow.modelData);
                            else
                                BluetoothService.pairDevice(availRow.modelData);
                        }
                    }
                }
            }
        }
    }
}
