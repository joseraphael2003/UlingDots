import QtQuick
import QtQuick.Layouts
import qs.services

// One flat top-bar island: 28 px pill, single surface layer, 1 px hairline.
// Children go into a RowLayout; size follows content.
Rectangle {
    id: root

    default property alias content: row.data
    property real padX: Theme.layout.island?.padX ?? 12
    property alias spacing: row.spacing
    property bool alignRight: false

    implicitHeight: Theme.layout.island?.height ?? 28
    implicitWidth: row.implicitWidth + padX * 2
    radius: Theme.radius.island ?? (height / 2)
    color: Theme.color.surfaceShell
    border.width: Theme.hairlineWidth
    border.color: Theme.color.hairline
    clip: true

    Behavior on implicitWidth {
        NumberAnimation {
            duration: Theme.motion.standard ?? 190
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curve("enter")
        }
    }

    RowLayout {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        anchors.horizontalCenter: root.alignRight ? undefined : parent.horizontalCenter
        anchors.right: root.alignRight ? parent.right : undefined
        anchors.rightMargin: root.alignRight ? root.padX : 0
        spacing: Theme.layout.island?.gap ?? 8
    }
}
