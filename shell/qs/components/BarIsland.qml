import QtQuick
import qs.services
import "../services/islandLayout.js" as IslandLayout

// One island of the top bar (see TopIslands). It slides away and fades when it is not shown.
Island {
    id: root

    required property int index
    required property var modelData // { zone, screen, items }
    required property var bar

    readonly property string zone: modelData?.zone ?? ""
    readonly property var shape: bar.layout.islands[index] ?? null
    readonly property bool placed: (shape?.width ?? 0) > 0
    readonly property bool shown: placed && bar.zoneShown(zone)
    readonly property bool hovered: hover.hovered

    Component.onCompleted: bar.setPill(index, root)
    Component.onDestruction: bar.setPill(index, null, root)
    onHoveredChanged: bar.updateFullscreenPeek()

    x: bar.pillX(index)
    y: shown ? bar.topGap : -(bar.islandHeight + 4)
    opacity: shown ? 1 : 0
    visible: opacity > 0.01
    padX: 0
    spacing: 0
    alignRight: zone === "right"

    Behavior on y {
        NumberAnimation {
            duration: root.shown ? (Theme.motion.standard ?? 190) : (Theme.motion.exit ?? 110)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.curve(root.shown ? "enter" : "exit")
        }
    }

    Behavior on opacity {
        NumberAnimation {
            duration: root.shown ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
        }
    }

    HoverHandler { id: hover }

    Repeater {
        model: IslandLayout.segments(root.modelData?.items ?? [])

        BarSlot {
            bar: root.bar
            shape: root.shape
        }
    }
}
