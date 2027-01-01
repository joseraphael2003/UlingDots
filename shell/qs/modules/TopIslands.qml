import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.components
import "../services/islandLayout.js" as IslandLayout

// The top bar of one screen: the islands from Settings.islands, drawn in one transparent layer
// across the screen. Only the islands take input, so clicks between them reach what is below, and
// every x in here is an x on the screen.
//
// Each item reports its widths (at full and at smaller sizes); islandLayout.js decides from them
// what is shown and how small. An item's widths must never depend on the size it is shown at.
//
// Fullscreen hides the bar. Resting the pointer at the top edge brings the centre and right
// islands back until it leaves them.
Scope {
    id: root

    required property ShellScreen screen
    property bool weatherHoverOverride: false

    readonly property string screenName: root.screen?.name ?? ""
    readonly property real screenW: root.screen?.width ?? 2560
    readonly property real topGap: Theme.layout.island?.topGap ?? 6
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real islandHeight: Theme.layout.island?.height ?? 28
    readonly property int islandGap: ShellRegistry.islandMetrics.islandGap
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8

    readonly property bool screenFullscreen: screenName.length > 0 && Windows.fullscreenScreens.includes(screenName)
    property bool fullscreenPeeking: false

    // ---- layout ------------------------------------------------------------------------------

    // As text: a settings change that leaves this screen's islands alone must not rebuild them.
    readonly property string _islandsText: JSON.stringify(Config.islandsOn(screenName))
    readonly property var islands: JSON.parse(_islandsText)
    readonly property var volumeRun: IslandLayout.segments([].concat(...islands.map(island => island.items)
        .filter(items => items.includes("volume")))).find(run => run.includes("volume")) ?? []
    property var widths: ({}) // item -> [full, smaller, …], null without data
    readonly property var _memory: ({ state: null })
    readonly property var layout: {
        const result = IslandLayout.fit(islands, widths, screenW, ShellRegistry.islandMetrics, _memory.state,
            volumeAlone.shown ? volumeAlone.implicitWidth + islandGap : 0);
        _memory.state = result.state;
        return result;
    }
    property var pills: [] // BarIsland per entry of `islands`

    function report(reports) {
        if (Object.keys(reports).some(item => JSON.stringify(reports[item]) !== JSON.stringify(widths[item])))
            widths = Object.assign({}, widths, reports);
    }

    function levelOf(item) {
        return layout.items[item]?.level ?? 0;
    }

    function zoneShown(zone) {
        return !screenFullscreen || (fullscreenPeeking && zone !== "left");
    }

    // Whether the item can be seen right now.
    function shows(item) {
        return !!layout.items[item] && zoneShown(_islandOf(item)?.zone);
    }

    function _islandOf(item) {
        return islands.find(island => island.items.includes(item)) ?? null;
    }

    // Where a popup of this item starts: at the island's edge for its first item. The clock's
    // popup is centred, so it gets the middle. -1 while the item is not in the bar.
    function anchorX(item) {
        const place = layout.items[item];
        const index = islands.indexOf(_islandOf(item));
        if (!place || !pills[index])
            return -1;
        const x = pills[index].x + place.x;
        return item === "clock" ? x + Math.floor(widths.clock[0] / 2) : x - layout.islands[index].padLeft;
    }

    function setPill(index, pill, old) {
        if (old && pills[index] !== old)
            return;
        const next = pills.slice();
        next[index] = pill;
        pills = next;
    }

    // Follows the drawn widths, so neighbours move along while an island grows or shrinks.
    function pillX(index) {
        const zone = islands[index]?.zone;
        const span = (from, to) => {
            let width = 0;
            for (let i = from; i < to; i++) {
                if (islands[i]?.zone === zone && pills[i]?.placed)
                    width += Math.ceil(pills[i].width) + islandGap;
            }
            return width;
        };
        if (zone === "left")
            return Math.round(sideGap + span(0, index));
        if (zone === "right")
            return Math.round(screenW - sideGap - (volumeAlone.shown ? volumeAlone.width + islandGap : 0)
                - span(index, islands.length) + islandGap);
        return Math.round((screenW - span(0, islands.length) + islandGap) / 2) + span(0, index);
    }

    readonly property var parts: ({
        launcher: launcherPart, workspaces: workspacesPart, activeApp: activeAppPart,
        cpu: cpuPart, gpu: gpuPart, ram: ramPart, network: networkPart, aiUsage: aiUsagePart,
        clock: clockPart, date: datePart, weather: weatherPart,
        wifi: wifiPart, bluetooth: bluetoothPart, battery: batteryPart, status: statusPart,
        tray: trayPart, notifications: notificationsPart
    })

    Component { id: launcherPart; BarLauncher { bar: root } }
    Component { id: workspacesPart; BarWorkspaces { bar: root } }
    Component { id: activeAppPart; BarActiveApp { bar: root } }
    Component {
        id: cpuPart
        BarStat {
            bar: root
            item: "cpu"
            label: "CPU"
            percent: SysStats.cpuPct
            hasTemperature: SysStats.hasCpuTemp
            temperature: SysStats.cpuTempReady ? `${SysStats.cpuTempC}°` : ""
        }
    }
    Component {
        id: gpuPart
        BarStat {
            bar: root
            item: "gpu"
            label: "GPU"
            available: SysStats.gpuName.length > 0
            percent: SysStats.gpuPct
            ready: SysStats.gpuReady
            asleep: SysStats.gpuAsleep
            hasTemperature: !SysStats.gpuTempMissing
            temperature: SysStats.gpuTempReady ? `${SysStats.gpuTempC}°` : ""
        }
    }
    Component { id: ramPart; BarStat { bar: root; item: "ram"; label: "RAM"; percent: SysStats.ramPct } }
    Component { id: networkPart; BarNetwork { bar: root } }
    Component { id: aiUsagePart; BarAiUsage { bar: root } }
    Component { id: clockPart; BarClock { bar: root } }
    Component { id: datePart; BarDate { bar: root } }
    Component { id: weatherPart; BarWeather { bar: root } }
    Component { id: wifiPart; BarStatusItem { bar: root; item: "wifi" } }
    Component { id: bluetoothPart; BarStatusItem { bar: root; item: "bluetooth" } }
    Component { id: batteryPart; BarStatusItem { bar: root; item: "battery" } }
    Component { id: statusPart; BarStatus { bar: root; items: root.volumeRun; alignRight: root._islandOf("volume")?.zone === "right" } }
    Component { id: trayPart; BarTray { bar: root } }
    Component { id: notificationsPart; BarNotifications { bar: root } }

    // ---- shared by the items -----------------------------------------------------------------

    function setWeatherHover(hovered) {
        root.weatherHoverOverride = !!hovered;
    }

    function openMenu(source, localX, localY, items, title, owner) {
        const p = source.mapToItem(null, localX, localY);
        ShellRegistry.contextMenu?.openAt(root.screen, p.x, p.y, items, title, "", { owner: owner });
    }

    function openDateMenu(source, localX, localY) {
        openMenu(source, localX, localY, [
            {
                label: "Open Calendar",
                icon: "calendar_month",
                action: () => ShellRegistry.toggleFromIsland("calendarPopup", root.screen, "date")
            },
            {
                label: "Open Weather",
                icon: "partly_cloudy_day",
                action: () => ShellRegistry.toggleFromIsland("weatherPopup", root.screen, "weather")
            }
        ], "DATE & WEATHER", "date-weather");
    }

    property int _volumeWheel: 0

    function handleVolumeWheel(ev) {
        const dy = ev.angleDelta.y;
        const dx = ev.angleDelta.x;
        if (dy === 0 || Math.abs(dx) > Math.abs(dy)) {
            ev.accepted = false;
            return;
        }
        ev.accepted = true;
        if ((_volumeWheel > 0 && dy < 0) || (_volumeWheel < 0 && dy > 0))
            _volumeWheel = 0;
        _volumeWheel += dy;
        wheelResetTimer.restart();
        const step = Theme.component.volumeWheelStep ?? 0.05;
        while (Math.abs(_volumeWheel) >= 120) {
            const dir = _volumeWheel > 0 ? 1 : -1;
            Audio.stepVolume(dir * step);
            _volumeWheel -= dir * 120;
        }
    }

    Timer {
        id: wheelResetTimer
        interval: 400
        onTriggered: root._volumeWheel = 0
    }

    property string registeredScreen: ""
    function syncRegistry() {
        ShellRegistry.unregisterIslands(registeredScreen, root);
        registeredScreen = screenName;
        if (registeredScreen)
            ShellRegistry.registerIslands(registeredScreen, root);
    }

    Component.onCompleted: syncRegistry()
    onScreenNameChanged: syncRegistry()
    Component.onDestruction: ShellRegistry.unregisterIslands(registeredScreen, root)

    // ---- fullscreen --------------------------------------------------------------------------

    function updateFullscreenPeek() {
        if (!root.screenFullscreen) {
            peekDwellTimer.stop();
            peekHideTimer.stop();
            root.fullscreenPeeking = false;
        } else if (!root.fullscreenPeeking) {
            peekHideTimer.stop();
            if (topEdgeHover.hovered)
                peekDwellTimer.start();
            else
                peekDwellTimer.stop();
        } else if (topEdgeHover.hovered || pills.some(pill => pill?.hovered)) {
            peekHideTimer.stop();
        } else {
            peekHideTimer.restart();
        }
    }

    onScreenFullscreenChanged: updateFullscreenPeek()

    Timer {
        id: peekDwellTimer
        interval: Theme.component.fullscreenPeekDwell ?? 250
        onTriggered: {
            if (root.screenFullscreen && topEdgeHover.hovered)
                root.fullscreenPeeking = true;
        }
    }

    Timer {
        id: peekHideTimer
        interval: Theme.component.fullscreenPeekHideDelay ?? 250
        onTriggered: root.fullscreenPeeking = false
    }

    // Thin top-edge sensor active only while fullscreen on this screen.
    PanelWindow {
        screen: root.screen
        visible: root.screenFullscreen && root.pills.some(pill => pill?.placed && pill.zone !== "left")
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
        anchors {
            top: true
            left: true
            right: true
        }
        implicitHeight: Theme.component.fullscreenPeekSensorHeight ?? 3
        WlrLayershell.namespace: "uling-dots-fullscreen-peek"
        WlrLayershell.layer: WlrLayer.Overlay

        HoverHandler {
            id: topEdgeHover
            onHoveredChanged: root.updateFullscreenPeek()
        }
    }

    // ---- the bar -----------------------------------------------------------------------------

    function _maskItem(index) {
        const pill = pills[index];
        return pill?.shown ? pill : null;
    }

    PanelWindow {
        screen: root.screen
        // By opacity: `visible` of an item is false as long as its window is closed. The layout too,
        // because there are no pills for a moment while the islands change.
        visible: root.islands.some((island, i) => root.layout.islands[i]?.width > 0 && root.zoneShown(island.zone))
            || root.pills.some(pill => pill?.opacity > 0.01) || volumeAlone.opacity > 0.01
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
        WlrLayershell.namespace: "uling-dots-islands"
        WlrLayershell.layer: root.screenFullscreen ? WlrLayer.Overlay : WlrLayer.Top
        anchors {
            top: true
            left: true
            right: true
        }
        implicitHeight: Math.ceil(root.topGap + root.islandHeight + (root.screenFullscreen ? root.shadowBlur + root.shadowOffsetY : 0))

        // One region for each of the most islands a screen can have (LIMITS.total).
        mask: Region {
            Region { item: root._maskItem(0) }
            Region { item: root._maskItem(1) }
            Region { item: root._maskItem(2) }
            Region { item: root._maskItem(3) }
            Region { item: root._maskItem(4) }
            Region { item: root._maskItem(5) }
            Region { item: root._maskItem(6) }
            Region { item: root._maskItem(7) }
            Region { item: volumeAlone.shown ? volumeAlone : null }
        }

        Repeater {
            model: root.screenFullscreen ? root.pills : []

            RectangularShadow {
                required property var modelData
                visible: modelData?.visible ?? false
                x: modelData?.x ?? 0
                y: modelData?.y ?? 0
                width: modelData?.width ?? 0
                height: modelData?.height ?? 0
                radius: modelData?.radius ?? 0
                opacity: modelData?.opacity ?? 0
                offset: Qt.vector2d(0, root.shadowOffsetY)
                blur: root.shadowBlur
                color: Theme.popupShadowColor
            }
        }

        Repeater {
            model: root.islands
            BarIsland { bar: root }
        }

        // The volume display when the volume itself is not in the bar.
        Island {
            id: volumeAlone
            readonly property bool shown: Audio.osdVisible && root.screenName === Config.resolvedPrimaryScreen
                && Windows.fullscreenScreens.length === 0 && !root._volumePlaced
            x: Math.round(root.screenW - root.sideGap - width)
            y: root.topGap
            padX: Theme.layout.island?.rightPadX ?? 10
            opacity: shown ? 1 : 0
            visible: opacity > 0.01

            Behavior on opacity {
                NumberAnimation {
                    duration: volumeAlone.shown ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
                }
            }

            VolumeOsdSegment {}

            VolumeOsdHit {
                parent: volumeAlone
                anchors.fill: parent
                bar: root
            }
        }
    }

    // Set after each layout instead of read from it: the display takes room in that same layout.
    property bool _volumePlaced: true
    onLayoutChanged: _volumePlaced = !!layout.items.volume
}
