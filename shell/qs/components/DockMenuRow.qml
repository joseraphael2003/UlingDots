import QtQuick
import QtQuick.Layouts
import qs.services

Rectangle {
    id: root

    property bool active: false
    readonly property bool hovered: enabled && rowMouse.containsMouse
    default property alias leftContent: leftRow.data
    property string trailingText: ""
    readonly property int padX: Theme.component.dockMenu?.itemPadX ?? 10
    signal triggered()

    Layout.fillWidth: true
    implicitHeight: Theme.component.dockMenu?.itemHeight ?? 30
    radius: Theme.radius.control ?? 8
    color: (active || hovered || activeFocus) ? Theme.color.hover : "transparent"

    Behavior on color {
        ColorAnimation {
            duration: Theme.motion.instant ?? 80
        }
    }

    RowLayout {
        anchors {
            fill: parent
            leftMargin: root.padX
            rightMargin: root.padX
        }
        spacing: Theme.layout.island?.gap ?? 8

        RowLayout {
            id: leftRow
            Layout.fillWidth: true
            spacing: Theme.layout.island?.gap ?? 8
        }

        Text {
            visible: root.trailingText.length > 0
            text: root.trailingText
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.features: ({ "tnum": 1 })
            lineHeight: 1.0
            renderType: Text.NativeRendering
        }
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.triggered()
    }
}
