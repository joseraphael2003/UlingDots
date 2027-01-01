import QtQuick
import qs.services

// Status LED dot: 6 px circle in Dots/Level, 8x2.5 px bar in Segmented.
Rectangle {
    id: root

    property bool active: true
    property color activeColor: Theme.color.accent

    readonly property bool isSegmented: Theme.style === "segmented"
    readonly property var segSpec: Theme.component.styles?.segmented ?? ({})
    readonly property real baseSize: Theme.component.ledDot ?? 6

    implicitWidth: isSegmented ? (segSpec.ledWidth ?? 8) : baseSize
    implicitHeight: isSegmented ? (segSpec.ledHeight ?? 2.5) : baseSize
    radius: isSegmented ? (segSpec.ledRadius ?? 1) : (implicitWidth / 2)
    color: active ? activeColor : Theme.color.dotUnlit

    Behavior on color {
        ColorAnimation {
            duration: Theme.motion.quick ?? 140
        }
    }
}
