import QtQuick
import qs.services

// Interactive stepped slider drawn directly on the popup surface (replaces DotSlider).
// Emits moved(value) during drag/click/wheel/key and released(value) on release, wheel notch or key press.
Item {
    id: root

    property real value: 0
    property real minValue: 0
    property real maxValue: 1
    property real step: 0.05
    property int rows: Theme.component.controlCenter?.sliderRowsPrimary ?? 3
    property bool muted: false
    property bool enabled: true
    readonly property bool dragging: mouse.pressed
    // Opt-in: `stops` (ascending values, spaced evenly along the track) or `snapping`
    // (multiples of `step` from minValue) restrict what the pointer can pick.
    property var stops: []
    property bool snapping: false
    property bool wheelEnabled: true
    // When false the wheel only reports `wheeled` and the owner decides what a notch means.
    property bool wheelMoves: true
    // Optional default value: draws a quiet mark at its position and double-click resets to it.
    property var defaultValue: null
    readonly property bool hasDefault: defaultValue !== null && defaultValue !== undefined && isFinite(Number(defaultValue))

    signal moved(real newValue)
    signal released(real newValue)
    signal wheeled(int direction)
    signal canceled

    property real _dragValue: 0
    property bool _canceled: false
    property bool _suppressRelease: false
    property bool _didDrag: false
    property real _pressX: 0
    property var _pendingClickValue: null
    property int _wheelAccum: 0

    readonly property real dpr: Screen.devicePixelRatio || 1
    readonly property real dotPitch: Theme.dots.specs?.bar?.pitch ?? 4
    readonly property real dotSize: Theme.dots.specs?.bar?.size ?? 2
    readonly property int cols: Math.max(16, Math.floor((Math.max(120, width) - dotSize) / dotPitch) + 1)
    readonly property real dotsWidth: (cols - 1) * dotPitch + dotSize
    readonly property real dotsHeight: (rows - 1) * dotPitch + dotSize
    readonly property real shownValue: dragging && !_canceled ? _dragValue : value
    readonly property real norm: root._ratioFor(root.shownValue)
    readonly property real defaultNorm: root.hasDefault ? root._ratioFor(Number(root.defaultValue)) : 0
    readonly property int litCols: (muted || norm <= 0) ? 0 : Math.max(1, Math.min(cols, Math.round(norm * cols)))

    implicitWidth: (83 - 1) * dotPitch + dotSize
    implicitHeight: Math.max(Theme.component.controlCenter?.sliderHitHeight ?? 20, dotsHeight + 6)
    opacity: enabled ? 1.0 : 0.45

    function snap(v) {
        return Math.round(v * dpr) / dpr;
    }

    function valueAtX(mx) {
        const trackW = visualLoader.item ? visualLoader.item.width : root.width;
        const trackX = visualLoader.item ? visualLoader.item.x : 0;
        const ratio = trackW > 0 ? Math.max(0, Math.min(1, (mx - trackX) / trackW)) : 0;
        const last = root.stops.length - 1;
        let v = last > 0 ? root.stops[Math.round(ratio * last)] : root.minValue + ratio * (root.maxValue - root.minValue);
        if (last <= 0 && root.snapping && root.step > 0)
            v = Number((root.minValue + Math.round((v - root.minValue) / root.step) * root.step).toFixed(6));
        return Math.max(root.minValue, Math.min(root.maxValue, v));
    }

    function _ratioFor(v) {
        if (root.stops.length > 1)
            return root._stopRatio(v);
        const span = root.maxValue - root.minValue;
        if (span <= 0)
            return 0;
        return Math.max(0, Math.min(1, (v - root.minValue) / span));
    }

    function _stopRatio(v) {
        const s = root.stops;
        if (v <= s[0])
            return 0;
        for (let i = 1; i < s.length; ++i) {
            if (v <= s[i])
                return (i - 1 + (v - s[i - 1]) / (s[i] - s[i - 1])) / (s.length - 1);
        }
        return 1;
    }

    function _nudge(dir) {
        if (!root.enabled)
            return;
        if (root.stops.length > 1) {
            let best = 0;
            let bestDist = Infinity;
            for (let i = 0; i < root.stops.length; i++) {
                const d = Math.abs(root.stops[i] - root.value);
                if (d < bestDist) {
                    bestDist = d;
                    best = i;
                }
            }
            const nextIdx = Math.max(0, Math.min(root.stops.length - 1, best + dir));
            const v = root.stops[nextIdx];
            root.moved(v);
            root.released(v);
            return;
        }
        const next = Math.max(root.minValue, Math.min(root.maxValue, root.value + dir * root.step));
        root.moved(next);
        root.released(next);
    }

    function cancelDrag() {
        if (!mouse.pressed || root._canceled)
            return;
        root._canceled = true;
        root.canceled();
    }

    Keys.onLeftPressed: ev => { _nudge(-1); ev.accepted = true; }
    Keys.onDownPressed: ev => { _nudge(-1); ev.accepted = true; }
    Keys.onRightPressed: ev => { _nudge(1); ev.accepted = true; }
    Keys.onUpPressed: ev => { _nudge(1); ev.accepted = true; }

    function _flushPendingClick() {
        doubleClickWait.stop();
        if (root._pendingClickValue !== null) {
            const v = root._pendingClickValue;
            root._pendingClickValue = null;
            root.released(v);
        }
    }

    Component.onDestruction: _flushPendingClick()

    Loader {
        id: visualLoader
        anchors.centerIn: parent
        sourceComponent: Theme.style === "segmented" ? segmentedComp
            : Theme.style === "level" ? levelComp
            : dotsComp
    }

    Rectangle {
        visible: root.hasDefault && visualLoader.item !== null
        x: visualLoader.x + (visualLoader.item ? visualLoader.item.defaultMarkX : 0) - width / 2
        y: visualLoader.y + visualLoader.height + 1
        width: Math.max(1, Theme.hairlineWidth)
        height: 3
        color: Theme.color.textMuted
    }

    Component {
        id: dotsComp

        DotGrid {
            readonly property int defaultCol: root.defaultNorm <= 0 ? 0 : Math.max(1, Math.min(root.cols, Math.round(root.defaultNorm * root.cols))) - 1
            readonly property real defaultMarkX: root.snap(defaultCol * root.dotPitch) + root.dotSize / 2

            cols: root.cols
            rows: root.rows
            pitch: root.dotPitch
            dotSize: root.dotSize
            round: false
            revision: root.litCols + root.cols * 1000 + (root.muted ? 100000 : 0) + (root.rows * 1000000)
            lit: (x, y) => {
                if (x >= root.litCols)
                    return 0;
                return x === root.litCols - 1 ? 2 : 1;
            }
        }
    }

    Component {
        id: segmentedComp

        Item {
            readonly property var spec: Theme.component.styles?.segmented ?? ({})
            readonly property real barW: root.snap(spec.barWidth ?? 4)
            readonly property real gap: root.snap(spec.barGap ?? 2)
            readonly property real stepPx: barW + gap
            readonly property real barH: root.snap(Math.min(spec.barHeight ?? 10, Math.max(4, root.dotsHeight)))
            readonly property int segCols: Math.max(6, Math.floor((Math.max(120, root.width) + gap) / stepPx))
            readonly property int segLit: (root.muted || root.norm <= 0) ? 0 : Math.max(1, Math.min(segCols, Math.round(root.norm * segCols)))
            readonly property int defaultSeg: root.defaultNorm <= 0 ? 0 : Math.max(1, Math.min(segCols, Math.round(root.defaultNorm * segCols))) - 1
            readonly property real defaultMarkX: root.snap(defaultSeg * stepPx) + barW / 2

            width: segCols * stepPx - gap
            height: barH

            Repeater {
                model: parent.segCols

                Rectangle {
                    required property int index
                    readonly property var segRoot: parent

                    x: root.snap(index * segRoot.stepPx)
                    y: 0
                    width: segRoot.barW
                    height: segRoot.barH
                    radius: Math.min(segRoot.spec.barRadius ?? 0.5, height / 2)
                    color: index >= segRoot.segLit ? Theme.color.dotUnlit
                        : (index === segRoot.segLit - 1 ? Theme.color.text : Theme.color.accent)
                }
            }
        }
    }

    Component {
        id: levelComp

        Item {
            id: levelRoot
            readonly property var spec: Theme.component.styles?.level ?? ({})
            readonly property real barH: root.snap(spec.barHeight ?? 8)
            readonly property real barR: Math.min(spec.barRadius ?? 2, barH / 2)
            readonly property real tipW: root.snap(root.dragging ? (spec.tipWidthDragging ?? 4) : (spec.tipWidth ?? 2))
            readonly property real tipH: root.snap(spec.tipHeight ?? 12)
            readonly property real fillW: root.muted || root.norm <= 0 ? 0 : Math.max(tipW, root.snap(width * root.norm))
            readonly property real defaultFillW: root.defaultNorm <= 0 ? 0 : Math.max(tipW, root.snap(width * root.defaultNorm))
            readonly property real defaultTipX: Math.max(0, Math.min(width - tipW, defaultFillW - tipW))
            readonly property real defaultMarkX: defaultTipX + tipW / 2

            width: Math.max(120, root.width)
            height: Math.max(spec.sliderHeight ?? 14, tipH)

            Rectangle {
                width: levelRoot.width
                height: levelRoot.barH
                anchors.verticalCenter: levelRoot.verticalCenter
                radius: levelRoot.barR
                color: Theme.color.dotUnlit
            }

            Rectangle {
                visible: levelRoot.fillW > 0
                width: levelRoot.fillW
                height: levelRoot.barH
                anchors.verticalCenter: levelRoot.verticalCenter
                radius: levelRoot.barR
                color: Theme.color.accent
            }

            Rectangle {
                visible: !root.muted && root.norm > 0
                width: levelRoot.tipW
                height: levelRoot.tipH
                anchors.verticalCenter: levelRoot.verticalCenter
                radius: Math.min(levelRoot.spec.tipRadius ?? 1, width / 2)
                color: Theme.color.text
                x: Math.max(0, Math.min(levelRoot.width - width, levelRoot.fillW - width))
            }
        }
    }

    Timer {
        id: wheelReset
        interval: 400
        repeat: false
        onTriggered: root._wheelAccum = 0
    }

    Timer {
        id: doubleClickWait
        interval: Math.max(150, Qt.styleHints.mouseDoubleClickInterval || 300)
        repeat: false
        onTriggered: root._flushPendingClick()
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        preventStealing: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPressed: ev => {
            if (root.hasDefault && root._pendingClickValue !== null && Math.abs(ev.x - root._pressX) > 4)
                root._flushPendingClick();
            doubleClickWait.stop();
            root._canceled = false;
            root._suppressRelease = false;
            root._didDrag = false;
            root._pressX = ev.x;
            const v = root.valueAtX(ev.x);
            root._dragValue = v;
            root.moved(v);
        }
        onDoubleClicked: ev => {
            if (!root.hasDefault)
                return;
            doubleClickWait.stop();
            root._pendingClickValue = null;
            root._suppressRelease = true;
            root._canceled = true;
            const def = Math.max(root.minValue, Math.min(root.maxValue, Number(root.defaultValue)));
            root._dragValue = def;
            root.moved(def);
            root.released(def);
        }
        onPositionChanged: ev => {
            if (!pressed || root._canceled || root._suppressRelease)
                return;
            if (Math.abs(ev.x - root._pressX) > 3) {
                root._didDrag = true;
                root._pendingClickValue = null;
            }
            const v = root.valueAtX(ev.x);
            root._dragValue = v;
            root.moved(v);
        }
        onReleased: ev => {
            if (root._suppressRelease) {
                root._suppressRelease = false;
                return;
            }
            if (root._canceled)
                return;
            const v = root.valueAtX(ev.x);
            root._dragValue = v;
            if (root.hasDefault && !root._didDrag) {
                root._pendingClickValue = v;
                doubleClickWait.restart();
            } else {
                root.released(v);
            }
        }
        onCanceled: {
            if (!root._canceled)
                root.canceled();
        }
        onWheel: ev => {
            const dy = ev.angleDelta.y;
            if (!root.wheelEnabled || dy === 0 || Math.abs(ev.angleDelta.x) > Math.abs(dy)) {
                ev.accepted = false;
                return;
            }
            ev.accepted = true;
            if ((root._wheelAccum > 0 && dy < 0) || (root._wheelAccum < 0 && dy > 0))
                root._wheelAccum = 0;
            root._wheelAccum += dy;
            wheelReset.restart();
            while (Math.abs(root._wheelAccum) >= 120) {
                const dir = root._wheelAccum > 0 ? 1 : -1;
                root.wheeled(dir);
                if (root.wheelMoves) {
                    const next = Math.max(root.minValue, Math.min(root.maxValue, root.value + dir * root.step));
                    root.moved(next);
                    root.released(next);
                }
                root._wheelAccum -= dir * 120;
            }
        }
    }
}
