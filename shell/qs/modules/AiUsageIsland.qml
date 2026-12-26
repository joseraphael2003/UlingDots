import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.services

PanelWindow {
    id: root

    required property real topGap
    required property real leftX
    required property real availableWidth
    required property bool allowed
    required property bool screenFullscreen

    readonly property var tokens: Theme.component?.aiUsage
    readonly property var barDots: Theme.dots?.specs?.bar
    readonly property real islandHeight: Theme.layout?.island?.height ?? 28
    readonly property bool islandShown: AiUsage.available && allowed && availableWidth >= implicitWidth

    function closeMenu() {
        const menu = ShellRegistry.contextMenu;
        if (menu?.owner === "ai-usage-island" && menu.screen === root.screen)
            menu.close();
    }

    function togglePopup() {
        ShellRegistry.toggleFromIsland("aiUsagePopup", root.screen);
    }

    onIslandShownChanged: {
        if (!islandShown)
            closeMenu();
    }
    Component.onDestruction: closeMenu()

    visible: islandShown || surface.opacity > 0.01
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-islands"
    WlrLayershell.layer: screenFullscreen ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors {
        top: true
        left: true
    }
    margins.left: leftX
    implicitWidth: Math.ceil(hit.implicitWidth + surface.padX * 2)
    implicitHeight: Math.ceil(topGap + islandHeight)

    Region { id: emptyMask }
    Region { id: islandMask; item: surface }
    mask: islandShown ? islandMask : emptyMask

    Island {
        id: surface
        width: root.implicitWidth
        height: root.islandHeight
        y: root.islandShown ? root.topGap : -(height + (Theme.space?.unit ?? 4))
        opacity: root.islandShown ? 1 : 0

        Behavior on y {
            NumberAnimation {
                duration: root.islandShown ? (Theme.motion?.standard ?? 190) : (Theme.motion?.exit ?? 110)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve(root.islandShown ? "enter" : "exit")
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: root.islandShown ? (Theme.motion?.quick ?? 140) : (Theme.motion?.exit ?? 110)
            }
        }

        IslandHit {
            id: hit
            hitHeight: root.tokens?.hitHeight ?? 24
            spacing: surface.spacing
            forceHover: ShellRegistry.aiUsagePopup?.shown ?? false

            Accessible.role: Accessible.Button
            Accessible.name: forceHover ? "Close AI usage" : "Open AI usage"
            Accessible.onPressAction: root.togglePopup()

            onClicked: event => {
                if (event.button === Qt.LeftButton) {
                    root.togglePopup();
                } else if (event.button === Qt.RightButton && ShellRegistry.contextMenu) {
                    const p = hit.mapToItem(null, event.x, event.y);
                    ShellRegistry.contextMenu.openAt(root.screen, root.leftX + p.x, p.y, [
                        { label: "Refresh", action: () => AiUsage.refresh() }
                    ], "AI USAGE", "", { owner: "ai-usage-island" });
                }
            }

            Icon {
                name: "token"
                size: Theme.iconSizes?.bar ?? 18
                color: Theme.color?.text ?? "#F5F5F7"
            }

            VDivider {}

            Column {
                spacing: root.tokens?.islandServiceGap ?? 3

                Repeater {
                    model: AiUsage.islandRows.length

                    DotGrid {
                        required property int index
                        readonly property var usage: AiUsage.islandRows[index]
                        cols: root.tokens?.islandCols ?? 24
                        pitch: root.barDots?.pitch ?? 4
                        dotSize: root.barDots?.size ?? 2
                        round: false
                        accentColor: Theme.color?.aiUsage?.[usage.service] ?? Theme.color.accent
                        revision: Math.max(0, Math.round(usage.leftPct * cols / 100))
                        lit: (x, y) => x < revision ? 1 : 0
                    }
                }
            }
        }
    }
}
