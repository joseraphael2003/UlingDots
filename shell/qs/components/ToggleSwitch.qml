import QtQuick
import qs.services

// 36x20 pill switch (Theme.component.switch). Direct interactive control.
Rectangle {
    id: root

    property bool checked: false
    property bool enabled: true
    readonly property bool hovered: mouse.containsMouse

    signal toggled(bool nextChecked)

    readonly property real swW: Theme.component.switch?.width ?? 36
    readonly property real swH: Theme.component.switch?.height ?? 20
    readonly property real knobSize: Theme.component.switch?.knob ?? 14
    readonly property real pad: Math.round((swH - knobSize) / 2)

    implicitWidth: swW
    implicitHeight: swH
    radius: Theme.radius.pill ?? 999
    opacity: enabled ? 1.0 : 0.45

    color: checked
        ? (hovered && enabled ? Qt.lighter(Theme.color.accent, 1.08) : Theme.color.accent)
        : (hovered && enabled ? Theme.color.hover : Theme.color.well)
    border.width: checked ? 0 : Theme.hairlineWidth
    border.color: checked ? "transparent" : Theme.color.hairlineFocus

    Behavior on color {
        ColorAnimation {
            duration: Theme.motion.instant ?? 80
        }
    }

    Rectangle {
        id: knob
        width: root.knobSize
        height: root.knobSize
        radius: Theme.radius.pill ?? 999
        y: root.pad
        x: root.checked ? (root.width - root.pad - width) : root.pad
        color: root.checked ? Theme.color.textOnAccent : Theme.color.textSecondary

        Behavior on x {
            NumberAnimation {
                duration: Theme.motion.quick ?? 140
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.motion.quick ?? 140
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.toggled(!root.checked)
    }
}
