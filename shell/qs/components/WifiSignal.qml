import QtQuick
import qs.services

// Style-aware 4-bar Wi-Fi signal indicator.
Item {
    id: root

    property int bars: 0
    property bool connected: false

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real pitch: Theme.dots.specs?.status?.pitch ?? 3
    readonly property real dotSize: Theme.dots.specs?.status?.size ?? 2

    implicitWidth: (7 - 1) * pitch + dotSize
    implicitHeight: (4 - 1) * pitch + dotSize

    function snap(v) {
        return Math.round(v * dpr) / dpr;
    }

    Loader {
        anchors.fill: parent
        sourceComponent: Theme.style === "dots" ? dotsComp : barsComp
    }

    Component {
        id: dotsComp

        DotGrid {
            cols: 7
            rows: 4
            pitch: root.pitch
            dotSize: root.dotSize
            round: false
            revision: root.bars + (root.connected ? 10 : 0)
            lit: (x, y) => {
                if (x % 2 === 1)
                    return 0;
                const barIdx = Math.floor(x / 2) + 1;
                const thr = 4 - barIdx;
                if (y < thr || barIdx > root.bars)
                    return 0;
                return root.connected ? 1 : 2;
            }
        }
    }

    Component {
        id: barsComp

        Item {
            readonly property real barW: root.snap(Theme.style === "segmented" ? 3 : 3)
            readonly property real gap: root.snap(2)
            readonly property real step: barW + gap

            Repeater {
                model: 4

                Rectangle {
                    required property int index
                    readonly property bool isLit: (index + 1) <= root.bars
                    readonly property real h: root.snap(((index + 1) / 4) * root.implicitHeight)

                    x: root.snap(index * parent.step)
                    y: root.snap(root.implicitHeight - h)
                    width: parent.barW
                    height: Math.max(root.snap(2), h)
                    radius: Theme.style === "level" ? Math.min(1, width / 2) : 0.5
                    color: !isLit ? Theme.color.dotUnlit
                        : (root.connected ? Theme.color.accent : Theme.color.text)
                }
            }
        }
    }
}
