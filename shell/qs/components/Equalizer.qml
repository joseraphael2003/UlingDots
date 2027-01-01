import QtQuick
import qs.services

// Style-aware media equalizer. Animates strictly via external `phase` while playing.
Item {
    id: root

    property bool active: true
    property bool playing: false
    property bool tip: false
    property int phase: 0
    property int cols: 9
    property int rows: 5
    property real pitch: Theme.dots.specs?.bar?.pitch ?? 4
    property real dotSize: Theme.dots.specs?.bar?.size ?? 2
    property color fillColor: Theme.color.accent
    property color tipColor: Theme.color.text
    property color unlitColor: Theme.color.dotUnlit
    property var heightFn: null

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real dotsWidth: (cols - 1) * pitch + dotSize
    readonly property real dotsHeight: (rows - 1) * pitch + dotSize

    implicitWidth: dotsWidth
    implicitHeight: dotsHeight

    function snap(v) {
        return Math.round(v * dpr) / dpr;
    }

    function levelAt(x) {
        if (!root.active)
            return 0;
        if (root.heightFn)
            return root.heightFn(x, root.phase, root.playing);
        if (!root.playing)
            return 1;
        const pattern = [1, 2, 3, 4, 5, 4, 3, 2, 1];
        return Math.max(1, Math.min(root.rows, pattern[(x + root.phase) % pattern.length]));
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
            revision: root.phase + (root.playing ? 100 : 0) + (root.active ? 1000 : 0)
            lit: (x, y) => {
                if (!root.active)
                    return 0;
                const h = root.levelAt(x);
                if (root.tip) {
                    const thr = root.rows - h;
                    if (y === thr)
                        return 2;
                    return y > thr ? 1 : 0;
                }
                return (root.rows - y) <= h ? 1 : 0;
            }
        }
    }

    Component {
        id: segmentedComp

        Item {
            readonly property var spec: Theme.component.styles?.segmented ?? ({})
            readonly property real barW: root.snap(spec.eqBarWidth ?? 2)
            readonly property real gap: root.snap(spec.eqBarGap ?? 2)
            readonly property real step: barW + gap

            Repeater {
                model: root.cols

                Rectangle {
                    required property int index
                    readonly property var eqRoot: parent
                    readonly property int _ph: root.phase
                    readonly property real lvl: root.levelAt(index)

                    x: root.snap(index * eqRoot.step)
                    width: eqRoot.barW
                    height: root.active ? Math.max(root.snap(3), root.snap((lvl / Math.max(1, root.rows)) * root.dotsHeight)) : 0
                    y: root.snap(root.dotsHeight - height)
                    radius: Math.min(eqRoot.spec.barRadius ?? 0.5, width / 2)
                    color: root.fillColor
                }
            }
        }
    }

    Component {
        id: levelComp

        Item {
            readonly property var spec: Theme.component.styles?.level ?? ({})
            readonly property real barW: root.snap(spec.eqBarWidth ?? 3)
            readonly property real gap: root.snap(spec.eqBarGap ?? 2)
            readonly property real step: barW + gap
            readonly property real totalW: root.cols * step - gap
            readonly property real offsetX: Math.max(0, root.snap((root.width - totalW) / 2))

            Repeater {
                model: root.cols

                Rectangle {
                    required property int index
                    readonly property var eqRoot: parent
                    readonly property int _ph: root.phase
                    readonly property real lvl: root.levelAt(index)

                    x: eqRoot.offsetX + root.snap(index * eqRoot.step)
                    width: eqRoot.barW
                    height: root.active ? Math.max(root.snap(3), root.snap((lvl / Math.max(1, root.rows)) * root.dotsHeight)) : 0
                    y: root.snap(root.dotsHeight - height)
                    radius: Math.min(eqRoot.spec.eqBarRadius ?? 1, width / 2)
                    color: root.fillColor
                }
            }
        }
    }
}
