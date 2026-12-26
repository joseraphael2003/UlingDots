import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.components

// Per-screen drag-to-snap preview outline driven by services/SnapPreview.qml.
// Click-through overlay sitting above normal windows and below top islands/dock.
PanelWindow {
    id: root

    readonly property string screenName: screen?.name ?? ""
    readonly property real screenX: screen?.x ?? 0
    readonly property real screenY: screen?.y ?? 0
    readonly property bool shown: SnapPreview.active
        && SnapPreview.monitor === screenName
        && SnapPreview.target.width > 0
        && SnapPreview.target.height > 0
    readonly property bool pickerShown: SnapPreview.pickerActive
        && SnapPreview.pickerMonitor === screenName
        && SnapPreview.pickerBar.width > 0
        && SnapPreview.pickerBar.height > 0
    readonly property bool flashShown: !shown
        && SnapPreview.flashActive
        && SnapPreview.flashMonitor === screenName
        && SnapPreview.flashTarget.width > 0
        && SnapPreview.flashTarget.height > 0

    property real _x: 0
    property real _y: 0
    property real _w: 0
    property real _h: 0
    property string _kind: ""
    property bool _morphEnabled: false
    property bool _hadShown: false

    property real _pickerX: 0
    property real _pickerY: 0
    property real _pickerW: 0
    property real _pickerH: 0
    property var _pickerZones: []
    property int _pickerHot: 0

    property real _flashX: 0
    property real _flashY: 0
    property real _flashW: 0
    property real _flashH: 0
    property string _flashKind: ""

    readonly property real enterScale: Theme.component.snapPreview?.enterScale ?? 0.96
    readonly property real exitScale: Theme.component.snapPreview?.exitScale ?? 0.98
    readonly property real labelGap: Theme.component.snapPreview?.labelGap ?? 8
    readonly property real labelHeight: Theme.component.snapPreview?.labelHeight ?? 24
    readonly property real outlineBorderWidth: Theme.component.snapPreview?.borderWidth ?? 2
    readonly property real pickerFillAlpha: Theme.component.snapPreview?.pickerFill ?? 0.25
    readonly property real pillPadX: Theme.component.button?.pillPadX ?? 10
    readonly property real zoneRadius: Theme.radius.keycap ?? 5

    function _syncTarget(snapNow) {
        if (snapNow)
            _morphEnabled = false;
        _x = Math.round(SnapPreview.target.x - root.screenX);
        _y = Math.round(SnapPreview.target.y - root.screenY);
        _w = Math.round(SnapPreview.target.width);
        _h = Math.round(SnapPreview.target.height);
        _kind = SnapPreview.kind || "";
        if (snapNow)
            Qt.callLater(() => { if (root.shown) root._morphEnabled = true; });
    }

    function _syncPicker() {
        _pickerX = Math.round(SnapPreview.pickerBar.x - root.screenX);
        _pickerY = Math.round(SnapPreview.pickerBar.y - root.screenY);
        _pickerW = Math.round(SnapPreview.pickerBar.width);
        _pickerH = Math.round(SnapPreview.pickerBar.height);
        _pickerZones = SnapPreview.pickerZones ?? [];
        _pickerHot = SnapPreview.pickerHot;
    }

    function _syncFlash() {
        _flashX = Math.round(SnapPreview.flashTarget.x - root.screenX);
        _flashY = Math.round(SnapPreview.flashTarget.y - root.screenY);
        _flashW = Math.round(SnapPreview.flashTarget.width);
        _flashH = Math.round(SnapPreview.flashTarget.height);
        _flashKind = SnapPreview.flashKind || "";
    }

    function _zoneLabel(kind) {
        switch (kind) {
        case "left": return "LEFT HALF";
        case "right": return "RIGHT HALF";
        case "top":
        case "maximize": return "MAXIMIZE";
        case "bottom": return "BOTTOM HALF";
        case "tl": return "TOP LEFT";
        case "tr": return "TOP RIGHT";
        case "bl": return "BOTTOM LEFT";
        case "br": return "BOTTOM RIGHT";
        case "left-third": return "LEFT THIRD";
        case "centre-third": return "CENTRE THIRD";
        case "right-third": return "RIGHT THIRD";
        case "left-two-thirds": return "LEFT TWO-THIRDS";
        case "right-two-thirds": return "RIGHT TWO-THIRDS";
        default: return "";
        }
    }

    function _originForKind(kind) {
        switch (kind) {
        case "left":
        case "left-third":
        case "left-two-thirds": return Item.Left;
        case "right":
        case "right-third":
        case "right-two-thirds": return Item.Right;
        case "top":
        case "maximize": return Item.Top;
        case "bottom": return Item.Bottom;
        case "tl": return Item.TopLeft;
        case "tr": return Item.TopRight;
        case "bl": return Item.BottomLeft;
        case "br": return Item.BottomRight;
        case "centre-third": return Item.Center;
        default: return Item.Center;
        }
    }

    onShownChanged: {
        if (shown) {
            _hadShown = false;
            _syncTarget(true);
            Qt.callLater(() => { _hadShown = true; });
        } else {
            _morphEnabled = false;
        }
    }

    onPickerShownChanged: {
        if (pickerShown)
            _syncPicker();
    }

    onFlashShownChanged: {
        if (flashShown)
            _syncFlash();
    }

    Connections {
        target: SnapPreview
        function onTargetChanged() {
            if (root.shown)
                root._syncTarget(false);
        }
        function onKindChanged() {
            if (root.shown)
                root._kind = SnapPreview.kind || "";
        }
        function onPickerBarChanged() {
            if (root.pickerShown)
                root._syncPicker();
        }
        function onPickerZonesChanged() {
            if (root.pickerShown)
                root._pickerZones = SnapPreview.pickerZones ?? [];
        }
        function onPickerHotChanged() {
            if (root.pickerShown)
                root._pickerHot = SnapPreview.pickerHot;
        }
        function onFlashTargetChanged() {
            if (root.flashShown)
                root._syncFlash();
        }
        function onFlashKindChanged() {
            if (root.flashShown)
                root._flashKind = SnapPreview.flashKind || "";
        }
    }

    visible: root.shown || box.opacity > 0.01
        || root.pickerShown || pickerBar.opacity > 0.01
        || root.flashShown || flashPill.opacity > 0.01
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-snap-preview"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    mask: Region {}

    Rectangle {
        id: box
        z: 1
        x: root._x
        y: root._y
        width: root._w
        height: root._h
        radius: Theme.radius.island ?? 14
        color: Theme.accentAlpha(Theme.alphaOf(Theme.component.snapPreview?.fill, 0.10))
        border.width: root.outlineBorderWidth
        border.color: Theme.accentAlpha(Theme.alphaOf(Theme.component.snapPreview?.border, 0.75))
        opacity: root.shown ? 1.0 : 0.0
        scale: root.shown ? 1.0 : (root._hadShown ? root.exitScale : root.enterScale)
        transformOrigin: root._originForKind(root._kind)

        Behavior on opacity {
            NumberAnimation {
                duration: root.shown ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve(root.shown ? "enter" : "exit")
            }
        }

        Behavior on scale {
            NumberAnimation {
                duration: root.shown ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve(root.shown ? "enter" : "exit")
            }
        }

        Behavior on x {
            enabled: root._morphEnabled
            NumberAnimation {
                duration: Theme.motion.standard ?? 190
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }
        }

        Behavior on y {
            enabled: root._morphEnabled
            NumberAnimation {
                duration: Theme.motion.standard ?? 190
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }
        }

        Behavior on width {
            enabled: root._morphEnabled
            NumberAnimation {
                duration: Theme.motion.standard ?? 190
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }
        }

        Behavior on height {
            enabled: root._morphEnabled
            NumberAnimation {
                duration: Theme.motion.standard ?? 190
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }
        }

        Rectangle {
            id: labelPill
            anchors.centerIn: parent
            height: Math.round(root.labelHeight * Theme.textScale)
            width: labelRow.implicitWidth + root.pillPadX * 2
            radius: Theme.radius.pill ?? 999
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairlineFocus
            visible: box.width >= width && box.height >= height && labelText.text.length > 0

            RowLayout {
                id: labelRow
                anchors.centerIn: parent
                spacing: root.labelGap

                LedDot {
                    active: true
                }

                Text {
                    id: labelText
                    text: root._zoneLabel(root._kind)
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }
        }
    }

    Rectangle {
        id: flashPill
        z: 2
        x: Math.round(root._flashX + (root._flashW - width) / 2)
        y: Math.round(root._flashY + (root._flashH - height) / 2)
        height: Math.round(root.labelHeight * Theme.textScale)
        width: flashRow.implicitWidth + root.pillPadX * 2
        radius: Theme.radius.pill ?? 999
        color: Theme.color.surface
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairlineFocus
        opacity: (root.flashShown && flashLabelText.text.length > 0) ? 1.0 : 0.0

        Behavior on opacity {
            NumberAnimation {
                duration: root.flashShown ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve(root.flashShown ? "enter" : "exit")
            }
        }

        RowLayout {
            id: flashRow
            anchors.centerIn: parent
            spacing: root.labelGap

            LedDot {
                active: true
            }

            Text {
                id: flashLabelText
                text: root._zoneLabel(root._flashKind)
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }
    }

    Item {
        id: pickerBar
        z: 3
        x: root._pickerX
        y: root._pickerY
        width: root._pickerW
        height: root._pickerH
        opacity: root.pickerShown ? 1.0 : 0.0

        Behavior on opacity {
            NumberAnimation {
                duration: root.pickerShown ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve(root.pickerShown ? "enter" : "exit")
            }
        }

        RectangularShadow {
            anchors.fill: pickerBg
            radius: pickerBg.radius
            blur: Theme.elevation.popupShadow?.blur ?? 24
            offset: Qt.vector2d(0, Theme.elevation.popupShadow?.y ?? 8)
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: pickerBg
            anchors.fill: parent
            radius: Theme.radius.island ?? 14
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairlineFocus
        }

        Repeater {
            model: root._pickerZones

            delegate: Rectangle {
                required property var modelData
                required property int index

                readonly property bool isHot: (index + 1) === root._pickerHot

                x: Math.round(modelData.x - root.screenX - root._pickerX)
                y: Math.round(modelData.y - root.screenY - root._pickerY)
                width: Math.round(modelData.width)
                height: Math.round(modelData.height)
                radius: Math.min(root.zoneRadius, Math.min(width, height) / 4)
                color: isHot
                    ? Theme.accentAlpha(root.pickerFillAlpha)
                    : Theme.color.hover
                border.width: Theme.hairlineWidth
                border.color: isHot
                    ? Theme.accentAlpha(Theme.alphaOf(Theme.component.snapPreview?.border, 0.75))
                    : Theme.color.hairlineFocus
            }
        }
    }
}
