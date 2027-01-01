import QtQuick
import qs.services
import qs.modules

IslandHit {
    id: root

    required property var bar
    readonly property var tokens: Theme.component.aiUsage ?? ({})
    readonly property real pitch: Theme.dots.specs?.bar?.pitch ?? 4
    readonly property int fullCols: tokens.islandCols ?? 24
    readonly property int smallCols: Math.round(fullCols / 2)
    readonly property bool small: bar.levelOf("aiUsage") > 0
    readonly property int fullWidth: Math.ceil(implicitWidth + (small ? (fullCols - smallCols) * pitch : 0))
    readonly property var reports: ({ aiUsage: AiUsage.available ? [fullWidth, fullWidth - (fullCols - smallCols) * pitch] : null })

    function togglePopup() {
        ShellRegistry.toggleFromIsland("aiUsagePopup", bar.screen, "aiUsage");
    }

    hitHeight: tokens.hitHeight ?? 24
    spacing: Theme.layout.island?.gap ?? 8
    forceHover: ShellRegistry.aiUsagePopup?.shown ?? false

    Accessible.role: Accessible.Button
    Accessible.name: forceHover ? "Close AI usage" : "Open AI usage"
    Accessible.onPressAction: togglePopup()

    onClicked: event => {
        if (event.button === Qt.LeftButton)
            root.togglePopup();
        else if (event.button === Qt.RightButton)
            root.bar.openMenu(root, event.x, event.y, [{ label: "Refresh", action: () => AiUsage.refresh() }], "AI USAGE", "ai-usage");
    }

    Icon {
        name: "token"
        size: Theme.iconSizes.bar ?? 18
        weight: Math.min(Theme.iconWeight, 400)
        color: Theme.color.text
    }

    VDivider {}

    Column {
        spacing: root.tokens.islandServiceGap ?? 3

        Repeater {
            model: AiUsage.islandRows

            Meter {
                required property var modelData
                cols: root.small ? root.smallCols : root.fullCols
                rows: 1
                pitch: root.pitch
                dotSize: Theme.dots.specs?.bar?.size ?? 2
                fillColor: modelData.color
                value: Math.max(0, Math.min(1, modelData.leftPct / 100))
            }
        }
    }
}
