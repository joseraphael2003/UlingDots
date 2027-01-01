import QtQuick
import QtQuick.Layouts
import qs.services

// 56px 2x2 Quick Settings split toggle tile matching .split-toggle in shared.css.
// Left zone toggles state; 32px right chevron zone drills in.
Rectangle {
    id: root

    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property bool on: false
    property bool enabled: true
    property bool showChevron: true

    signal toggled()
    signal drilled()

    readonly property bool mainHovered: mainMouse.containsMouse
    readonly property bool chevHovered: chevMouse.containsMouse

    implicitHeight: Theme.component.controlCenter?.splitToggleHeight ?? 56
    radius: Theme.radius.tile ?? 12
    clip: true
    opacity: 1.0
    color: !enabled ? Theme.color.surface : (on ? Theme.color.accent : Theme.color.tile)
    border.width: (on && enabled) ? 0 : Theme.hairlineWidth
    border.color: (on && enabled) ? "transparent" : Theme.color.hairline

    Behavior on color {
        ColorAnimation {
            duration: Theme.motion.quick ?? 140
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Main toggle half
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Rectangle {
                anchors.fill: parent
                color: (root.mainHovered && root.enabled)
                    ? (root.on ? Theme.color.accentHover : Theme.color.hover)
                    : "transparent"

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }
            }

            RowLayout {
                anchors {
                    fill: parent
                    leftMargin: Theme.textScale >= 1.2 ? 8 : 12
                    rightMargin: Theme.textScale >= 1.2 ? 6 : 8
                }
                spacing: Theme.textScale >= 1.2 ? 8 : 10

                Icon {
                    name: root.iconName
                    size: Theme.iconSizes.control ?? 20
                    fill: root.on && root.enabled ? 1 : 0
                    color: !root.enabled ? Theme.color.textMuted : (root.on ? Theme.color.textOnAccent : Theme.color.textSecondary)
                }

                Column {
                    Layout.fillWidth: true
                    spacing: 3

                    Text {
                        width: parent.width
                        text: root.title
                        textFormat: Text.PlainText
                        color: !root.enabled ? Theme.color.textMuted : (root.on ? Theme.color.textOnAccent : Theme.color.text)
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                        fontSizeMode: Text.HorizontalFit // "Night Light" at the largest text size
                        minimumPixelSize: 13
                        elide: Text.ElideRight
                        lineHeight: 1.1
                        renderType: Text.NativeRendering
                    }

                    Text {
                        width: parent.width
                        visible: text.length > 0
                        text: root.subtitle
                        textFormat: Text.PlainText
                        color: !root.enabled ? Theme.color.textMuted : (root.on ? Theme.color.textOnAccent : Theme.color.textMuted)
                        font.family: Theme.font.mono
                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        font.features: ({ "tnum": 1 })
                        elide: Text.ElideRight
                        lineHeight: 1.1
                        renderType: Text.NativeRendering
                    }
                }
            }

            MouseArea {
                id: mainMouse
                anchors.fill: parent
                enabled: root.enabled
                hoverEnabled: true
                cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.toggled()
            }
        }

        // Hairline divider
        Rectangle {
            visible: root.showChevron
            Layout.fillHeight: true
            implicitWidth: Theme.hairlineWidth
            color: root.on ? Theme.color.hairlineFocus : Theme.color.divider
        }

        // Right drill-in chevron zone
        Item {
            visible: root.showChevron
            Layout.fillHeight: true
            implicitWidth: Theme.textScale >= 1.2 ? 26 : (Theme.component.controlCenter?.splitToggleChevWidth ?? 32)

            Rectangle {
                anchors.fill: parent
                color: (root.chevHovered && root.enabled)
                    ? (root.on ? Theme.color.accentHover : Theme.color.hover)
                    : "transparent"

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.motion.instant ?? 80
                    }
                }
            }

            Icon {
                anchors.centerIn: parent
                name: "chevron_right"
                size: Theme.iconSizes.control ?? 20
                color: !root.enabled ? Theme.color.textMuted : (root.on ? Theme.color.textOnAccent : Theme.color.textMuted)
            }

            MouseArea {
                id: chevMouse
                anchors.fill: parent
                enabled: root.enabled
                hoverEnabled: true
                cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.drilled()
            }
        }
    }
}
