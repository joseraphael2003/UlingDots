import QtQuick
import Quickshell.Hyprland
import qs.services
import qs.modules

Item {
    id: root

    required property var bar
    readonly property var sizes: Theme.component.islands?.activeAppWidths ?? [220, 120, 72]
    readonly property int fontSize: Theme.fontSizes.ui.caption ?? 11
    readonly property var reports: ({ activeApp: sizes.map(size => Math.min(size, Math.ceil(label.implicitWidth))) })
    property string _menuAddress: ""

    implicitWidth: reports.activeApp[bar.levelOf("activeApp")]
    implicitHeight: label.implicitHeight

    function _name(w) {
        return w ? Windows.appDisplayName(w).toUpperCase() : "DESKTOP";
    }

    function _live(address) {
        return address ? Windows.windows.find(w => w && Windows.windowAddress(w.id) === address) ?? null : null;
    }

    function _menuItems(w, address) {
        const withWindow = action => () => {
            const live = root._live(address);
            if (live)
                action(live);
        };
        const spaces = [];
        for (let n = 1; n <= 10; n++) {
            spaces.push({
                label: `Workspace ${n}`,
                active: w.workspaceId === n,
                action: withWindow(live => Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + n
                    + ', window = "' + Windows.windowSelector(Windows.windowAddress(live.id)) + '" })'))
            });
        }
        return [
            {
                label: w.minimized ? "Restore" : "Minimize",
                icon: w.minimized ? "open_in_full" : "minimize",
                action: withWindow(live => live.minimized ? Windows.activate(live.id) : Windows.minimize(live.id))
            },
            {
                label: w.maximized ? "Restore" : "Maximize",
                icon: w.maximized ? "close_fullscreen" : "fullscreen",
                action: withWindow(live => Windows.maximize(live.id))
            },
            ...(Settings.workspacesEnabled ? [{ label: "Move to Workspace", icon: "drive_file_move", submenu: spaces }] : []),
            { type: "separator" },
            { label: "Close", icon: "close", danger: true, action: withWindow(live => Windows.close(live.id)) }
        ];
    }

    function openMenu(x, y) {
        const w = Windows.activeWindow;
        const address = w ? Windows.windowAddress(w.id) : "";
        if (!address)
            return;
        _menuAddress = address;
        bar.openMenu(root, x, y, _menuItems(w, address), _name(w), "active-app");
    }

    Connections {
        target: Windows
        function onWindowsChanged() {
            const menu = ShellRegistry.contextMenu;
            if (!root._menuAddress || !menu?.shown || menu.owner !== "active-app")
                return;
            const live = root._live(root._menuAddress);
            if (live) {
                menu.updateItems(root._menuItems(live, root._menuAddress), root._name(live), "");
            } else {
                root._menuAddress = "";
                menu.close();
            }
        }
    }

    Text {
        id: label
        width: parent.width
        elide: Text.ElideRight
        text: root._name(Windows.activeWindow)
        textFormat: Text.PlainText
        color: Theme.color.text
        font.family: Theme.font.ui
        font.pixelSize: root.fontSize
        font.letterSpacing: root.fontSize * (Theme.tracking.label ?? 0.08)
        font.features: ({ "tnum": 1 })
        lineHeight: 1.0
        renderType: Text.NativeRendering
    }

    MouseArea {
        anchors.centerIn: parent
        width: parent.width + (Theme.layout.island?.hitOverhang ?? 4) * 2
        height: Theme.layout.island?.height ?? 28
        acceptedButtons: Qt.RightButton
        onClicked: ev => {
            const p = mapToItem(root, ev.x, ev.y);
            root.openMenu(p.x, p.y);
        }
    }
}
