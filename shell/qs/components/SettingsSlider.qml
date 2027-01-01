import QtQuick
import QtQuick.Layouts
import qs.services

// Settings slider: dot track + value. A drag commits once on release; keyboard and wheel
// commit 400 ms after the last change or on focus loss. The committed value stays on
// screen until `value` catches up, `error` reports a rejection, or `value` changes to
// something this slider never sent.
RowLayout {
    id: root

    required property string label
    required property real value
    required property real minimum
    required property real maximum
    property real step: 1
    // Optional ascending values spaced evenly along the track; drag and arrows move between them.
    property var stops: []
    property var defaultValue: null
    property var format: v => String(v)
    // Bind to the caller's error text; a new non-empty value rejects what was committed.
    property string error: ""
    signal committed(real value)
    signal canceled()

    readonly property var metrics: Theme.component.settings ?? ({})
    // Value picked by the running drag, edited by key/wheel but not committed, and
    // committed but not yet reflected in `value` (oldest first).
    property var _drag: null
    property var _draft: null
    property var _sent: []
    readonly property real _target: _sent.length > 0 ? _sent[_sent.length - 1] : value
    readonly property real shownValue: _drag ?? _draft ?? _target

    function _same(a, b) {
        return Math.abs(a - b) <= Math.max(1e-6, step * 1e-3);
    }

    function _clamp(v) {
        return Math.max(minimum, Math.min(maximum, Number(v.toFixed(6))));
    }

    function _commit(v) {
        const changed = !_same(v, _target);
        if (changed)
            _sent = _sent.concat(v);
        _draft = null;
        if (changed)
            committed(v);
    }

    function _flush() {
        commitDelay.stop();
        if (_draft !== null)
            _commit(_draft);
    }

    function _edit(v) {
        if (track.dragging || _same(v, shownValue))
            return;
        _draft = v;
        commitDelay.restart();
    }

    function _reachableStops() {
        return stops.filter(s => s >= minimum && s <= maximum);
    }

    // Moves `count` stops (or steps, without stops) from the shown value.
    function _move(count) {
        if (stops.length === 0) {
            _edit(_clamp(shownValue + count * step));
            return;
        }
        const beyond = _reachableStops().filter(s => !_same(s, shownValue) && (s > shownValue) === (count > 0));
        if (beyond.length === 0)
            return;
        const skip = Math.min(Math.abs(count), beyond.length) - 1;
        _edit(beyond[count > 0 ? skip : beyond.length - 1 - skip]);
    }

    function _jump(toEnd) {
        const list = _reachableStops();
        const fallback = toEnd ? maximum : minimum;
        _edit(list.length > 0 ? list[toEnd ? list.length - 1 : 0] : fallback);
    }

    onValueChanged: {
        if (_sent.length === 0)
            return;
        // The newest commit landed, an older one did (keep waiting), or something else changed it.
        const older = _same(value, _target) ? -1 : _sent.findIndex(s => _same(s, value));
        _sent = older < 0 ? [] : _sent.slice(older + 1);
    }
    onErrorChanged: {
        if (error.length > 0)
            _sent = [];
    }
    onActiveFocusChanged: {
        if (!activeFocus)
            _flush();
    }
    Component.onDestruction: _flush()

    spacing: metrics.controlGap ?? 8
    activeFocusOnTab: enabled

    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.description: root.defaultValue !== null && root.defaultValue !== undefined && isFinite(Number(root.defaultValue))
        ? format(shownValue) + " (default " + format(Number(root.defaultValue)) + ")"
        : format(shownValue)
    Accessible.onIncreaseAction: if (enabled) _move(1)
    Accessible.onDecreaseAction: if (enabled) _move(-1)

    Keys.onShortcutOverride: event => event.accepted = event.key === Qt.Key_Escape && track.dragging
    Keys.onPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return;
        const fine = event.modifiers & Qt.ShiftModifier;
        let direction = 0;
        switch (event.key) {
        case Qt.Key_Left:
        case Qt.Key_Down:
            direction = -1;
            break;
        case Qt.Key_Right:
        case Qt.Key_Up:
            direction = 1;
            break;
        case Qt.Key_PageUp:
            _move(5);
            break;
        case Qt.Key_PageDown:
            _move(-5);
            break;
        case Qt.Key_Home:
            _jump(false);
            break;
        case Qt.Key_End:
            _jump(true);
            break;
        case Qt.Key_Escape:
            if (!track.dragging)
                return;
            track.cancelDrag();
            break;
        default:
            return;
        }
        if (direction !== 0) {
            if (fine)
                _edit(_clamp(shownValue + direction * step));
            else
                _move(direction);
        }
        event.accepted = true;
    }

    Timer {
        id: commitDelay
        interval: 400
        onTriggered: root._flush()
    }

    Item {
        implicitWidth: root.metrics.sliderWidth ?? 200
        implicitHeight: root.metrics.sliderHitHeight ?? 28

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -(root.metrics.navGap ?? 4)
            anchors.rightMargin: anchors.leftMargin
            radius: Theme.radius.control ?? 8
            color: "transparent"
            border.width: root.activeFocus ? Theme.hairlineWidth : 0
            border.color: Theme.color.text
        }

        ValueSlider {
            id: track
            anchors.fill: parent
            rows: root.metrics.sliderRows ?? 2
            enabled: root.enabled
            value: root.shownValue
            minValue: root.minimum
            maxValue: root.maximum
            step: root.step
            stops: root.stops
            defaultValue: root.defaultValue
            snapping: true
            wheelEnabled: root.activeFocus
            wheelMoves: false
            onMoved: v => {
                root.forceActiveFocus(Qt.MouseFocusReason);
                commitDelay.stop();
                root._drag = v;
            }
            onReleased: v => {
                root._commit(v);
                root._drag = null;
            }
            onCanceled: {
                root._drag = null;
                root.canceled();
                if (root._draft !== null)
                    commitDelay.restart();
            }
            onWheeled: direction => root._move(direction)
        }
    }

    Text {
        Layout.minimumWidth: root.metrics.stepValueWidth ?? 56
        horizontalAlignment: Text.AlignRight
        text: root.format(root.shownValue)
        textFormat: Text.PlainText
        color: root.enabled ? Theme.color.textSecondary : Theme.color.textMuted
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
    }
}
