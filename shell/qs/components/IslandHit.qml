import QtQuick
import QtQuick.Layouts
import qs.services

// Transient hover hit-target pill for flat top-bar island items.
Item {
    id: root

    default property alias content: row.data
    property real hitHeight: Theme.layout.island?.hitHeight ?? 20
    property real padX: Theme.layout.island?.hitPadX ?? 6
    property real overhang: Theme.layout.island?.hitOverhang ?? 4
    property real hoverRadius: hitHeight / 2
    property alias spacing: row.spacing
    property bool forceHover: false
    readonly property bool hovered: mouse.containsMouse || forceHover

    signal clicked(var mouse)
    signal wheeled(var wheel)

    implicitWidth: row.implicitWidth + (padX - overhang) * 2
    implicitHeight: hitHeight

    Rectangle {
        id: pillBg
        z: -1
        x: -root.overhang
        y: 0
        width: root.width + root.overhang * 2
        height: root.hitHeight
        radius: root.hoverRadius
        color: root.hovered ? Theme.color.hover : "transparent"

        Behavior on color {
            ColorAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }
    }

    RowLayout {
        id: row
        x: root.padX - root.overhang // not centred: that would land between pixels
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.layout.island?.hitGap ?? 5
    }

    MouseArea {
        id: mouse
        anchors.fill: pillBg
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onClicked: ev => root.clicked(ev)
        onWheel: ev => root.wheeled(ev)
    }
}
