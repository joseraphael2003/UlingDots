import QtQuick
import Quickshell.Services.SystemTray
import qs.services
import qs.modules

IslandHit {
    id: root

    required property var bar
    readonly property var trayItems: SystemTray.items.values
    readonly property bool attention: trayItems.some(item => item?.status === Status.NeedsAttention)
    readonly property var reports: ({ tray: trayItems.length > 0 ? [Math.ceil(implicitWidth)] : null })

    forceHover: ShellRegistry.trayPopup?.shown ?? false
    onClicked: ShellRegistry.toggleFromIsland("trayPopup", bar.screen, "tray")

    BarIcon {
        cols: 2
        rows: 2
        iconName: "more_horiz"
        iconColor: root.attention ? Theme.color.accent : (root.hovered ? Theme.color.text : Theme.color.textSecondary)
        revision: (root.attention ? 2 : 1) + (root.hovered ? 10 : 0)
        lit: (x, y) => {
            if (root.attention)
                return (x === 1 && y === 0) ? 1 : Theme.color.text;
            return root.hovered ? Theme.color.text : Theme.color.textSecondary;
        }
    }
}
