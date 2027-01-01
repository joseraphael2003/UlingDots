import QtQuick
import qs.services
import qs.modules

IslandHit {
    id: root

    required property var bar
    readonly property var reports: ({ launcher: [Math.ceil(implicitWidth)] })

    hitHeight: Theme.iconSizes.bar ?? 18
    padX: 0
    overhang: 0
    hoverRadius: Theme.component.launcherBtn?.radius ?? 4
    onClicked: ShellRegistry.toggleFromIsland("launcher", bar.screen, "launcher")

    BarIcon {
        cols: 3
        rows: 3
        iconName: "apps"
        lit: (x, y) => (x === 1 && y === 1) ? 1 : 2
    }
}
