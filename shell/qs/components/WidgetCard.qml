import QtQuick
import qs.services

// Shared desktop widget card surface: radius, surface fill, hairline border, and optional click target.
Rectangle {
    id: root

    property bool clickable: true
    property real pad: Theme.component.desktopWidgets?.pad ?? 14

    signal clicked

    radius: Theme.radius.outer ?? 20
    color: Theme.color.panel
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline

    MouseArea {
        anchors.fill: parent
        enabled: root.clickable
        acceptedButtons: Qt.LeftButton
        cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.clicked()
    }
}
