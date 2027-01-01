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
    property var popupOrigins: ({}) // popup -> { screen, item } of the last click
    // The bar items each popup belongs to.
    readonly property var popupItems: ({
        launcher: ["launcher"], clockPopup: ["clock"], calendarPopup: ["date"], weatherPopup: ["weather"],
        sysMonitorPopup: ["cpu", "gpu", "ram", "network"], aiUsagePopup: ["aiUsage"], trayPopup: ["tray"]
    })
    // Sizes for islandLayout.js.
    readonly property var islandMetrics: {
        const island = Theme.layout.island ?? {};
        const own = Theme.component.islands ?? {};
        return {
            gap: island.gap ?? 8, statGap: own.statGap ?? 3, divider: Theme.hairlineWidth,
            pad: island.padX ?? 12, tightPad: island.rightPadX ?? 10, side: island.sideGap ?? 12,
            islandGap: own.gap ?? 8, slack: own.slack ?? 16
        };
    }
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

    // The screen it was last opened on while the bar there has its item, else the first with it.
    function popupScreen(slot) {
        const has = name => Config.islandsOn(name).some(island => popupItems[slot].some(item => island.items.includes(item)));
        const connected = Quickshell.screens.map(screen => screen.name);
        const names = [popupOrigins[slot]?.screen, Config.resolvedPrimaryScreen].concat(connected);
        const name = names.find(name => connected.includes(name) && has(name)) ?? Config.resolvedPrimaryScreen;
        return Quickshell.screens.find(screen => screen.name === name) ?? null;
    }

    // The item the popup was opened from, else the first of its items that is shown; "" for none.
    function popupItem(slot) {
        const bar = islandsFor(popupScreen(slot)?.name ?? "");
        return [popupOrigins[slot]?.item].concat(popupItems[slot]).find(item => bar?.layout.items[item]) ?? "";
    }

    // See TopIslands.anchorX.
    function popupAnchorX(slot, fallback) {
        const x = islandsFor(popupScreen(slot)?.name ?? "")?.anchorX(popupItem(slot)) ?? -1;
        return x < 0 ? fallback : x;
    }

    // `item` only from the bar itself: opened from elsewhere the popup goes to its first item.
    function toggleFromIsland(slot, screen, item) {
        const target = root[slot];
        if (!target)
            return;
        if (target.shown && target.screen !== screen)
            target.close();
        if (screen)
            popupOrigins = Object.assign({}, popupOrigins, { [slot]: { screen: screen.name, item: item ?? "" } });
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

    // The next one to open it may not be an item of the bar.
    function forgetPopupItem(slot) {
        if (popupOrigins[slot]?.item)
            popupOrigins = Object.assign({}, popupOrigins, { [slot]: { screen: popupOrigins[slot].screen, item: "" } });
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
