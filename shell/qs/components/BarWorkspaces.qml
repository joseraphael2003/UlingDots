import QtQuick
import qs.services
import qs.modules

// The marks have room of their own at both ends, so they reach a little into the gaps.
Item {
    id: root

    required property var bar
    readonly property int overhang: Theme.layout.island?.hitOverhang ?? 4
    readonly property var reports: ({
        workspaces: Settings.workspacesEnabled
            ? [indicator.fullWidth - overhang * 2, indicator.compactWidth - overhang * 2] : null
    })

    implicitWidth: indicator.implicitWidth - overhang * 2
    implicitHeight: indicator.implicitHeight

    WorkspaceIndicator {
        id: indicator
        x: -root.overhang
        screenName: root.bar.screenName
        compactMode: root.bar.levelOf("workspaces") > 0
        onMenuRequested: (cell, x, y, items, title) => root.bar.openMenu(cell, x, y, items, title, "workspaces")
    }
}
