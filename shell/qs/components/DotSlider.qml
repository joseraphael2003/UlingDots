import QtQuick
import qs.services

// Interactive stepped dot-matrix slider drawn directly on the popup surface (no well box).
// Emits moved(value) during drag/click/wheel and released(value) on pointer release or wheel notch.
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

    signal moved(real newValue)
    signal released(real newValue)
    signal wheeled(int direction)
    signal canceled

    property real _dragValue: 0
    property bool _canceled: false
    property int _wheelAccum: 0

    readonly property real dotPitch: Theme.dots.specs?.bar?.pitch ?? 4
    readonly property real dotSize: Theme.dots.specs?.bar?.size ?? 2
    readonly property int cols: Math.max(16, Math.floor((Math.max(120, width) - dotSize) / dotPitch) + 1)
    readonly property real shownValue: dragging && !_canceled ? _dragValue : value
    readonly property real norm: {
        if (root.stops.length > 1)
            return root._stopRatio(root.shownValue);
        const span = root.maxValue - root.minValue;
        if (span <= 0)
            return 0;
        return Math.max(0, Math.min(1, (root.shownValue - root.minValue) / span));
    }
    readonly property int litCols: (muted || norm <= 0) ? 0 : Math.max(1, Math.min(cols, Math.round(norm * cols)))

    implicitWidth: (83 - 1) * dotPitch + dotSize
    implicitHeight: Math.max(Theme.component.controlCenter?.sliderHitHeight ?? 20, dotGrid.implicitHeight + 6)
    opacity: enabled ? 1.0 : 0.45

    function valueAtX(mx) {
        const ratio = dotGrid.width > 0 ? Math.max(0, Math.min(1, (mx - dotGrid.x) / dotGrid.width)) : 0;
        const last = root.stops.length - 1;
        let v = last > 0 ? root.stops[Math.round(ratio * last)] : root.minValue + ratio * (root.maxValue - root.minValue);
        if (last <= 0 && root.snapping && root.step > 0)
            v = Number((root.minValue + Math.round((v - root.minValue) / root.step) * root.step).toFixed(6));
        return Math.max(root.minValue, Math.min(root.maxValue, v));
    }

    // Track position of a value, interpolated between the two stops around it.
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

    // Abandons the current drag: no further moved/released until the next press.
    function cancelDrag() {
        if (!mouse.pressed || root._canceled)
            return;
        root._canceled = true;
        root.canceled();
    }

    DotGrid {
        id: dotGrid
        anchors.centerIn: parent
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

    Timer {
        id: wheelReset
        interval: 400
        repeat: false
        onTriggered: root._wheelAccum = 0
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        preventStealing: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPressed: ev => {
            root._canceled = false;
            const v = root.valueAtX(ev.x);
            root._dragValue = v;
            root.moved(v);
        }
        onPositionChanged: ev => {
            if (!pressed || root._canceled)
                return;
            const v = root.valueAtX(ev.x);
            root._dragValue = v;
            root.moved(v);
        }
        onReleased: ev => {
            if (root._canceled)
                return;
            const v = root.valueAtX(ev.x);
            root._dragValue = v;
            root.released(v);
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
