import QtQuick
import qs.services

// Material Symbols Rounded glyph by ligature name, e.g. Icon { name: "wifi" }.
// `fill` animates 0 -> 1 (tokens: icon.toggleFill).
Item {
    id: root

    property string name
    property real size: Theme.iconSizes.bar ?? 18
    property real fill: Theme.t.icon?.axes?.FILL ?? 0
    property int weight: Theme.t.icon?.axes?.wght ?? 400
    property int grad: Theme.t.icon?.axes?.GRAD ?? 0
    property color color: Theme.color.text

    implicitWidth: size
    implicitHeight: size

    Behavior on fill {
        NumberAnimation {
            duration: Theme.motion.quick ?? 140
        }
    }

    Text {
        anchors.centerIn: parent
        text: root.name
        color: root.color
        font.family: Theme.font.icon
        font.pixelSize: root.size
        font.variableAxes: ({
            "FILL": root.fill,
            "wght": root.weight,
            "GRAD": root.grad,
            "opsz": Math.max(20, Math.min(48, root.size))
        })
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }
}
