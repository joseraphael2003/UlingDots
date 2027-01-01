import QtQuick
import qs.services
import qs.modules

// What the four stats have in common: they all open the System monitor.
IslandHit {
    id: root

    required property var bar
    required property string item

    forceHover: (ShellRegistry.sysMonitorPopup?.shown ?? false) && ShellRegistry.popupItem("sysMonitorPopup") === item
        && ShellRegistry.sysMonitorPopup.screen === bar.screen
    onClicked: ev => {
        const open = () => ShellRegistry.toggleFromIsland("sysMonitorPopup", root.bar.screen, root.item);
        if (ev.button === Qt.RightButton)
            root.bar.openMenu(root, ev.x, ev.y, [{ label: "Open SysMonitor", icon: "monitoring", action: open }], "TELEMETRY", "stats");
        else
            open();
    }
}
