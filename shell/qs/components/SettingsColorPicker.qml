import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.services

// Reusable HSV colour picker (SV field + hue bar + hex field + optional hyprpicker eyedropper).
// Keyboard accessible (arrows, Shift for larger steps, Tab order).
// Emits previewed(hex) while dragging/stepping and committed(hex) on release / Enter / eyedropper.
ColumnLayout {
    id: root

    property string colorHex: "#2F6AFF"
    property string surfaceHex: Theme.t.color?.surface ?? "#0D0D0F"
    property bool controlsEnabled: true

    signal previewed(string hex)
    signal committed(string hex)
    signal canceled()

    readonly property var am: Theme.component.appearance ?? ({})
    readonly property var sm: Theme.component.settings ?? ({})

    property real hue: 0        // 0..360
    property real sat: 1        // 0..1
    property real val: 1        // 0..1
    property bool _syncing: false
    property bool _dragging: false
    property bool _hasHyprpicker: false
    property string _eyedropperError: ""
    property string _settledHex: "" // last loaded or committed; leaving the field unchanged commits nothing

    readonly property string currentHex: hsvToHex(hue, sat, val)
    readonly property real contrastWhite: Theme.contrast(currentHex, "#FFFFFF")
    readonly property real contrastBlack: Theme.contrast(currentHex, "#000000")
    readonly property real contrastSurface: Theme.contrast(currentHex, surfaceHex)
    readonly property string contrastWarning: {
        // Text on the colour is always readable: Theme picks black or white.
        return contrastSurface < 3.0 ? "Hard to see on panels in this scheme (" + contrastSurface.toFixed(1) + ":1, 3:1 is enough)." : "";
    }

    spacing: am.pickerGap ?? 8

    function clamp01(v) { return Math.max(0, Math.min(1, v)); }

    function hsvToRgb(h, s, v) {
        const c = v * s;
        const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
        const m = v - c;
        let r = 0, g = 0, b = 0;
        if (h < 60) { r = c; g = x; }
        else if (h < 120) { r = x; g = c; }
        else if (h < 180) { g = c; b = x; }
        else if (h < 240) { g = x; b = c; }
        else if (h < 300) { r = x; b = c; }
        else { r = c; b = x; }
        return [
            Math.round((r + m) * 255),
            Math.round((g + m) * 255),
            Math.round((b + m) * 255)
        ];
    }

    function toHex2(n) {
        const s = Math.max(0, Math.min(255, n)).toString(16).toUpperCase();
        return s.length < 2 ? "0" + s : s;
    }

    function hsvToHex(h, s, v) {
        const rgb = hsvToRgb(h, s, v);
        return "#" + toHex2(rgb[0]) + toHex2(rgb[1]) + toHex2(rgb[2]);
    }

    function hexToHsv(hex) {
        const raw = String(hex ?? "").trim().replace(/^#/, "");
        if (!/^[0-9a-fA-F]{6}$/.test(raw))
            return null;
        const r = parseInt(raw.slice(0, 2), 16) / 255;
        const g = parseInt(raw.slice(2, 4), 16) / 255;
        const b = parseInt(raw.slice(4, 6), 16) / 255;
        const mx = Math.max(r, g, b);
        const mn = Math.min(r, g, b);
        const d = mx - mn;
        let h = 0;
        if (d > 0) {
            if (mx === r) h = 60 * (((g - b) / d) % 6);
            else if (mx === g) h = 60 * (((b - r) / d) + 2);
            else h = 60 * (((r - g) / d) + 4);
            if (h < 0) h += 360;
        }
        const s = mx === 0 ? 0 : d / mx;
        return { h: h, s: s, v: mx };
    }

    function loadHex(hex) {
        const parsed = hexToHsv(hex);
        if (!parsed)
            return;
        _syncing = true;
        hue = parsed.h;
        sat = parsed.s;
        val = parsed.v;
        hexField.text = "#" + String(hex).trim().replace(/^#/, "").toUpperCase();
        _syncing = false;
        _settledHex = hexField.text;
        svCanvas.requestPaint();
    }

    function _emit(hex, commit) {
        if (!commit) {
            previewed(hex);
        } else if (hex !== _settledHex) {
            _settledHex = hex;
            committed(hex);
        }
    }

    function emitChange(commit) {
        const hex = hsvToHex(hue, sat, val);
        _syncing = true;
        hexField.text = hex;
        _syncing = false;
        root._emit(hex, commit);
    }

    function applyHexInput(commit) {
        const raw = hexField.text.trim().replace(/^#/, "");
        if (!/^[0-9a-fA-F]{6}$/.test(raw))
            return;
        const hex = "#" + raw.toUpperCase();
        const parsed = hexToHsv(hex);
        if (!parsed)
            return;
        _syncing = true;
        hue = parsed.h;
        sat = parsed.s;
        val = parsed.v;
        hexField.text = hex;
        _syncing = false;
        svCanvas.requestPaint();
        root._emit(hex, commit);
    }

    Component.onCompleted: {
        loadHex(colorHex);
        hyprpickerCheck.running = true;
    }

    onColorHexChanged: {
        if (!_dragging && !_syncing && colorHex.toUpperCase() !== currentHex.toUpperCase())
            loadHex(colorHex);
    }

    // 2D Saturation / Value field
    Item {
        id: svField
        Layout.fillWidth: true
        Layout.preferredHeight: root.am.pickerFieldHeight ?? 132
        activeFocusOnTab: root.controlsEnabled
        clip: true

        Accessible.role: Accessible.Slider
        Accessible.name: "Colour saturation and brightness"
        Accessible.description: "Use arrow keys to adjust saturation and brightness. Hold Shift for larger steps."

        Keys.onPressed: event => {
            if (!root.controlsEnabled)
                return;
            const step = (event.modifiers & Qt.ShiftModifier) ? 0.08 : 0.02;
            let handled = true;
            if (event.key === Qt.Key_Left) root.sat = root.clamp01(root.sat - step);
            else if (event.key === Qt.Key_Right) root.sat = root.clamp01(root.sat + step);
            else if (event.key === Qt.Key_Up) root.val = root.clamp01(root.val + step);
            else if (event.key === Qt.Key_Down) root.val = root.clamp01(root.val - step);
            else if (event.key === Qt.Key_Escape) { root.canceled(); return; }
            else handled = false;
            if (handled) {
                event.accepted = true;
                root.emitChange(true);
            }
        }

        Canvas {
            id: svCanvas
            anchors.fill: parent
            renderTarget: Canvas.Image
            onPaint: {
                const ctx = getContext("2d");
                const w = width;
                const h = height;
                if (w <= 0 || h <= 0)
                    return;
                const base = root.hsvToRgb(root.hue, 1, 1);
                ctx.fillStyle = "rgb(" + base[0] + "," + base[1] + "," + base[2] + ")";
                ctx.fillRect(0, 0, w, h);

                const whiteGrad = ctx.createLinearGradient(0, 0, w, 0);
                whiteGrad.addColorStop(0, "rgba(255,255,255,1)");
                whiteGrad.addColorStop(1, "rgba(255,255,255,0)");
                ctx.fillStyle = whiteGrad;
                ctx.fillRect(0, 0, w, h);

                const blackGrad = ctx.createLinearGradient(0, 0, 0, h);
                blackGrad.addColorStop(0, "rgba(0,0,0,0)");
                blackGrad.addColorStop(1, "rgba(0,0,0,1)");
                ctx.fillStyle = blackGrad;
                ctx.fillRect(0, 0, w, h);
            }
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            radius: Theme.radius.control ?? 8
            border.width: svField.activeFocus ? (root.am.selectedBorderWidth ?? 2) : Theme.hairlineWidth
            border.color: svField.activeFocus ? Theme.color.accent : Theme.color.hairline
        }

        Rectangle {
            readonly property real d: root.am.pickerThumbSize ?? 12
            width: d
            height: d
            radius: d / 2
            x: root.sat * svField.width - d / 2
            y: (1 - root.val) * svField.height - d / 2
            color: root.currentHex
            border.width: root.am.pickerThumbStroke ?? 2
            border.color: root.contrastWhite >= root.contrastBlack ? Theme.color.textOnAccent : Theme.color.text
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.controlsEnabled
            hoverEnabled: true
            cursorShape: root.controlsEnabled ? Qt.CrossCursor : Qt.ArrowCursor

            function updateAt(mx, my, commit) {
                root.sat = root.clamp01(mx / Math.max(1, width));
                root.val = root.clamp01(1 - my / Math.max(1, height));
                root.emitChange(commit);
            }

            onPressed: ev => {
                svField.forceActiveFocus();
                root._dragging = true;
                updateAt(ev.x, ev.y, false);
            }
            onPositionChanged: ev => {
                if (pressed)
                    updateAt(ev.x, ev.y, false);
            }
            onReleased: ev => {
                root._dragging = false;
                updateAt(ev.x, ev.y, true);
            }
            onCanceled: {
                root._dragging = false;
                root.canceled();
            }
        }
    }

    // Horizontal Hue bar
    Item {
        id: hueBar
        Layout.fillWidth: true
        Layout.preferredHeight: root.am.pickerHueHeight ?? 14
        activeFocusOnTab: root.controlsEnabled

        Accessible.role: Accessible.Slider
        Accessible.name: "Colour hue"
        Accessible.description: "Use left and right arrow keys to change hue. Hold Shift for larger steps."

        Keys.onPressed: event => {
            if (!root.controlsEnabled)
                return;
            const step = (event.modifiers & Qt.ShiftModifier) ? 15 : 3;
            let handled = true;
            if (event.key === Qt.Key_Left) root.hue = (root.hue - step + 360) % 360;
            else if (event.key === Qt.Key_Right) root.hue = (root.hue + step) % 360;
            else if (event.key === Qt.Key_Escape) { root.canceled(); return; }
            else handled = false;
            if (handled) {
                event.accepted = true;
                svCanvas.requestPaint();
                root.emitChange(true);
            }
        }

        Canvas {
            id: hueCanvas
            anchors.fill: parent
            renderTarget: Canvas.Image
            onPaint: {
                const ctx = getContext("2d");
                const w = width;
                const h = height;
                if (w <= 0 || h <= 0)
                    return;
                const grad = ctx.createLinearGradient(0, 0, w, 0);
                const stops = [
                    [0, "#FF0000"], [1/6, "#FFFF00"], [2/6, "#00FF00"],
                    [3/6, "#00FFFF"], [4/6, "#0000FF"], [5/6, "#FF00FF"], [1, "#FF0000"]
                ];
                for (let i = 0; i < stops.length; ++i)
                    grad.addColorStop(stops[i][0], stops[i][1]);
                ctx.fillStyle = grad;
                ctx.fillRect(0, 0, w, h);
            }
        }

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: hueBar.activeFocus ? (root.am.selectedBorderWidth ?? 2) : Theme.hairlineWidth
            border.color: hueBar.activeFocus ? Theme.color.accent : Theme.color.hairline
        }

        Rectangle {
            readonly property real d: root.am.pickerThumbSize ?? 12
            width: Math.round(d / 2)
            height: parent.height
            radius: 2
            x: Math.max(0, Math.min(parent.width - width, (root.hue / 360) * parent.width - width / 2))
            color: root.hsvToHex(root.hue, 1, 1)
            border.width: root.am.pickerThumbStroke ?? 2
            border.color: "white" // on every hue, whatever the scheme

            Rectangle {
                anchors.fill: parent
                anchors.margins: -1
                z: -1
                radius: 3
                color: "black"
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.controlsEnabled
            cursorShape: root.controlsEnabled ? Qt.PointingHandCursor : Qt.ArrowCursor

            function updateAt(mx, commit) {
                root.hue = root.clamp01(mx / Math.max(1, width)) * 359.9;
                svCanvas.requestPaint();
                root.emitChange(commit);
            }

            onPressed: ev => {
                hueBar.forceActiveFocus();
                root._dragging = true;
                updateAt(ev.x, false);
            }
            onPositionChanged: ev => {
                if (pressed)
                    updateAt(ev.x, false);
            }
            onReleased: ev => {
                root._dragging = false;
                updateAt(ev.x, true);
            }
            onCanceled: {
                root._dragging = false;
                root.canceled();
            }
        }
    }

    // Hex input + swatch preview + optional eyedropper
    RowLayout {
        Layout.fillWidth: true
        spacing: root.am.pickerGap ?? 8

        Rectangle {
            Layout.preferredWidth: root.sm.controlHeight ?? 28
            Layout.preferredHeight: root.sm.controlHeight ?? 28
            radius: Theme.radius.control ?? 8
            color: root.currentHex
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairlineFocus
        }

        SettingsField {
            id: hexField
            Layout.preferredWidth: Math.round((root.am.pickerHexWidth ?? 96) * Theme.textScale)
            fieldName: "Hex colour"
            placeholderText: "#2F6AFF"
            enabled: root.controlsEnabled
            font.family: Theme.font.mono
            onTextEdited: {
                if (!root._syncing)
                    root.applyHexInput(false);
            }
            onEditingFinished: root.applyHexInput(true)
        }

        Item { Layout.fillWidth: true }

        SettingsAction {
            visible: root._hasHyprpicker
            text: "Pick"
            iconName: "colorize"
            enabled: root.controlsEnabled && !eyedropperProc.running
            onClicked: {
                root._eyedropperError = "";
                eyedropperProc.running = true;
            }
        }
    }

    SettingsWarning {
        message: root.contrastWarning
    }

    SettingsError {
        message: root._eyedropperError
    }

    Process {
        id: hyprpickerCheck
        command: ["sh", "-c", "command -v hyprpicker >/dev/null 2>&1"]
        onExited: code => { root._hasHyprpicker = (code === 0); }
    }

    Process {
        id: eyedropperProc
        command: ["hyprpicker", "-a", "-n"]
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(text ?? "").trim();
                if (/^#[0-9a-fA-F]{6}$/.test(raw)) {
                    root.loadHex(raw);
                    root.committed(raw.toUpperCase());
                } else if (raw.length > 0) {
                    root._eyedropperError = "Could not read a colour from the screen.";
                }
            }
        }
    }
}
