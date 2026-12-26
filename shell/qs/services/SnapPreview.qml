pragma Singleton
import QtQuick
import Quickshell

// What hypr/snap.lua wants drawn while windows are snapped, fed over IPC (`qs ipc call snap ...`).
// Rects are global logical coordinates; subtract the screen's x/y to place them on its overlay.
// Every call is a separate process and may arrive late, so each carries a growing number.
// The outline, the picker and the flash each ignore numbers older than their own last one.
//
// Zones: left right top (maximize) bottom tl tr bl br, maximize, left-third centre-third
// right-third left-two-thirds right-two-thirds.
Singleton {
    id: root

    // Outline of the pending snap: the whole window frame, title bar included.
    property bool active: false
    property string monitor: ""   // Hyprland output name, e.g. "HDMI-A-1"
    property string kind: ""
    property rect target: Qt.rect(0, 0, 0, 0)

    // Layout picker: a bar with small zones; Lua does the hit-testing.
    property bool pickerActive: false
    property string pickerMonitor: ""
    property rect pickerBar: Qt.rect(0, 0, 0, 0)
    property var pickerZones: []  // [{ zone, x, y, width, height }]
    property int pickerHot: 0     // 1-based index into pickerZones, 0 = none

    // Label shown for a moment on a window snapped from the keyboard.
    property bool flashActive: false
    property string flashMonitor: ""
    property string flashKind: ""
    property rect flashTarget: Qt.rect(0, 0, 0, 0)

    property int _outlineSeq: 0
    property int _pickerSeq: 0
    property int _flashSeq: 0
    property string _spec: ""

    function show(seq, monitorName, zone, x, y, w, h) {
        if (seq < _outlineSeq)
            return;
        _outlineSeq = seq;
        monitor = monitorName;
        kind = zone;
        target = Qt.rect(x, y, w, h);
        active = true;
    }

    function hide(seq) {
        if (seq < _outlineSeq)
            return;
        _outlineSeq = seq;
        active = false;
    }

    // spec: "bar,x,y,w,h;zone,x,y,w,h;..."
    function showPicker(seq, monitorName, hotIndex, spec) {
        if (seq < _pickerSeq)
            return;
        _pickerSeq = seq;
        if (spec !== _spec) {
            const rects = spec.split(";").map(part => {
                const f = part.split(",");
                return { zone: f[0], x: Number(f[1]), y: Number(f[2]), width: Number(f[3]), height: Number(f[4]) };
            });
            const bar = rects.shift();
            _spec = spec;
            pickerBar = Qt.rect(bar.x, bar.y, bar.width, bar.height);
            pickerZones = rects;
        }
        pickerMonitor = monitorName;
        pickerHot = hotIndex;
        pickerActive = true;
    }

    function hidePicker(seq) {
        if (seq < _pickerSeq)
            return;
        _pickerSeq = seq;
        pickerActive = false;
    }

    function flash(seq, monitorName, zone, x, y, w, h) {
        if (seq < _flashSeq)
            return;
        _flashSeq = seq;
        flashMonitor = monitorName;
        flashKind = zone;
        flashTarget = Qt.rect(x, y, w, h);
        flashActive = true;
        flashTimer.restart();
    }

    Timer {
        id: flashTimer
        interval: Theme.component.snapPreview?.flashMs ?? 700
        onTriggered: root.flashActive = false
    }
}
