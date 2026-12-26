//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import qs.services
import qs.modules
import qs.components

// UlingDots shell entry point.
// Default placement is the full islands and dock on the primary screen, with a
// compact clock on other screens. Widget preferences can target different outputs.
ShellRoot {
    id: root

    readonly property string primaryScreenName: Config.resolvedPrimaryScreen
    readonly property ShellScreen dockScreen: Config.widgetScreenObject("dock") ?? null
    // Singletons are created on first use; the notification daemon must own its D-Bus name
    // from startup, before any UI reads it.
    readonly property int notificationCount: Notifications.count
    // Alarms must ring even when the centre widget and its popup are hidden.
    readonly property bool timersReady: Timers.ready
    // Quiet (timed DND) restores its persistent deadline at startup too.
    readonly property bool quietActive: Quiet.active
    // Weather loads cache / starts its 15-min refresh on shell startup.
    readonly property bool weatherReady: Weather.hasData
    // Keep StatusNotifierWatcher active from startup.
    readonly property int trayCount: SystemTray.items.values.length
    // Display finds the DDC monitor at startup, so the first idle dim (hypridle) can reach it.
    readonly property bool externalDisplay: Display.hasExternal

    Variants {
        model: Quickshell.screens

        Scope {
            id: perScreen
            required property ShellScreen modelData
            readonly property bool primary: modelData.name === root.primaryScreenName

            WallpaperLayer {
                screen: perScreen.modelData
            }

            Loader {
                active: DesktopWidgets.editing || DesktopWidgets.shownOn(perScreen.modelData).length > 0
                sourceComponent: WidgetLayer { output: perScreen.modelData }
            }

            SnapPreviewOverlay {
                screen: perScreen.modelData
            }

            TopIslands {
                screen: perScreen.modelData
                compact: !perScreen.primary && Settings.legacyCentrePlacement
            }

            Loader {
                active: perScreen.primary
                sourceComponent: Scope {
                    NotificationToasts { screen: perScreen.modelData }
                    NotificationCenter { screen: perScreen.modelData }
                    Runner { screen: perScreen.modelData }
                    ControlCenter { screen: perScreen.modelData }
                    Clipboard { screen: perScreen.modelData }
                }
            }
        }
    }

    Dock {
        id: dockWindow
        screen: root.dockScreen
        placementAvailable: root.dockScreen !== null
    }
    MediaPill {
        dock: dockWindow
    }
    Launcher { screen: ShellRegistry.popupScreen("launcher", "leftIsland") ?? null }
    WeatherPopup { screen: ShellRegistry.popupScreen("weatherPopup", "centreIsland") ?? null }
    CalendarPopup { screen: ShellRegistry.popupScreen("calendarPopup", "centreIsland") ?? null }
    ClockPopup { screen: ShellRegistry.popupScreen("clockPopup", "centreIsland") ?? null }
    SysMonitorPopup { screen: ShellRegistry.popupScreen("sysMonitorPopup", "statsIsland") ?? null }
    AiUsagePopup { screen: ShellRegistry.popupScreen("aiUsagePopup", "aiUsageIsland") ?? null }
    TrayPopup { screen: ShellRegistry.popupScreen("trayPopup", "rightIsland") ?? null }

    Ipc {}
    SettingsWindow {}
    Switcher {}
    ContextMenu {}

    // `qs -p shell/qs ipc call shell reload` reloads the config without restarting.
    IpcHandler {
        target: "shell"
        function reload(): void {
            Quickshell.reload(true);
        }
    }
}
