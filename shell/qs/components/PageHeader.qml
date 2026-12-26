import QtQuick
import QtQuick.Layouts
import qs.services

// Drill-in page header: Back pill + page title + optional right-side content.
RowLayout {
    id: root

    property string title: ""
    property bool backFocused: false // accent ring on the Back pill, for hosts that take keys
    default property alias rightContent: rightSlot.data

    signal backClicked()

    spacing: 10
    Layout.leftMargin: 2
    Layout.rightMargin: 2
    Layout.topMargin: 2
    Layout.bottomMargin: 2

    Rectangle {
        id: backPill
        readonly property bool hovered: backMouse.containsMouse

        implicitHeight: Theme.component.button?.height ?? 28
        implicitWidth: backRow.implicitWidth + 16
        radius: Theme.radius.pill ?? 999
        color: hovered ? Theme.color.hover : Theme.color.tile
        border.width: Theme.hairlineWidth
        border.color: root.backFocused ? Theme.color.accent : Theme.color.hairline

        Behavior on color {
            ColorAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        RowLayout {
            id: backRow
            anchors {
                fill: parent
                leftMargin: 6
                rightMargin: 10
            }
            spacing: 4

            Icon {
                name: "arrow_back"
                size: Theme.iconSizes.bar ?? 18
                color: Theme.color.text
            }

            Text {
                text: "Back"
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }

        MouseArea {
            id: backMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.backClicked()
        }
    }

    Text {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        text: root.title
        textFormat: Text.PlainText
        color: Theme.color.text
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.title ?? 15
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }

    RowLayout {
        id: rightSlot
        spacing: 8
    }
}
