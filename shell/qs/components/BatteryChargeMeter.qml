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
    readonly property int bayCols: Theme.dots.specs?.batteryBay?.cols ?? 10
    readonly property int bayRows: Theme.dots.specs?.batteryBay?.rows ?? 3
    readonly property real bayPitch: Theme.dots.specs?.batteryBay?.pitch ?? 10
    readonly property real bayDotSize: Theme.dots.specs?.batteryBay?.size ?? 6
    readonly property real bayWidth: (bayCols - 1) * bayPitch + bayDotSize
    readonly property real bayHeight: (bayRows - 1) * bayPitch + bayDotSize
    readonly property real norm: !Power.ready || Power.percentage <= 0 ? 0
        : Math.max(0, Math.min(1, Power.percentage / 100))

    Layout.fillWidth: false
    spacing: Theme.style === "dots" ? (bayPitch - bayDotSize) : 0
    Accessible.ignored: true

    Loader {
        sourceComponent: Theme.style === "segmented" ? segComp
            : Theme.style === "level" ? levelComp
            : dotsComp
    }

    Component {
        id: dotsComp

        DotGrid {
            readonly property real charge: Power.percentage * cols / 100
            readonly property int filledCols: !Power.ready || Power.percentage === 0 ? 0
                : Power.percentage === 100 ? cols
                : Math.min(cols - 1, Math.max(1, Math.floor(charge)))

            cols: root.bayCols
            rows: root.bayRows
            pitch: root.bayPitch
            dotSize: root.bayDotSize
            accentColor: root.statusColor
            tipColor: Power.low || Power.critical || Power.charging || root.chargeComplete
                ? accentColor : Theme.color.text
            revision: filledCols
            lit: (x, y) => x >= filledCols ? 0 : x === filledCols - 1 ? 2 : 1
        }
    }

    Component {
        id: segComp

        Item {
            readonly property var spec: Theme.component.styles?.segmented ?? ({})
            readonly property int cols: spec.batteryCols ?? 10
            readonly property real pad: spec.batteryPad ?? 3
            readonly property real capW: spec.batteryCapWidth ?? 2.5
            readonly property real bodyW: root.bayWidth - capW - 2
            readonly property real bodyH: Math.min(22, root.bayHeight)
            readonly property real cellGap: 2
            readonly property real cellW: Math.max(2, (bodyW - pad * 2 - (cols - 1) * cellGap) / cols)
            readonly property real cellH: Math.max(4, bodyH - pad * 2)
            readonly property int litCols: !Power.ready || Power.percentage === 0 ? 0
                : Power.percentage === 100 ? cols
                : Math.min(cols - 1, Math.max(1, Math.floor(root.norm * cols)))

            implicitWidth: root.bayWidth + (Theme.component.ledDot ?? 6) + (root.bayPitch - root.bayDotSize)
            implicitHeight: root.bayHeight

            Rectangle {
                id: segBody
                width: parent.bodyW
                height: parent.bodyH
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                border.width: Theme.hairlineWidth
                border.color: Theme.color.hairlineFocus
                radius: spec.batteryRadius ?? 3

                Repeater {
                    model: segBody.parent.cols

                    Rectangle {
                        required property int index
                        readonly property var bRoot: segBody.parent

                        x: bRoot.pad + index * (bRoot.cellW + bRoot.cellGap)
                        y: bRoot.pad
                        width: bRoot.cellW
                        height: bRoot.cellH
                        radius: spec.barRadius ?? 0.5
                        color: index < bRoot.litCols ? root.statusColor : Theme.color.dotUnlit
                    }
                }
            }

            Rectangle {
                x: segBody.width + 2
                anchors.verticalCenter: parent.verticalCenter
                width: parent.capW
                height: Math.max(6, Math.round(parent.bodyH * 0.45))
                radius: 1
                color: Power.charging || root.chargeComplete ? Theme.color.success : Theme.color.textMuted
            }
        }
    }

    Component {
        id: levelComp

        Item {
            readonly property var spec: Theme.component.styles?.level ?? ({})
            readonly property real pad: spec.batteryPad ?? 3
            readonly property real capW: spec.batteryCapWidth ?? 2.5
            readonly property real bodyW: root.bayWidth - capW - 2
            readonly property real bodyH: Math.min(22, root.bayHeight)
            readonly property real innerMax: Math.max(0, bodyW - pad * 2)

            implicitWidth: root.bayWidth + (Theme.component.ledDot ?? 6) + (root.bayPitch - root.bayDotSize)
            implicitHeight: root.bayHeight

            Rectangle {
                id: lvlBody
                width: parent.bodyW
                height: parent.bodyH
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                border.width: spec.batteryBorder ?? 1.5
                border.color: Theme.color.textSecondary
                radius: spec.batteryRadius ?? 3

                Rectangle {
                    visible: root.norm > 0
                    x: lvlBody.parent.pad
                    y: lvlBody.parent.pad
                    width: Math.max(2, Math.round(lvlBody.parent.innerMax * root.norm))
                    height: Math.max(2, lvlBody.height - lvlBody.parent.pad * 2)
                    radius: Math.max(1, (spec.batteryRadius ?? 3) - 1.5)
                    color: root.statusColor
                }
            }

            Rectangle {
                x: lvlBody.width + 2
                anchors.verticalCenter: parent.verticalCenter
                width: parent.capW
                height: Math.max(6, Math.round(parent.bodyH * 0.36))
                radius: 1
                color: Power.charging || root.chargeComplete ? Theme.color.success : Theme.color.textSecondary
            }
        }
    }

    LedDot {
        id: terminal

        visible: Theme.style === "dots"
        Layout.alignment: Qt.AlignVCenter
        active: Power.charging || root.chargeComplete
        activeColor: Theme.color.success

        NumberAnimation on opacity {
            running: root.visible && Theme.style === "dots" && Power.charging && !Power.fullyCharged
            from: 0
            to: 1
            duration: Theme.motion.batteryChargeIn ?? 440
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curve("enter")
            onStopped: terminal.opacity = 1
        }
    }
}
