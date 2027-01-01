import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

// Full-screen wallpaper on the background layer of one screen. A new image fades in over the
// old one once it has decoded, so there is never a black frame between them.
PanelWindow {
    id: root

    readonly property string source: Wallpaper.pathFor(screen?.name ?? "")

    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "uling-dots-wallpaper"
    exclusionMode: ExclusionMode.Ignore // full screen, under the reserved island strip too
    anchors { top: true; bottom: true; left: true; right: true }
    color: Theme.color.well

    // a = shown image, b = incoming image fading in on top.
    property Image shown: a

    function _show(path: string): void {
        const next = shown === a ? b : a;
        next.opacity = 0;
        next.z = 1;
        shown.z = 0;
        next.source = ""; // the slot may still hold this same file: force a fresh load
        next.source = path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
        if (!path)
            shown.opacity = 0; // no wallpaper: plain background
    }

    onSourceChanged: _show(source)
    Component.onCompleted: _show(source)

    component Layer: Image {
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        mipmap: true
        // Decode at screen size, not the file's full resolution.
        sourceSize.width: root.width * (root.screen?.devicePixelRatio ?? 1)
        sourceSize.height: root.height * (root.screen?.devicePixelRatio ?? 1)
        Behavior on opacity {
            NumberAnimation {
                duration: (Theme.motion.standard ?? 190) * 2
                easing.type: Easing.OutCubic
            }
        }
        onStatusChanged: {
            if (status === Image.Ready && root.shown !== this && z === 1) {
                opacity = 1;
                root.shown = this;
            } else if (status === Image.Error || (status === Image.Null && z === 1)) {
                opacity = 0;
            }
        }
    }

    // Keep Awake (Control Center): blocks idle dim / lock / screen off for the whole session.
    // Hyprland only counts an inhibitor whose surface is visible when it is created, and does not
    // look again once the layer has faded in, so it waits for that.
    IdleInhibitor {
        window: root
        enabled: Power.keepAwake && settled.done
    }

    Timer {
        id: settled
        property bool done: false
        interval: 2000
        running: root.backingWindowVisible
        onRunningChanged: if (!root.backingWindowVisible) done = false
        onTriggered: done = true
    }

    Layer { id: a }
    Layer { id: b }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: ev => {
            if (!ShellRegistry.contextMenu)
                return;
            const home = Quickshell.env("HOME");
            const launchDefault = Quickshell.shellDir + "/../../scripts/launch-default";
            ShellRegistry.contextMenu.openAt(root.screen, ev.x, ev.y, [
                {
                    label: "Change Wallpaper…",
                    icon: "image",
                    action: () => {
                        ShellRegistry.settingsWindow?.openPage("wallpaper");
                        ShellRegistry.settingsWindow?.chooseWallpaper(root.screen?.name ?? "");
                    }
                },
                {
                    label: "Open Terminal Here",
                    icon: "terminal",
                    action: () => Quickshell.execDetached([launchDefault, "terminal", home])
                },
                {
                    label: "Open Downloads",
                    icon: "download",
                    action: () => Quickshell.execDetached([launchDefault, "files", home + "/Downloads"])
                },
                { type: "separator" },
                {
                    label: "Control Center",
                    icon: "instant_mix",
                    action: () => {
                        ShellRegistry.closeOthers(ShellRegistry.controlCenter);
                        ShellRegistry.controlCenter?.open();
                    }
                },
                {
                    label: "Edit widgets",
                    icon: "widgets",
                    action: () => DesktopWidgets.startEdit(root.screen?.name ?? "")
                },
                {
                    label: "Settings",
                    icon: "tune",
                    action: () => {
                        ShellRegistry.settingsWindow?.open();
                    }
                },
                {
                    label: "Display Settings",
                    icon: "monitor",
                    action: () => {
                        ShellRegistry.closeOthers(ShellRegistry.controlCenter);
                        ShellRegistry.controlCenter?.openPage("display");
                    }
                }
            ], "DESKTOP");
        }
    }
}
