import QtQuick
import QtQuick.Layouts
import qs.services

// Charge level stays steady; only the terminal lights up when charging starts.
RowLayout {
    id: root

    readonly property bool chargeComplete: Power.fullyCharged && !Power.onBattery
    readonly property string statusIcon: Power.critical ? "error" : Power.low ? "warning"
        : Power.charging ? "bolt" : chargeComplete ? "check" : ""
    readonly property color statusColor: Power.critical ? Theme.color.error
        : Power.low ? Theme.color.warning
        : Power.charging || chargeComplete ? Theme.color.success
        : Theme.color.textSecondary

    Layout.fillWidth: false
    spacing: matrix.pitch - matrix.dotSize
    Accessible.ignored: true

    DotGrid {
        id: matrix

        readonly property real charge: Power.percentage * cols / 100
        readonly property int filledCols: !Power.ready || Power.percentage === 0 ? 0
            : Power.percentage === 100 ? cols
            : Math.min(cols - 1, Math.max(1, Math.floor(charge)))

        cols: Theme.dots.specs?.batteryBay?.cols ?? 10
        rows: Theme.dots.specs?.batteryBay?.rows ?? 3
        pitch: Theme.dots.specs?.batteryBay?.pitch ?? 10
        dotSize: Theme.dots.specs?.batteryBay?.size ?? 6
        accentColor: root.statusColor
        tipColor: Power.low || Power.critical || Power.charging || root.chargeComplete
            ? accentColor : Theme.color.text
        revision: filledCols
        lit: (x, y) => x >= filledCols ? 0 : x === filledCols - 1 ? 2 : 1
    }

    LedDot {
        id: terminal

        Layout.alignment: Qt.AlignVCenter
        active: Power.charging || root.chargeComplete
        activeColor: Theme.color.success

        NumberAnimation on opacity {
            running: root.visible && Power.charging && !Power.fullyCharged
            from: 0
            to: 1
            duration: Theme.motion.batteryChargeIn ?? 440
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curve("enter")
            onStopped: terminal.opacity = 1
        }
    }
}
