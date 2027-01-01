import QtQuick
import qs.services

// Style-aware per-thread CPU activity matrix.
Item {
    id: root

    property int count: 1
    property int rows: 5
    property var usages: []
    property int revision: 0
    property real pitch: Theme.dots.specs?.bar?.pitch ?? 4
    property real dotSize: Theme.dots.specs?.bar?.size ?? 2

    readonly property int safeCount: Math.max(1, count)
    readonly property int dotCols: safeCount * 3 - 1
    readonly property real dpr: Screen.devicePixelRatio || 1

    implicitWidth: (dotCols - 1) * pitch + dotSize
    implicitHeight: (Math.max(1, rows) - 1) * pitch + dotSize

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
            cols: root.dotCols
            rows: root.rows
            pitch: root.pitch
            dotSize: root.dotSize
            round: false
            revision: root.revision
            lit: (x, y) => {
                if ((x % 3) === 2)
                    return 0;
                const idx = Math.floor(x / 3);
                const u = root.usages[idx] ?? 0;
                if (u <= 0)
                    return 0;
                const h = Math.max(1, Math.min(root.rows, Math.round((u / 100) * root.rows)));
                const thr = root.rows - h;
                if (y === thr)
                    return 2;
                if (y > thr)
                    return u >= 90 ? Theme.color.error : (u >= 75 ? Theme.color.warning : 1);
                return 0;
            }
        }
    }

    Component {
        id: barsComp

        Item {
            id: barsRoot
            readonly property real step: root.implicitWidth / root.safeCount
            readonly property real barW: Math.max(root.snap(2), root.snap(step - (Theme.style === "segmented" ? 4 : 3)))

            Repeater {
                model: root.safeCount

                Item {
                    required property int index
                    readonly property int _rev: root.revision
                    readonly property real usage: Math.max(0, Math.min(100, Number(root.usages[index] ?? 0)))
                    readonly property color barColor: usage >= 90 ? Theme.color.error
                        : (usage >= 75 ? Theme.color.warning : Theme.color.accent)

                    x: root.snap(index * barsRoot.step + (barsRoot.step - barsRoot.barW) / 2)
                    y: 0
                    width: barsRoot.barW
                    height: root.implicitHeight

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.style === "level" ? Math.min(1.5, width / 2) : 0.5
                        color: Theme.color.dotUnlit
                    }

                    Rectangle {
                        visible: parent.usage > 0
                        width: parent.width
                        height: Math.max(root.snap(2), root.snap((parent.usage / 100) * parent.height))
                        anchors.bottom: parent.bottom
                        radius: Theme.style === "level" ? Math.min(1.5, width / 2) : 0.5
                        color: parent.barColor
                    }
                }
            }
        }
    }
}
