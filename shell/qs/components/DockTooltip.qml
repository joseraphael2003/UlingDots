import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import qs.services

// Hover tooltip pill anchored above a DockTile.
PopupWindow {
    id: root

    property var dockWindow: null
    property Item targetItem: null
    property string appName: ""
    property int windowCount: 0
    property bool shown: false

    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int sidePad: shadowBlur
    readonly property int bottomPad: shadowBlur + shadowOffsetY
    readonly property int gapAboveDock: Theme.component.dockTooltip?.gapAboveDock ?? 5

    visible: shown && dockWindow !== null && targetItem !== null && appName.length > 0
    color: "transparent"
    grabFocus: false
    mask: Region {}

    implicitWidth: Math.ceil(pill.implicitWidth + sidePad * 2)
    implicitHeight: Math.ceil(pill.implicitHeight + sidePad + bottomPad)

    function updateAnchorRect() {
        if (!dockWindow || !targetItem)
            return;
        const p = dockWindow.mapFromItem(targetItem, 0, 0);
        anchor.rect = Qt.rect(
            Math.round(p.x),
            Math.round(bottomPad - gapAboveDock),
            Math.round(targetItem.width),
            1
        );
    }

    onTargetItemChanged: updateAnchorRect()
    onShownChanged: if (shown) updateAnchorRect()
    onAppNameChanged: if (shown) updateAnchorRect()

    anchor.window: dockWindow
    anchor.edges: Edges.Top
    anchor.gravity: Edges.Top
    anchor.adjustment: PopupAdjustment.SlideX

    RectangularShadow {
        anchors.fill: pill
        offset: Qt.vector2d(0, root.shadowOffsetY)
        blur: root.shadowBlur
        radius: pill.radius
        color: Theme.popupShadowColor
        opacity: pill.opacity
    }

    Rectangle {
        id: pill
        x: root.sidePad
        y: root.sidePad
        implicitWidth: row.implicitWidth + (Theme.component.dockTooltip?.padX ?? 8) * 2
        implicitHeight: Theme.component.dockTooltip?.height ?? 22
        radius: Theme.radius.control ?? 8
        color: Theme.color.surface
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline
        opacity: root.visible ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.motion.instant ?? 80
            }
        }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: Theme.component.dockTooltip?.gap ?? 6

            Text {
                text: root.appName
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Text {
                visible: root.windowCount > 1
                text: `· ${root.windowCount}`
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }
        }
    }
}
