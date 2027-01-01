import QtQuick
import QtQuick.Layouts
import qs.services

// Main Control Center surface matching 02-control-center.html (KDE Connect & Advanced link omitted).
ColumnLayout {
    id: root

    signal navigate(string page)

    function _refreshDisplay() {
        if (typeof Display.refresh === "function")
            Display.refresh();
    }

    Component.onCompleted: {
        if (visible)
            _refreshDisplay();
    }

    onVisibleChanged: {
        if (visible)
            _refreshDisplay();
    }

    spacing: Theme.component.controlCenter?.gap ?? 12

    // 2x2 Quick Toggle Grid
    GridLayout {
        Layout.fillWidth: true
        columns: 2
        columnSpacing: 8
        rowSpacing: 8

        SplitToggle {
            readonly property bool hasWifi: NetworkService.wifiDevice !== null
            Layout.fillWidth: true
            iconName: hasWifi ? NetworkService.primaryIcon : "lan"
            title: hasWifi ? "Wi-Fi" : "Network"
            subtitle: hasWifi
                ? NetworkService.primaryTitle
                : (NetworkService.wiredConnected ? "Connected" : (Theme.textScale >= 1.2 ? "Offline" : "Not connected"))
            on: hasWifi ? NetworkService.wifiEnabled : NetworkService.wiredConnected
            onToggled: {
                if (hasWifi)
                    NetworkService.toggleWifi();
                else
                    root.navigate("network");
            }
            onDrilled: root.navigate("network")
        }

        SplitToggle {
            Layout.fillWidth: true
            iconName: BluetoothService.enabled ? "bluetooth" : "bluetooth_disabled"
            title: "Bluetooth"
            subtitle: BluetoothService.primarySubtitle
            on: BluetoothService.enabled
            enabled: BluetoothService.available
            onToggled: BluetoothService.toggleEnabled()
            onDrilled: root.navigate("bluetooth")
        }

        SplitToggle {
            Layout.fillWidth: true
            Layout.columnSpan: Display.nightLightAvailable ? 1 : 2
            iconName: "do_not_disturb_on"
            title: "Quiet"
            subtitle: Quiet.subtitle
            on: Quiet.active
            onToggled: Quiet.toggle()
            onDrilled: root.navigate("quiet")
        }

        SplitToggle {
            visible: Display.nightLightAvailable
            Layout.fillWidth: true
            iconName: "bedtime"
            title: "Night Light"
            subtitle: Display.nightLightEnabled ? `${Display.nightLightTemp} K` : "Off"
            on: Display.nightLightEnabled
            onToggled: Display.toggleNightLight()
            onDrilled: root.navigate("nightlight")
        }
    }

    HDivider {}

    // Sound slider + device chip (direct on surface)
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Icon {
                name: Audio.muted
                    ? "volume_off"
                    : Audio.volumePercent > 50
                        ? "volume_up"
                        : Audio.volumePercent > 0
                            ? "volume_down"
                            : "volume_mute"
                size: Theme.iconSizes.control ?? 20
                color: Audio.muted ? Theme.color.textMuted : Theme.color.text

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Audio.toggleMute()
                }
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: "Sound"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Rectangle {
                id: soundChip
                readonly property bool hovered: soundChipMouse.containsMouse
                Layout.alignment: Qt.AlignVCenter
                Layout.maximumWidth: 160
                implicitHeight: Theme.component.controlCenter?.chipHeight ?? 20
                implicitWidth: soundChipRow.implicitWidth + 12
                radius: Theme.radius.control ?? 8
                color: hovered ? Theme.color.hover : Theme.color.tile
                border.width: Theme.hairlineWidth
                border.color: Theme.color.hairline

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                RowLayout {
                    id: soundChipRow
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 4
                    }
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        text: Audio.nodeLabel(Audio.sink)
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Icon {
                        Layout.alignment: Qt.AlignVCenter
                        name: "chevron_right"
                        size: Theme.iconSizes.menu ?? 16
                        color: Theme.color.textMuted
                    }
                }

                MouseArea {
                    id: soundChipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.navigate("sound")
                }
            }

            Item { Layout.fillWidth: true }

            Text {
                text: Audio.muted ? "MUTE" : `${Audio.volumePercent}%`
                textFormat: Text.PlainText
                color: Audio.muted ? Theme.color.textMuted : Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }

        ValueSlider {
            Layout.fillWidth: true
            rows: Theme.component.controlCenter?.sliderRowsPrimary ?? 3
            value: Audio.volume
            muted: Audio.muted
            enabled: Audio.ready
            onMoved: v => Audio.setVolume(v, false)
        }
    }

    // Display brightness slider + displays chip
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Icon {
                name: "light_mode"
                size: Theme.iconSizes.control ?? 20
                color: Theme.color.text
            }

            Text {
                Layout.alignment: Qt.AlignVCenter
                text: "Display"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Rectangle {
                id: dispChip
                readonly property bool hovered: dispChipMouse.containsMouse
                Layout.alignment: Qt.AlignVCenter
                implicitHeight: Theme.component.controlCenter?.chipHeight ?? 20
                implicitWidth: dispChipRow.implicitWidth + 12
                radius: Theme.radius.control ?? 8
                color: hovered ? Theme.color.hover : Theme.color.tile
                border.width: Theme.hairlineWidth
                border.color: Theme.color.hairline

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }

                RowLayout {
                    id: dispChipRow
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 4
                    }
                    spacing: 2

                    Text {
                        Layout.alignment: Qt.AlignVCenter
                        text: `${Display.activeCount} display${Display.activeCount === 1 ? "" : "s"}`
                        textFormat: Text.PlainText
                        color: Theme.color.textSecondary
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        verticalAlignment: Text.AlignVCenter
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }

                    Icon {
                        Layout.alignment: Qt.AlignVCenter
                        name: "chevron_right"
                        size: Theme.iconSizes.menu ?? 16
                        color: Theme.color.textMuted
                    }
                }

                MouseArea {
                    id: dispChipMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.navigate("display")
                }
            }

            Item { Layout.fillWidth: true }

            Text {
                visible: Display.primaryReady
                text: `${Display.primaryBrightness}%`
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }

        ValueSlider {
            visible: Display.primaryReady
            Layout.fillWidth: true
            rows: Theme.component.controlCenter?.sliderRowsPrimary ?? 3
            value: Display.primaryBrightness / 100.0
            step: 0.05
            onMoved: v => Display.setPrimaryBrightness(Math.round(v * 100))
        }

        Text {
            visible: !Display.primaryReady && (Display.laptopNote.length > 0 || Display.externalNote.length > 0)
            Layout.fillWidth: true
            text: Display.externalNote || Display.laptopNote
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Theme.color.textSecondary
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            lineHeight: 1.25
            renderType: Text.NativeRendering
        }
    }

    HDivider {}

    // Compact battery readout doubles as the Power drill-in.
    Rectangle {
        id: batRow

        readonly property string title: !Power.ready ? "Power"
            : Power.critical ? "Battery critical" : Power.low ? "Battery low" : "Battery"
        readonly property string detail: !Power.ready ? ""
            : (Power.fullyCharged && !Power.charging && !Power.onBattery)
                ? Power.stateLabel : Power.shortTimeLabel
        readonly property real padY: Theme.component.controlCenter?.rowPadY ?? 6

        Layout.fillWidth: true
        implicitHeight: Power.ready
            ? Math.max(Theme.component.controlCenter?.batteryHitHeight ?? 44, batInner.implicitHeight + padY * 2)
            : Math.max(Theme.component.controlCenter?.rowHeight ?? 36, batInner.implicitHeight + padY * 2)
        radius: Theme.radius.control ?? 8
        color: batMouse.pressed ? Theme.color.tile : batMouse.containsMouse ? Theme.color.hover : "transparent"
        border.width: activeFocus ? Theme.hairlineWidth : 0
        border.color: Theme.color.accent
        activeFocusOnTab: true

        Accessible.role: Accessible.Button
        Accessible.name: Power.ready ? `${title}, ${Power.percentage}%, ${detail}` : "Power"
        Accessible.description: "Open Power settings"
        Accessible.onPressAction: root.navigate("power")
        Keys.onReturnPressed: root.navigate("power")
        Keys.onEnterPressed: root.navigate("power")
        Keys.onSpacePressed: root.navigate("power")

        Behavior on color {
            ColorAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        RowLayout {
            id: batInner
            anchors {
                fill: parent
                leftMargin: Theme.component.controlCenter?.rowPadX ?? 8
                rightMargin: batInner.anchors.leftMargin
                topMargin: batRow.padY
                bottomMargin: batRow.padY
            }
            spacing: Theme.component.controlCenter?.sectionGap ?? 8

            RowLayout {
                visible: Power.ready
                Layout.fillWidth: false
                spacing: Theme.space.unit ?? 4

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    text: Power.ready ? String(Power.percentage) : "—"
                    textFormat: Text.PlainText
                    color: !Power.ready ? Theme.color.textSecondary
                        : Power.critical ? Theme.color.errorText
                        : Power.low ? Theme.color.warningText
                        : Theme.color.text
                    font.family: Theme.numeralFamily
                    font.weight: Theme.numeralWeight(Theme.fontSizes.display.tile ?? 32)
                    font.pixelSize: Theme.fontSizes.display.tile ?? 32
                    font.letterSpacing: (Theme.fontSizes.display.tile ?? 32) * (Theme.tracking.tight ?? -0.02)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 0.86
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.alignment: Qt.AlignBaseline
                    visible: Power.ready
                    text: "%"
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    renderType: Text.NativeRendering
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.component.controlCenter?.listGap ?? 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.space.unit ?? 4

                    Icon {
                        name: chargeMeter.statusIcon
                        visible: Power.ready && name.length > 0
                        size: Theme.iconSizes.menu ?? 16
                        color: chargeMeter.statusColor
                        Accessible.ignored: true
                    }

                    Text {
                        Layout.fillWidth: true
                        text: batRow.title
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        elide: Text.ElideRight
                        renderType: Text.NativeRendering
                    }
                }

                Text {
                    visible: Power.ready
                    Layout.fillWidth: true
                    text: batRow.detail
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    font.features: ({ "tnum": 1 })
                    elide: Text.ElideRight
                    renderType: Text.NativeRendering
                }
            }

            BatteryChargeMeter {
                id: chargeMeter
                visible: Power.ready
            }

            Icon {
                name: "chevron_right"
                size: Theme.iconSizes.bar ?? 18
                color: batRow.activeFocus || batMouse.containsMouse ? Theme.color.text : Theme.color.textSecondary
            }
        }

        MouseArea {
            id: batMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.navigate("power")
        }
    }
}
