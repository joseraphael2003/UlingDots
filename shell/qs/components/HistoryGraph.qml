import QtQuick
import QtQuick.Shapes
import qs.services

// Style-aware history sparkline.
// Dots: DotGrid with bright tip. Segmented: 2 px columns on a hairline baseline. Level: 1.5 px line over flat 12% fill.
Item {
    id: root

    property var values: []
    property real maxValue: 100
    property bool hasData: true
    property bool precomputed: false
    property int revision: 0

    property int cols: 40
    property int rows: 5
    property real pitch: Theme.dots.specs?.bar?.pitch ?? 4
    property real dotSize: Theme.dots.specs?.bar?.size ?? 2

    property color fillColor: Theme.color.accent
    property color tipColor: Theme.color.text
    property color unlitColor: Theme.color.dotUnlit

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real dotsWidth: (Math.max(1, cols) - 1) * pitch + dotSize
    readonly property real dotsHeight: (Math.max(1, rows) - 1) * pitch + dotSize

    implicitWidth: dotsWidth
    implicitHeight: dotsHeight

    function snap(v) {
        return Math.round(v * dpr) / dpr;
    }

    function normalizedAt(idx, total) {
        const arr = root.values;
        if (!root.hasData || !arr || arr.length === 0)
            return 0;
        const sampleIdx = Math.max(0, Math.min(arr.length - 1, Math.floor((idx / Math.max(1, total)) * arr.length)));
        const raw = Number(arr[sampleIdx] ?? 0);
        if (raw <= 0 || isNaN(raw))
            return 0;
        const denom = root.precomputed ? Math.max(1, root.rows) : Math.max(1, root.maxValue);
        return Math.max(0, Math.min(1, raw / denom));
    }

    Loader {
        anchors.fill: parent
        sourceComponent: Theme.style === "segmented" ? segmentedComp
            : Theme.style === "level" ? levelComp
            : dotsComp
    }

    Component {
        id: dotsComp

        DotGrid {
            cols: root.cols
            rows: root.rows
            pitch: root.pitch
            dotSize: root.dotSize
            round: false
            unlitColor: root.unlitColor
            accentColor: root.fillColor
            tipColor: root.tipColor
            revision: root.revision + (root.hasData ? 10000 : 0) + (root.values ? root.values.length : 0)
            lit: (x, y) => {
                if (!root.hasData || !root.values || root.values.length === 0)
                    return 0;
                const sampleIdx = (root.precomputed || root.values.length === root.cols)
                    ? x
                    : Math.max(0, Math.min(root.values.length - 1, Math.floor((x / Math.max(1, root.cols)) * root.values.length)));
                const v = root.values[sampleIdx] ?? 0;
                if (v <= 0)
                    return 0;
                const h = root.precomputed
                    ? Math.max(0, Math.min(root.rows, Math.round(v)))
                    : Math.max(1, Math.min(root.rows, Math.round((v / Math.max(1, root.maxValue)) * root.rows)));
                if (h <= 0)
                    return 0;
                const thr = root.rows - h;
                if (y === thr)
                    return 2;
                return y > thr ? 1 : 0;
            }
        }
    }

    Component {
        id: segmentedComp

        Item {
            readonly property var spec: Theme.component.styles?.segmented ?? ({})
            readonly property real barW: root.snap(spec.sparkBarWidth ?? 2)
            readonly property real minGap: root.snap(spec.sparkBarGap ?? 2)
            readonly property real barR: spec.barRadius ?? 0.5
            readonly property int segCols: Math.max(1, Math.floor((Math.max(barW, width) + minGap) / (barW + minGap)))
            readonly property real step: barW + minGap
            readonly property real availH: Math.max(2, height - 2)

            Rectangle {
                width: parent.width
                height: 1
                anchors.bottom: parent.bottom
                color: Theme.color.divider
            }

            Repeater {
                model: parent.segCols

                Rectangle {
                    required property int index
                    readonly property var segRoot: parent
                    readonly property int _rev: root.revision
                    readonly property real norm: root.normalizedAt(index, segRoot.segCols)

                    visible: norm > 0
                    x: root.snap(index * segRoot.step)
                    width: segRoot.barW
                    height: Math.max(root.snap(2), root.snap(norm * segRoot.availH))
                    y: root.snap(segRoot.height - 1 - height)
                    radius: barR
                    color: root.fillColor
                }
            }
        }
    }

    Component {
        id: levelComp

        Item {
            id: levelRoot
            readonly property var spec: Theme.component.styles?.level ?? ({})
            readonly property real strokeW: spec.sparkStroke ?? 1.5
            readonly property real fillAlpha: spec.sparkFillOpacity ?? 0.12
            readonly property int _rev: root.revision
            readonly property var pathData: {
                const _r = _rev;
                const arr = root.values;
                const w = width;
                const h = height;
                if (!root.hasData || !arr || arr.length === 0 || w <= 0 || h <= 0)
                    return { line: "", area: "" };
                const denom = root.precomputed ? Math.max(1, root.rows) : Math.max(1, root.maxValue);
                const n = arr.length;
                const padTop = strokeW;
                const padBot = strokeW;
                const usableH = Math.max(1, h - padTop - padBot);
                let pts = [];
                for (let i = 0; i < n; i++) {
                    const x = n > 1 ? (i / (n - 1)) * w : w;
                    const raw = Number(arr[i] ?? 0);
                    const norm = raw > 0 && !isNaN(raw) ? Math.max(0, Math.min(1, raw / denom)) : 0;
                    const y = h - padBot - norm * usableH;
                    pts.push(x.toFixed(1) + " " + y.toFixed(1));
                }
                const line = "M " + pts.join(" L ");
                const area = line + " L " + w.toFixed(1) + " " + h.toFixed(1) + " L 0 " + h.toFixed(1) + " Z";
                return { line: line, area: area };
            }

            Shape {
                anchors.fill: parent
                visible: levelRoot.pathData.line.length > 0

                ShapePath {
                    strokeWidth: 0
                    strokeColor: "transparent"
                    fillColor: Qt.rgba(root.fillColor.r, root.fillColor.g, root.fillColor.b, levelRoot.fillAlpha)
                    PathSvg {
                        path: levelRoot.pathData.area
                    }
                }

                ShapePath {
                    strokeWidth: levelRoot.strokeW
                    strokeColor: root.fillColor
                    fillColor: "transparent"
                    joinStyle: ShapePath.RoundJoin
                    capStyle: ShapePath.RoundCap
                    PathSvg {
                        path: levelRoot.pathData.line
                    }
                }
            }
        }
    }
}
