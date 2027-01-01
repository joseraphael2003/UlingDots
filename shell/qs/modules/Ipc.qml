import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

// Centralized IPC handlers (instantiated once in shell.qml so monitor reconnects
// never register duplicate dock/islands targets).
Scope {
    id: root
    Component.onCompleted: {
        ShellRegistry.widgetEditor = DesktopWidgets.editHandle;
        DesktopWidgets._beforeEdit = () => ShellRegistry.closeOthers(ShellRegistry.widgetEditor);
    }

    IpcHandler {
        target: "capture"
        function begin(): void {
            Capture.active = true;
        }
        function end(): void {
            Capture.active = false;
        }
    }

    IpcHandler {
        target: "dock"
        function openMenu(appKey: string): void {
            ShellRegistry.dock?.openMenu(appKey);
        }
        function closeMenu(): void {
            ShellRegistry.dock?.closeMenu();
        }
        function hoverApp(appKey: string): void {
            ShellRegistry.dock?.hoverApp(appKey);
        }
    }

    // Overlays. Only one of launcher / runner / notification centre / control center is open at a time.
    function _only(o) {
        ShellRegistry.toggleOnly(o);
    }
    IpcHandler {
        target: "launcher"
        function toggle(): void {
            root._only(ShellRegistry.launcher);
        }
    }
    IpcHandler {
        target: "runner"
        function toggle(): void {
            root._only(ShellRegistry.runner);
        }
    }
    IpcHandler {
        target: "notifications"
        function toggle(): void {
            root._only(ShellRegistry.notificationCenter);
        }
        function toggleDnd(): void {
            Quiet.setEnabled(!Notifications.dnd);
        }
        function clear(): void {
            Notifications.clearAll();
        }
    }
    IpcHandler {
        target: "controlcenter"
        function toggle(): void {
            root._only(ShellRegistry.controlCenter);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.controlCenter);
            ShellRegistry.controlCenter?.open();
        }
        function openPage(page: string): void {
            ShellRegistry.closeOthers(ShellRegistry.controlCenter);
            ShellRegistry.controlCenter?.openPage(page);
        }
        function close(): void {
            ShellRegistry.controlCenter?.close();
        }
    }
    IpcHandler {
        target: "settings"
        function open(): void {
            ShellRegistry.settingsWindow?.open();
        }
        function close(): void {
            ShellRegistry.settingsWindow?.close();
        }
        function toggle(): void {
            ShellRegistry.settingsWindow?.toggle();
        }
        function openPage(page: string): void {
            ShellRegistry.settingsWindow?.openPage(page);
        }
    }
    IpcHandler {
        target: "switcher"
        function next(): void {
            ShellRegistry.switcher?.next();
        }
        function prev(): void {
            ShellRegistry.switcher?.prev();
        }
        function commit(): void {
            ShellRegistry.switcher?.commit();
        }
        function cancel(): void {
            ShellRegistry.switcher?.cancel();
        }
    }
    IpcHandler {
        target: "clipboard"
        function toggle(): void {
            root._only(ShellRegistry.clipboard);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.clipboard);
            ShellRegistry.clipboard?.open();
        }
        function close(): void {
            ShellRegistry.clipboard?.close();
        }
    }
    IpcHandler {
        target: "weather"
        function toggle(): void {
            root._only(ShellRegistry.weatherPopup);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.weatherPopup);
            ShellRegistry.weatherPopup?.open();
        }
        function close(): void {
            ShellRegistry.weatherPopup?.close();
        }
    }
    IpcHandler {
        target: "media"
        function toggle(): void {
            root._only(ShellRegistry.mediaPopup);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.mediaPopup);
            ShellRegistry.mediaPopup?.open();
        }
        function close(): void {
            ShellRegistry.mediaPopup?.close();
        }
    }

    // Diagnostics: `qs -p shell/qs ipc call debug windowRects`
    IpcHandler {
        target: "debug"
        function windowRects(): string {
            return JSON.stringify(Windows.rects);
        }
    }

    // `ipc call theme dump` prints the resolved tokens; scripts/theme.py dump must print the same.
    IpcHandler {
        target: "theme"
        function dump(): string {
            return Theme.dump();
        }
    }

    IpcHandler {
        target: "sysmonitor"
        function toggle(): void {
            root._only(ShellRegistry.sysMonitorPopup);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.sysMonitorPopup);
            ShellRegistry.sysMonitorPopup?.open();
        }
        function close(): void {
            ShellRegistry.sysMonitorPopup?.close();
        }
    }

    IpcHandler {
        target: "islands"
        function setWeatherHover(hovered: bool): void {
            ShellRegistry.primaryIslands?.setWeatherHover(hovered);
        }
    }

    // Wallpaper: `ipc call wallpaper set /path.jpg` (every screen) or
    // `ipc call wallpaper setScreen /path.jpg <output>` (that screen only).
    IpcHandler {
        target: "wallpaper"
        function set(path: string): void {
            Wallpaper.set(path);
        }
        function setScreen(path: string, screen: string): void {
            Wallpaper.setScreen(path, screen);
        }
        function get(): string {
            return Wallpaper.image;
        }
    }

    IpcHandler {
        target: "tray"
        function toggle(): void {
            root._only(ShellRegistry.trayPopup);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.trayPopup);
            ShellRegistry.trayPopup?.open();
        }
        function close(): void {
            ShellRegistry.trayPopup?.close();
        }
    }

    IpcHandler {
        target: "calendar"
        function toggle(): void {
            root._only(ShellRegistry.calendarPopup);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.calendarPopup);
            ShellRegistry.calendarPopup?.open();
        }
        function close(): void {
            ShellRegistry.calendarPopup?.close();
        }
    }

    IpcHandler {
        target: "clock"
        function toggle(): void {
            root._only(ShellRegistry.clockPopup);
        }
        function open(): void {
            ShellRegistry.closeOthers(ShellRegistry.clockPopup);
            ShellRegistry.clockPopup?.open();
        }
        function close(): void {
            ShellRegistry.clockPopup?.close();
        }
    }

    IpcHandler {
        target: "menu"
        function close(): void {
            ShellRegistry.contextMenu?.close();
        }
        function openDesktop(x: int, y: int): void {
            const screen = ShellRegistry.primaryIslands?.screen ?? null;
            const home = Quickshell.env("HOME");
            const launchDefault = Quickshell.shellDir + "/../../scripts/launch-default";
            ShellRegistry.contextMenu?.openAt(screen, x, y, [
                {
                    label: "Change Wallpaper…",
                    icon: "image",
                    action: () => {
                        ShellRegistry.settingsWindow?.openPage("wallpaper");
                        ShellRegistry.settingsWindow?.chooseWallpaper(screen?.name ?? "");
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
                    action: () => DesktopWidgets.startEdit(screen?.name ?? "")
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

    // Idle dim (hypridle): `ipc call idle dim` / `undim` — external monitor backlight via DDC.
    IpcHandler {
        target: "idle"
        function dim(): void {
            Display.idleDim();
        }
        function undim(): void {
            Display.idleRestore();
        }
    }

    IpcHandler {
        target: "widgets"
        function edit(): void {
            DesktopWidgets.startEdit("");
        }
        function done(): void {
            DesktopWidgets.stopEdit();
        }
        function toggle(): void {
            DesktopWidgets.toggleEdit("");
        }
    }

    // Drag-to-snap drawing for hypr/snap.lua. `seq` is its message number: older ones are ignored.
    IpcHandler {
        target: "snap"
        function preview(seq: int, monitor: string, zone: string, x: int, y: int, w: int, h: int): void {
            SnapPreview.show(seq, monitor, zone, x, y, w, h);
        }
        function hide(seq: int): void {
            SnapPreview.hide(seq);
        }
        function picker(seq: int, monitor: string, hotIndex: int, spec: string): void {
            SnapPreview.showPicker(seq, monitor, hotIndex, spec);
        }
        function hidePicker(seq: int): void {
            SnapPreview.hidePicker(seq);
        }
        function flash(seq: int, monitor: string, zone: string, x: int, y: int, w: int, h: int): void {
            SnapPreview.flash(seq, monitor, zone, x, y, w, h);
        }
    }
}
