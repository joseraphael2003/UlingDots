import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.services

// Keycap dock tile: 42x42 #18181C plate with hover lift and static bottom LED indicators.
Item {
    id: root

    required property string appKey
    property bool pinned: false
    property bool menuOpen: false
    property bool launching: false
    property bool forceHover: false
    property bool reordering: false
    property bool animateReorder: false
    property real reorderOffset: 0

    readonly property real reorderThreshold: Theme.layout.dock?.dragThreshold ?? 6

    readonly property var windows: Windows.windowsFor(appKey)
    readonly property var entry: Windows.desktopEntryFor(appKey)
    readonly property string appName: entry?.name || fallbackName(appKey)
    readonly property real plateSize: Theme.layout.dock?.plate ?? 42
    readonly property real ledTopMargin: Theme.layout.dock?.ledTopMargin ?? 2
    readonly property real ledHeight: Theme.layout.dock?.focusPill?.[1] ?? 3
    readonly property int radarDots: Theme.layout.dock?.radarDots ?? 3
    readonly property real radarDimAlpha: Theme.layout.dock?.radarDimAlpha ?? 0.20
    readonly property bool focused: windows.some(w => w.active)
    readonly property bool hovered: mouse.containsMouse || forceHover
    readonly property bool pressed: mouse.pressed
    readonly property int winCount: windows.length
    property int radarStep: 0

    signal leftClicked()
    signal middleClicked()
    signal rightClicked()
    signal reorderStarted(real sceneX, real grabX)
    signal reorderMoved(real sceneX)
    signal reorderFinished(bool dropped)

    implicitWidth: plateSize
    implicitHeight: plateSize + ledTopMargin + ledHeight
    z: reordering ? 1 : 0

    // Offset the visual and input together without disturbing the tile's slot geometry.
    transform: Translate {
        x: root.reorderOffset

        Behavior on x {
            enabled: root.animateReorder && !root.reordering
            NumberAnimation {
                duration: Theme.motion.quick ?? 140
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve("enter")
            }
        }
    }

    function fallbackName(raw) {
        if (!raw)
            return "App";
        const seg = raw.split(".").pop() || raw;
        return seg.charAt(0).toUpperCase() + seg.slice(1);
    }

    function resolveIconSource(entry, key) {
        const iconName = entry?.icon ?? "";
        if (iconName.startsWith("/"))
            return "file://" + iconName;
        if (iconName.length > 0)
            return Quickshell.iconPath(iconName, "application-x-executable");
        return Quickshell.iconPath(key || "", "application-x-executable");
    }

    Rectangle {
        id: plate
        width: root.plateSize
        height: root.plateSize
        x: 0
        y: root.pressed
            ? (Theme.layout.dock?.pressOffset ?? 0.5)
            : (root.hovered ? -(Theme.layout.dock?.hoverLift ?? 1.5) : 0)
        radius: Theme.layout.dock?.plateRadius ?? 12
        color: root.hovered ? Theme.color.hover : Theme.color.tile
        border.width: Theme.hairlineWidth
        border.color: (root.focused || root.hovered || root.menuOpen)
            ? Theme.color.hairlineFocus
            : "transparent"

        Behavior on y {
            NumberAnimation {
                duration: root.hovered ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve(root.hovered ? "enter" : "exit")
            }
        }

        Behavior on color {
            ColorAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        Behavior on border.color {
            ColorAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        IconImage {
            anchors.centerIn: parent
            implicitSize: Theme.layout.dock?.icon ?? 28
            source: root.resolveIconSource(root.entry, root.appKey)
        }
    }

    // Static bottom LED row (stays anchored while keycap plate lifts).
    Item {
        id: ledRow
        width: root.plateSize
        height: root.ledHeight
        x: 0
        y: root.plateSize + root.ledTopMargin

        // Transient 3-dot launch radar while waiting for first window.
        DotGrid {
            anchors.centerIn: parent
            visible: root.launching && root.winCount === 0
            cols: root.radarDots
            rows: 1
            pitch: Theme.dots.specs?.bar?.pitch ?? 4
            dotSize: Theme.dots.specs?.bar?.size ?? 2
            round: false
            revision: root.radarStep
            lit: (x, y) => {
                if (Theme.reducedMotion) // static "launching" indicator
                    return 1;
                const idx = (x - root.radarStep + root.radarDots) % root.radarDots;
                if (idx === 0)
                    return Qt.rgba(Theme.color.text.r, Theme.color.text.g, Theme.color.text.b, root.radarDimAlpha);
                return idx === 1 ? 1 : 2;
            }
        }

        // Focused accent pill.
        Rectangle {
            anchors.centerIn: parent
            visible: !(root.launching && root.winCount === 0) && root.focused
            width: Theme.layout.dock?.focusPill?.[0] ?? 10
            height: root.ledHeight
            radius: height / 2
            color: Theme.color.accent
        }

        // Running unfocused window dots (max 3).
        Row {
            anchors.centerIn: parent
            visible: !(root.launching && root.winCount === 0) && !root.focused && root.winCount > 0
            spacing: Theme.layout.dock?.ledGap ?? 3

            Repeater {
                model: Math.min(root.winCount, Theme.layout.dock?.windowDotMax ?? 3)
                Rectangle {
                    width: Theme.layout.dock?.windowDot ?? 3
                    height: width
                    radius: width / 2
                    color: Theme.color.textMuted
                }
            }
        }
    }

    Timer {
        running: root.launching && root.winCount === 0 && !Theme.reducedMotion
        interval: Theme.motion.quick ?? 140
        repeat: true
        onTriggered: root.radarStep = (root.radarStep + 1) % root.radarDots
    }

    MouseArea {
        id: mouse
        property real pressSceneX: 0
        property real grabX: 0
        property bool dragged: false

        anchors.fill: parent
        anchors.leftMargin: -Math.floor((Theme.layout.dock?.gap ?? 6) / 2)
        anchors.rightMargin: -Math.floor((Theme.layout.dock?.gap ?? 6) / 2)
        anchors.topMargin: -((Theme.layout.dock?.padY ?? 6) + Theme.hairlineWidth)
        anchors.bottomMargin: -Math.max(2, (Theme.layout.dock?.padY ?? 6) - (Theme.layout.dock?.ledTopMargin ?? 2) - (Theme.layout.dock?.focusPill?.[1] ?? 3))
        hoverEnabled: true
        cursorShape: root.reordering ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton

        onPressed: ev => {
            if (ev.button !== Qt.LeftButton)
                return;
            dragged = false;
            pressSceneX = mapToItem(null, ev.x, ev.y).x;
            grabX = mapToItem(root, ev.x, ev.y).x;
        }

        onPositionChanged: ev => {
            if (!(ev.buttons & Qt.LeftButton))
                return;
            const sceneX = mapToItem(null, ev.x, ev.y).x;
            if (dragged) {
                root.reorderMoved(sceneX);
            } else if (Math.abs(sceneX - pressSceneX) > root.reorderThreshold) {
                dragged = true;
                root.reorderStarted(sceneX, grabX);
            }
        }

        onReleased: ev => {
            if (ev.button === Qt.LeftButton && dragged) {
                root.reorderMoved(mapToItem(null, ev.x, ev.y).x);
                root.reorderFinished(true);
            }
        }

        onCanceled: {
            if (dragged)
                root.reorderFinished(false);
            dragged = false;
        }

        onClicked: ev => {
            // MouseArea may still emit clicked after released when the tile follows it.
            if (root.reordering || (ev.button === Qt.LeftButton && dragged))
                return;
            if (ev.button === Qt.RightButton)
                root.rightClicked();
            else if (ev.button === Qt.MiddleButton)
                root.middleClicked();
            else
                root.leftClicked();
        }
    }
}
