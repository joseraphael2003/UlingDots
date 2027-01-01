import QtQuick
import qs.services

// Style-aware horizontal meter (and forecast range bar).
// Draws Dots (pixel-identical to DotGrid), Segmented bars, or a solid Level bar per Theme.style.
Item {
    id: root

    property real value: 0
    property bool hasData: true
    property bool tip: false
    property bool range: false
    property real from: 0
    property real to: 0

    property int cols: 0
    property int rows: 2
    property real pitch: Theme.dots.specs?.bar?.pitch ?? 4
    property real dotSize: Theme.dots.specs?.bar?.size ?? 2
    property bool round: false
    property int revision: 0

    property color fillColor: Theme.color.accent
    property color tipColor: Theme.color.text
    property color unlitColor: Theme.color.dotUnlit
    property string style: Theme.style

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real clampedValue: Math.max(0, Math.min(1, value))
    readonly property real clampedFrom: Math.max(0, Math.min(1, from))
    readonly property real clampedTo: Math.max(clampedFrom, Math.min(1, to))
    readonly property int effectiveCols: cols > 0 ? cols : Math.max(1, Math.floor((Math.max(dotSize, width) - dotSize) / pitch) + 1)
    readonly property real dotsHeight: (Math.max(1, rows) - 1) * pitch + dotSize
    readonly property real dotsWidth: (effectiveCols - 1) * pitch + dotSize

    implicitWidth: cols > 0 ? dotsWidth : 120
    implicitHeight: dotsHeight

    function snap(v) {
        return Math.round(v * dpr) / dpr;
    }

    Loader {
        anchors.fill: parent
        sourceComponent: root.style === "segmented" ? segmentedComp
            : root.style === "level" ? levelComp
            : dotsComp
    }

    Component {
        id: dotsComp

        DotGrid {
            cols: root.effectiveCols
            rows: root.rows
            pitch: root.pitch
            dotSize: root.dotSize
            round: root.round
            unlitColor: root.unlitColor
            accentColor: root.fillColor
            tipColor: root.tipColor
            revision: root.revision
                + Math.round(root.clampedValue * 1000)
                + (root.hasData ? 2000 : 0)
                + (root.range ? 4000 + Math.round(root.clampedFrom * 100) * 10 + Math.round(root.clampedTo * 100) * 10000 : 0)
                + (root.tip ? 8000 : 0)
            lit: (x, y) => {
                if (!root.hasData)
                    return 0;
                if (root.range) {
                    const last = Math.max(0, root.effectiveCols - 1);
                    const c0 = Math.floor(root.clampedFrom * last);
                    const c1 = Math.ceil(root.clampedTo * last);
                    if (x < c0 || x > c1)
                        return 0;
                    return (root.tip && x === c1) ? 2 : 1;
                }
                const litCols = Math.max(0, Math.min(root.effectiveCols, Math.round(root.clampedValue * root.effectiveCols)));
                if (x >= litCols)
                    return 0;
                return (root.tip && x === litCols - 1) ? 2 : 1;
            }
        }
    }

    Component {
        id: segmentedComp

        Item {
            readonly property var spec: Theme.component.styles?.segmented ?? ({})
            readonly property real barW: root.snap(spec.barWidth ?? 4)
            readonly property real minGap: root.snap(spec.barGap ?? 2)
            readonly property real barR: spec.barRadius ?? 0.5
            readonly property real maxH: root.range ? (spec.rangeHeight ?? 6) : (spec.barHeight ?? 10)
            readonly property real barH: root.snap(Math.max(1, Math.min(maxH, height > 0 ? height : root.dotsHeight)))
            readonly property int segCols: width > 0
                ? (width < (barW * 3 + minGap * 2) && root.cols > 0
                    ? root.cols
                    : Math.max(1, Math.floor((width + minGap) / (barW + minGap))))
                : Math.max(1, root.effectiveCols)
            readonly property real step: barW + minGap
            readonly property int litCols: !root.hasData ? 0 : Math.max(0, Math.min(segCols, Math.round(root.clampedValue * segCols)))
            readonly property int c0: Math.floor(root.clampedFrom * Math.max(0, segCols - 1))
            readonly property int c1: Math.ceil(root.clampedTo * Math.max(0, segCols - 1))

            Repeater {
                model: parent.segCols

                Rectangle {
                    required property int index
                    readonly property var segRoot: parent
                    readonly property bool isLit: {
                        if (!root.hasData)
                            return false;
                        if (root.range)
                            return index >= segRoot.c0 && index <= segRoot.c1;
                        return index < segRoot.litCols;
                    }
                    readonly property bool isTip: {
                        if (!root.hasData || !root.tip || !isLit)
                            return false;
                        return root.range ? index === segRoot.c1 : index === segRoot.litCols - 1;
                    }

                    x: root.snap(index * segRoot.step)
                    y: root.snap((segRoot.height - segRoot.barH) / 2)
                    width: segRoot.segCols === 1 ? segRoot.width : segRoot.barW
                    height: segRoot.barH
                    radius: Math.min(segRoot.barR, height / 2)
                    color: !isLit ? root.unlitColor : (isTip ? root.tipColor : root.fillColor)
                }
            }
        }
    }

    Component {
        id: levelComp

        Item {
            readonly property var spec: Theme.component.styles?.level ?? ({})
            readonly property real maxH: root.range ? (spec.rangeHeight ?? 6) : (spec.barHeight ?? 8)
            readonly property real barH: root.snap(Math.max(1, Math.min(maxH, height > 0 ? height : root.dotsHeight)))
            readonly property real barR: Math.min(spec.barRadius ?? 2, barH / 2)

            Rectangle {
                id: track
                width: parent.width
                height: parent.barH
                anchors.verticalCenter: parent.verticalCenter
                radius: parent.barR
                color: root.unlitColor
            }

            Rectangle {
                visible: root.hasData && width > 0
                x: root.range ? root.snap(parent.width * root.clampedFrom) : 0
                width: root.range
                    ? Math.max(parent.barH, root.snap(parent.width * (root.clampedTo - root.clampedFrom)))
                    : root.snap(parent.width * root.clampedValue)
                height: parent.barH
                anchors.verticalCenter: parent.verticalCenter
                radius: parent.barR
                color: root.fillColor
            }

            Rectangle {
                visible: root.hasData && root.tip && (root.range ? true : root.clampedValue > 0)
                width: root.snap(spec.tipWidth ?? 2)
                height: root.snap(Math.min(Math.max(parent.barH, root.height), spec.tipHeight ?? 12))
                radius: Math.min(spec.tipRadius ?? 1, width / 2)
                color: root.tipColor
                x: {
                    const edge = root.range
                        ? root.snap(parent.width * root.clampedTo)
                        : root.snap(parent.width * root.clampedValue);
                    return Math.max(0, Math.min(parent.width - width, edge - width));
                }
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
