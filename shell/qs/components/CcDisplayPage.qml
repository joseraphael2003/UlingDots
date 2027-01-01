import QtQuick
import QtQuick.Layouts
import qs.services

// Display drill-in page matching 04-display.html (manual Night Light only, no settings link).
ColumnLayout {
    id: root

    signal back()
    signal navigate(string page)

    function _refreshDisplay() {
        if (typeof Display.refresh === "function")
            Display.refresh();
        else if (typeof Display.refreshExternal === "function")
            Display.refreshExternal();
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

    PageHeader {
        Layout.fillWidth: true
        title: "Display"
        onBackClicked: root.back()

        Text {
            text: `${Display.activeCount} ACTIVE`
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }
    }

    HDivider {
        visible: Display.hasLaptop || Display.hasExternal
    }

    // Brightness section
    ColumnLayout {
        visible: Display.hasLaptop || Display.hasExternal
        Layout.fillWidth: true
        spacing: 10

        Text {
            text: "BRIGHTNESS"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }

        // Laptop eDP-1
        ColumnLayout {
            visible: Display.hasLaptop
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Icon {
                    name: "laptop_mac"
                    size: Theme.iconSizes.control ?? 20
                    color: Theme.color.text
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Display.laptopName
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Display.laptopMeta
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Math.round(9 * Theme.textScale)
                        font.letterSpacing: 0.72
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    visible: Display.laptopReady
                    text: `${Display.laptopBrightness}%`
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
                visible: Display.hasLaptop && Display.laptopReady
                Layout.fillWidth: true
                rows: Theme.component.controlCenter?.sliderRowsPrimary ?? 3
                value: Display.laptopBrightness / 100.0
                step: 0.05
                onMoved: v => Display.setLaptopBrightness(Math.round(v * 100))
            }

            Text {
                visible: !Display.laptopReady && Display.laptopNote.length > 0
                Layout.fillWidth: true
                text: Display.laptopNote
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                lineHeight: 1.25
                renderType: Text.NativeRendering
            }
        }

        // External HDMI-A-1
        ColumnLayout {
            visible: Display.hasExternal
            Layout.fillWidth: true
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Icon {
                    name: "desktop_windows"
                    size: Theme.iconSizes.control ?? 20
                    color: Theme.color.text
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Display.externalName
                        textFormat: Text.PlainText
                        color: Theme.color.text
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        lineHeight: 1.2
                        renderType: Text.NativeRendering
                    }

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Display.externalMeta
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.mono
                        font.pixelSize: Math.round(9 * Theme.textScale)
                        font.letterSpacing: 0.72
                        font.features: ({ "tnum": 1 })
                        lineHeight: 1.0
                        renderType: Text.NativeRendering
                    }
                }

                Item { Layout.fillWidth: true }

                Text {
                    visible: Display.externalReady || Display.externalNote.length === 0
                    text: Display.externalReady ? `${Display.externalBrightness}%` : "..."
                    textFormat: Text.PlainText
                    color: Display.externalBusy ? Theme.color.textSecondary : Theme.color.text
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            ValueSlider {
                visible: Display.externalReady
                Layout.fillWidth: true
                rows: Theme.component.controlCenter?.sliderRowsPrimary ?? 3
                value: Display.externalBrightness / 100.0
                step: 0.05
                onMoved: v => Display.setExternalBrightness(Math.round(v * 100))
            }

            Text {
                visible: !Display.externalReady && Display.externalNote.length > 0
                Layout.fillWidth: true
                text: Display.externalNote
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Theme.color.textSecondary
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                lineHeight: 1.25
                renderType: Text.NativeRendering
            }
        }
    }

    HDivider {
        visible: Display.nightLightAvailable
    }

    // Manual Night Light row + drill-in
    Rectangle {
        id: nlRow
        visible: Display.nightLightAvailable
        readonly property bool hovered: nlRowMouse.containsMouse

        Layout.fillWidth: true
        implicitHeight: nlInner.implicitHeight + 8
        radius: Theme.radius.control ?? 8
        color: hovered ? Theme.color.hover : "transparent"

        Behavior on color {
            ColorAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        MouseArea {
            id: nlRowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.navigate("nightlight")
        }

        RowLayout {
            id: nlInner
            anchors {
                fill: parent
                leftMargin: 4
                rightMargin: 4
                topMargin: 4
                bottomMargin: 4
            }
            spacing: 8

            Icon {
                name: "bedtime"
                size: Theme.iconSizes.control ?? 20
                fill: Display.nightLightEnabled ? 1 : 0
                color: Display.nightLightEnabled ? Theme.color.text : Theme.color.textSecondary
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: "Night Light"
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    lineHeight: 1.2
                    renderType: Text.NativeRendering
                }

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: Display.nightLightEnabled
                        ? `ACTIVE · ${Display.nightLightTemp} K`
                        : `OFF · ${Display.nightLightTemp} K PRESET`
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Math.round(9 * Theme.textScale)
                    font.letterSpacing: 0.72
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            Item { Layout.fillWidth: true }

            RowLayout {
                spacing: 8

                ToggleSwitch {
                    checked: Display.nightLightEnabled
                    onToggled: next => Display.setNightLightEnabled(next)
                }

                Icon {
                    name: "chevron_right"
                    size: Theme.iconSizes.bar ?? 18
                    color: Theme.color.textMuted
                }
            }
        }
    }
}
