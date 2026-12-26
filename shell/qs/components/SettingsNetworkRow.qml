import QtQuick
import QtQuick.Layouts
import qs.services

// A clickable list row: type icon, name, status and a chevron.
Item {
    id: root

    required property string iconName
    required property string label
    property string status: ""
    property bool divider: true
    signal clicked()

    readonly property var metrics: Theme.component.settings ?? ({})

    Layout.fillWidth: true
    implicitHeight: metrics.rowHeight ?? 44
    activeFocusOnTab: true

    Accessible.role: Accessible.Button
    Accessible.name: status ? `${label}, ${status}` : label
    Accessible.onPressAction: clicked()
    Keys.onSpacePressed: if (!event.isAutoRepeat) clicked()
    Keys.onReturnPressed: if (!event.isAutoRepeat) clicked()
    Keys.onEnterPressed: if (!event.isAutoRepeat) clicked()

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -(root.metrics.navPadX ?? 8)
        anchors.rightMargin: anchors.leftMargin
        anchors.topMargin: root.metrics.navItemGap ?? 2
        anchors.bottomMargin: anchors.topMargin
        radius: Theme.radius.control ?? 8
        color: mouse.containsMouse ? Theme.color.hover : "transparent"
        border.width: root.activeFocus ? Theme.hairlineWidth : 0
        border.color: Theme.color.accent
    }

    HDivider {
        anchors.top: parent.top
        width: parent.width
        visible: root.divider
    }

    RowLayout {
        anchors.fill: parent
        spacing: root.metrics.rowPadX ?? 12

        Icon {
            name: root.iconName
            size: Theme.iconSizes.control ?? 20
            color: Theme.color.textSecondary
        }

        Text {
            Layout.fillWidth: true
            text: root.label
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.color.text
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.body ?? 13
        }

        Text {
            visible: root.status.length > 0
            text: root.status
            textFormat: Text.PlainText
            color: Theme.color.textSecondary
            font.family: Theme.font.ui
            font.pixelSize: Theme.fontSizes.ui.caption ?? 11
        }

        Icon {
            name: "chevron_right"
            size: Theme.iconSizes.menu ?? 16
            color: Theme.color.textSecondary
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
