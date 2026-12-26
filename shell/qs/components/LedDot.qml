import QtQuick
import qs.services

// 6 px status LED dot: accent (or semantic color) when active, unlit dot color when dim.
Rectangle {
    id: root

    property bool active: true
    property color activeColor: Theme.color.accent

    implicitWidth: Theme.component.ledDot ?? 6
    implicitHeight: implicitWidth
    radius: implicitWidth / 2
    color: active ? activeColor : Theme.color.dotUnlit

    Behavior on color {
        ColorAnimation {
            duration: Theme.motion.quick ?? 140
        }
    }
}
