import QtQuick
import qs.services

// Style-aware scanning / launch wave indicator.
// Dots: pixel-identical DotGrid. Segmented / Level: snapped Rectangle segments with the same phase colors.
Item {
    id: root

    property int cols: 18
    property int phase: 0
    property bool radar: false
    property bool reducedMotion: Theme.reducedMotion
    property real midAlpha: 0.5
    property real dimAlpha: 0.2
    property real pitch: Theme.dots.specs?.bar?.pitch ?? 4
    property real dotSize: Theme.dots.specs?.bar?.size ?? 2

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real dotsWidth: (Math.max(1, cols) - 1) * pitch + dotSize

    implicitWidth: dotsWidth
    implicitHeight: dotSize

    function snap(v) {
        return Math.round(v * dpr) / dpr;
    }

    function colorAt(x) {
        if (root.radar) {
            if (root.reducedMotion)
                return Theme.color.accent;
            const idx = (x - root.phase + root.cols) % root.cols;
            if (idx === 0)
                return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.dimAlpha);
            if (idx === 1)
                return Theme.color.accent;
            return Theme.color.text;
        }
        const d = Math.abs(x - root.phase);
        if (d === 0)
            return Theme.color.text;
        if (d === 1)
            return Theme.color.accent;
        if (d === 2)
            return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.midAlpha);
        if (d === 3)
            return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.dimAlpha);
        return Theme.color.dotUnlit;
    }

    Loader {
        anchors.fill: parent
        sourceComponent: Theme.style === "dots" ? dotsComp : barsComp
    }

    Component {
        id: dotsComp

        DotGrid {
            cols: root.cols
            rows: 1
            pitch: root.pitch
            dotSize: root.dotSize
            round: false
            revision: root.phase + (root.reducedMotion ? 1000 : 0)
            lit: (x, y) => {
                if (root.radar) {
                    if (root.reducedMotion)
                        return 1;
                    const idx = (x - root.phase + root.cols) % root.cols;
                    if (idx === 0)
                        return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.dimAlpha);
                    return idx === 1 ? 1 : 2;
                }
                const d = Math.abs(x - root.phase);
                if (d === 0)
                    return 2;
                if (d === 1)
                    return 1;
                if (d === 2)
                    return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.midAlpha);
                if (d === 3)
                    return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.dimAlpha);
                return 0;
            }
        }
    }

    Component {
        id: barsComp

        Item {
            id: waveRoot
            readonly property real segGap: Theme.style === "segmented" ? 2 : 0
            readonly property real segW: root.radar
                ? root.snap(Math.max(2, (root.implicitWidth - (root.cols - 1) * segGap) / root.cols))
                : root.snap(Theme.style === "segmented" ? 4 : Math.max(2, root.implicitWidth / root.cols))
            readonly property real segCount: root.radar ? root.cols : Math.max(4, Math.floor((root.implicitWidth + segGap) / (segW + segGap)))
            readonly property real step: segCount > 1 ? (root.implicitWidth - segW) / (segCount - 1) : 0
            readonly property real segH: root.snap(Theme.style === "level" ? Math.max(2, root.dotSize) : Math.max(2, root.dotSize))

            Repeater {
                model: waveRoot.segCount

                Rectangle {
                    required property int index
                    readonly property int _ph: root.phase
                    readonly property int mappedCol: root.radar ? index : Math.round((index / Math.max(1, waveRoot.segCount - 1)) * Math.max(0, root.cols - 1))

                    x: root.snap(index * waveRoot.step)
                    y: root.snap((waveRoot.height - waveRoot.segH) / 2)
                    width: waveRoot.segW
                    height: waveRoot.segH
                    radius: Theme.style === "level" ? height / 2 : 0.5
                    color: root.colorAt(mappedCol)
                }
            }
        }
    }
}
