import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import qs.services

// Inline 5-unit battery meter + percentage for top islands.
RowLayout {
    id: root

    readonly property var dev: UPower.displayDevice
    readonly property bool ready: !!(dev && dev.ready && dev.isPresent)
    readonly property int percentage: {
        if (!ready)
            return 0;
        const raw = dev.percentage;
        const pct = (raw > 0 && raw <= 1.0) ? raw * 100 : raw;
        return Math.max(0, Math.min(100, Math.round(pct)));
    }
    readonly property bool charging: ready && dev.state === UPowerDeviceState.Charging
    readonly property bool low: ready && !charging && percentage <= 20
    readonly property bool critical: ready && !charging && percentage <= 10
    readonly property int litCount: (!ready || percentage <= 0) ? 0 : Math.max(1, Math.min(5, Math.round(percentage / 20)))
    readonly property color fillColor: root.critical ? Theme.color.error
        : root.low ? Theme.color.warning
        : root.charging ? Theme.color.success
        : Theme.color.text
    readonly property real barPitch: Theme.dots.specs?.bar?.pitch ?? 4
    readonly property real barDotSize: Theme.dots.specs?.bar?.size ?? 2

    spacing: Theme.layout.island?.batGap ?? 6

    Loader {
        sourceComponent: Theme.style === "segmented" ? segComp
            : Theme.style === "level" ? levelComp
            : dotsComp
    }

    Component {
        id: dotsComp

        DotGrid {
            cols: 5
            rows: 1
            pitch: root.barPitch
            dotSize: root.barDotSize
            round: false
            revision: root.percentage + (root.charging ? 1000 : 0) + (root.ready ? 10000 : 0)
            lit: (x, y) => {
                if (x >= root.litCount)
                    return 0;
                if (root.critical)
                    return Theme.color.error;
                if (root.low)
                    return Theme.color.warning;
                if (root.charging)
                    return x === root.litCount - 1 ? 2 : Theme.color.success;
                return 2;
            }
        }
    }

    Component {
        id: segComp

        Item {
            implicitWidth: 22
            implicitHeight: 10

            Rectangle {
                id: segFrame
                width: 19
                height: 10
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                border.width: 1
                border.color: Theme.color.hairlineFocus
                radius: 2

                Repeater {
                    model: 5

                    Rectangle {
                        required property int index
                        x: 2 + index * 3
                        y: 2
                        width: 2
                        height: 6
                        radius: 0.5
                        color: index < root.litCount ? root.fillColor : Theme.color.dotUnlit
                    }
                }
            }

            Rectangle {
                x: segFrame.width + 1
                width: 2
                height: 4
                anchors.verticalCenter: parent.verticalCenter
                radius: 0.5
                color: root.charging ? Theme.color.success : Theme.color.textMuted
            }
        }
    }

    Component {
        id: levelComp

        Item {
            implicitWidth: 22
            implicitHeight: 10

            Rectangle {
                id: lvlFrame
                width: 19
                height: 10
                anchors.verticalCenter: parent.verticalCenter
                color: "transparent"
                border.width: 1
                border.color: Theme.color.textSecondary
                radius: 2

                Rectangle {
                    visible: root.ready && root.percentage > 0
                    x: 2
                    y: 2
                    width: Math.max(2, Math.round(15 * (root.percentage / 100)))
                    height: 6
                    radius: 1
                    color: root.fillColor
                }
            }

            Rectangle {
                x: lvlFrame.width + 1
                width: 2
                height: 4
                anchors.verticalCenter: parent.verticalCenter
                radius: 0.5
                color: root.charging ? Theme.color.success : Theme.color.textSecondary
            }
        }
    }

    Text {
        text: root.ready ? `${root.percentage}%` : "--%"
        textFormat: Text.PlainText
        color: !root.ready
            ? Theme.color.textMuted
            : root.critical
                ? Theme.color.errorText
                : root.low
                    ? Theme.color.warningText
                    : Theme.color.text
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }
}
