pragma Singleton
import QtQuick
import Quickshell
import qs.services

// Central registry holding active primary Dock and TopIslands instances so a single
// modules/Ipc.qml can dispatch IPC commands without per-instance duplicate handlers.
Singleton {
    id: root

    property var dock: null
    property var islandsByScreen: ({})
    property var popupOrigins: ({})
    readonly property var islandInstances: Object.values(islandsByScreen)
    readonly property var primaryIslands: islandsFor(Config.resolvedPrimaryScreen)

    function islandsFor(name) { return islandsByScreen[name] ?? null; }

    function registerIslands(name, instance) {
        islandsByScreen = Object.assign({}, islandsByScreen, { [name]: instance });
    }

    function unregisterIslands(name, instance) {
        if (islandsByScreen[name] !== instance)
            return;
        const next = Object.assign({}, islandsByScreen);
        delete next[name];
        islandsByScreen = next;
    }
    function popupScreen(slot, widget) {
        const name = popupOrigins[slot];
        return (name && Config.widgetOnScreen(widget, name) ? Quickshell.screens.find(screen => screen.name === name) : null)
            ?? Config.widgetScreenObject(widget)
            ?? Quickshell.screens.find(screen => screen.name === Config.resolvedPrimaryScreen);
    }

    function toggleFromIsland(slot, screen) {
        const target = root[slot];
        if (!target)
            return;
        if (target.shown && target.screen !== screen)
            target.close();
        if (screen && popupOrigins[slot] !== screen.name)
            popupOrigins = Object.assign({}, popupOrigins, { [slot]: screen.name });
        toggleOnly(target);
    }

    // Overlays: each must expose toggle(), open(), close() and a `shown` bool.
    property var launcher: null
    property var runner: null
    property var notificationCenter: null
    property var controlCenter: null
    property var switcher: null
    property var clipboard: null
    property var weatherPopup: null
    property var mediaPopup: null
    property var sysMonitorPopup: null
    property var aiUsagePopup: null
    property var trayPopup: null
    property var calendarPopup: null
    property var clockPopup: null
    property var contextMenu: null
    property var widgetEditor: null
    // Native window, not part of the mutually exclusive layer-shell overlays.
    property var settingsWindow: null

    SystemClock {
        id: minuteClock
        precision: SystemClock.Minutes
    }
    readonly property date now: minuteClock.date

    function formatRelativeTime(date, tickDate) {
        if (!date)
            return "NOW";
        const nowMs = Math.max(Date.now(), tickDate ? tickDate.getTime() : 0);
        const mins = Math.floor((nowMs - date.getTime()) / 60000);
        if (mins < 1)
            return "NOW";
        if (mins < 60)
            return `${mins}M`;
        const hrs = Math.floor(mins / 60);
        if (hrs < 24)
            return `${hrs}H`;
        return `${Math.floor(hrs / 24)}D`;
    }

    function closeOthers(target) {
        const keepLauncher = (target === contextMenu && contextMenu?.keepOverlay);
        if (dock && target !== dock && dock.menuOpen)
            dock.closeMenu();
        if (dock && target !== dock && dock.previewOpen)
            dock.closePreview();
        for (const other of [launcher, runner, notificationCenter, controlCenter, switcher, clipboard, weatherPopup, mediaPopup, sysMonitorPopup, aiUsagePopup, trayPopup, calendarPopup, clockPopup, contextMenu, widgetEditor]) {
            if (!other || other === target || !other.shown)
                continue;
            if (keepLauncher && other === launcher)
                continue;
            other.close();
        }
    }

    function toggleOnly(target) {
        closeOthers(target);
        target?.toggle();
    }
}
