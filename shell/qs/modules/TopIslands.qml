import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import qs.services
import qs.components

// Three floating top islands (left: launcher + active app; centre: clock/date/weather;
// right: status + notifications, with in-place Volume OSD morph).
// Each island is its own layer-shell surface so the space between them stays click-through.
// `compact` = secondary screen: centered clock + battery only.
// Fullscreen hides all islands; hovering the top screen edge for component.fullscreenPeekDwell
// slides down only the center clock and right status islands with popup shadow.
Scope {
    id: root

    required property ShellScreen screen
    property bool compact: false
    property bool weatherHoverOverride: false
    property bool forceCompactStats: false

    readonly property string screenName: root.screen?.name ?? ""
    readonly property real screenW: root.screen?.width ?? 2560
    readonly property real topGap: Theme.layout.island?.topGap ?? 6
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real islandHeight: Theme.layout.island?.height ?? 28
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int peekShadowTopPad: Math.min(shadowBlur, Math.round(topGap))
    readonly property int peekShadowBottomPad: shadowBlur + shadowOffsetY

    readonly property bool screenFullscreen: screenName.length > 0 && Windows.fullscreenScreens.includes(screenName)
    property bool fullscreenPeeking: false
    readonly property bool leftEnabled: Settings.widgetEnabled("leftIsland") && Config.widgetOnScreen("leftIsland", screenName)
    readonly property bool centreEnabled: Settings.widgetEnabled("centreIsland") && Config.widgetOnScreen("centreIsland", screenName)
    readonly property bool rightEnabled: Settings.widgetEnabled("rightIsland") && Config.widgetOnScreen("rightIsland", screenName)
    readonly property bool statsEnabled: Settings.widgetEnabled("statsIsland") && Config.widgetOnScreen("statsIsland", screenName)
    readonly property bool aiEnabled: Settings.widgetEnabled("aiUsageIsland") && Config.widgetOnScreen("aiUsageIsland", screenName)
    readonly property bool leftShown: leftEnabled && !screenFullscreen
    readonly property bool peekableShown: !root.screenFullscreen || root.fullscreenPeeking
    readonly property bool centreShown: centreEnabled && peekableShown
    readonly property real clockCenterX: (screenW - centreWin.width) / 2 + centre.x
        + (clockText.parent?.x ?? 0) + clockText.x + clockText.width / 2
    readonly property bool rightShown: rightEnabled && peekableShown

    readonly property real statsGap: Theme.component.statsPill?.gapFromLeft ?? 8
    readonly property real leftBudgetEnd: centreEnabled ? Math.round((screenW - centre.implicitWidth) / 2) - statsGap
        : Math.round(screenW - sideGap - (rightEnabled ? right.implicitWidth + statsGap : 0))
    // Reserve the launcher first. Budget Stats and AI independently of their visual order.
    readonly property real leftSpan: leftShown ? leftWin.implicitWidth + statsGap : 0
    readonly property real statsAvailW: Math.max(0, leftBudgetEnd - Math.round(sideGap) - leftSpan)
    readonly property real statsFullMinW: Theme.component.statsPill?.fullMinAvailWidth ?? 442
    readonly property real statsCompactMinW: Theme.component.statsPill?.compactMinAvailWidth ?? 150
    readonly property real aiWidth: aiUsageLoader.item?.implicitWidth ?? 0
    readonly property bool layoutForcesCompact: statsAvailW < statsFullMinW + (aiWidth > 0 ? aiWidth + statsGap : 0)
    readonly property bool statsCompact: root.forceCompactStats || root.layoutForcesCompact
    readonly property bool statsFits: statsAvailW >= (statsCompact ? statsCompactMinW : statsFullMinW)
    readonly property bool statsShown: !screenFullscreen && statsEnabled && statsFits
    readonly property real statsSpan: statsShown ? statsWin.implicitWidth + statsGap : 0
    readonly property bool aiUsageShown: aiUsageLoader.item?.islandShown ?? false
    readonly property real aiSpan: aiUsageShown ? aiWidth + statsGap : 0

    readonly property var leftSideOrder: Settings.leftSideOrder.split("-")
    readonly property int leftIndex: leftSideOrder.indexOf("left")
    readonly property int statsIndex: leftSideOrder.indexOf("stats")
    readonly property int aiIndex: leftSideOrder.indexOf("ai")
    readonly property real leftX: Math.round(sideGap + (statsIndex < leftIndex ? statsSpan : 0) + (aiIndex < leftIndex ? aiSpan : 0))
    readonly property real statsLeftX: Math.round(sideGap + (leftIndex < statsIndex ? leftSpan : 0) + (aiIndex < statsIndex ? aiSpan : 0))
    readonly property real aiUsageLeftX: Math.round(sideGap + (leftIndex < aiIndex ? leftSpan : 0) + (statsIndex < aiIndex ? statsSpan : 0))

    property string _menuWindowAddr: ""

    readonly property var trayItems: SystemTray.items.values ?? []
    readonly property int trayCount: trayItems.length
    readonly property bool trayAttention: {
        for (let i = 0; i < trayItems.length; i++) {
            if (trayItems[i] && trayItems[i].status === Status.NeedsAttention)
                return true;
        }
        return false;
    }

    property int volumeWheelAccum: 0

    readonly property string activeAppName: _windowDisplayName(Windows.activeWindow)

    function setWeatherHover(hovered) {
        root.weatherHoverOverride = !!hovered;
    }

    function setCompactStats(compact) {
        root.forceCompactStats = !!compact;
    }

    function _liveWindowByAddr(addr) {
        if (!addr)
            return null;
        for (let i = 0; i < Windows.windows.length; i++) {
            const w = Windows.windows[i];
            if (w && Windows.windowAddress(w.id) === addr)
                return w;
        }
        return null;
    }

    function _windowDisplayName(w) {
        return w ? Windows.appDisplayName(w).toUpperCase() : "DESKTOP";
    }

    function _buildLeftAppMenuItems(w, addr) {
        if (!w || !addr)
            return [];
        const wsItems = [];
        for (let n = 1; n <= 10; n++) {
            const wsNum = n;
            wsItems.push({
                label: `Workspace ${wsNum}`,
                active: w.workspaceId === wsNum,
                action: () => {
                    const live = root._liveWindowByAddr(addr);
                    if (!live)
                        return;
                    const liveAddr = Windows.windowAddress(live.id);
                    if (liveAddr)
                        Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + wsNum + ', window = "address:0x' + liveAddr + '" })');
                }
            });
        }
        return [
            {
                label: w.minimized ? "Restore" : "Minimize",
                icon: w.minimized ? "open_in_full" : "minimize",
                action: () => {
                    const live = root._liveWindowByAddr(addr);
                    if (!live)
                        return;
                    if (live.minimized)
                        Windows.activate(live.id);
                    else
                        Windows.minimize(live.id);
                }
            },
            {
                label: w.maximized ? "Restore" : "Maximize",
                icon: w.maximized ? "close_fullscreen" : "fullscreen",
                action: () => {
                    const live = root._liveWindowByAddr(addr);
                    if (live)
                        Windows.maximize(live.id);
                }
            },
            {
                label: "Move to Workspace",
                icon: "drive_file_move",
                submenu: wsItems
            },
            { type: "separator" },
            {
                label: "Close",
                icon: "close",
                danger: true,
                action: () => {
                    const live = root._liveWindowByAddr(addr);
                    if (live)
                        Windows.close(live.id);
                }
            }
        ];
    }

    function openLeftAppMenu(anchorItem, localX, localY) {
        const w = Windows.activeWindow;
        const addr = w ? Windows.windowAddress(w.id) : "";
        if (!w || !addr || !ShellRegistry.contextMenu)
            return;
        _menuWindowAddr = addr;
        const p = anchorItem.mapToItem(null, localX, localY);
        ShellRegistry.contextMenu.openAt(
            root.screen,
            leftWin.margins.left + p.x,
            p.y,
            _buildLeftAppMenuItems(w, addr),
            _windowDisplayName(w),
            "",
            { owner: "left-island" }
        );
    }

    function openCentreMenu(anchorItem, localX, localY) {
        if (!ShellRegistry.contextMenu)
            return;
        const p = anchorItem.mapToItem(null, localX, localY);
        const winLeft = Math.round((root.screenW - centreWin.width) / 2);
        ShellRegistry.contextMenu.openAt(root.screen, winLeft + p.x, p.y, [
            {
                label: "Open Calendar",
                icon: "calendar_month",
                action: () => ShellRegistry.toggleFromIsland("calendarPopup", root.screen)
            },
            {
                label: "Open Weather",
                icon: "partly_cloudy_day",
                action: () => ShellRegistry.toggleFromIsland("weatherPopup", root.screen)
            }
        ], "DATE & WEATHER", "", { owner: "centre-island" });
    }

    function _buildStatsMenuItems() {
        return [
            {
                label: "Open SysMonitor",
                icon: "monitoring",
                action: () => ShellRegistry.toggleFromIsland("sysMonitorPopup", root.screen)
            },
            {
                label: root.layoutForcesCompact
                    ? "Compact (Screen Width)"
                    : (root.forceCompactStats ? "Full Stats Island" : "Compact Stats Island"),
                icon: "width",
                enabled: !root.layoutForcesCompact,
                action: () => {
                    if (!root.layoutForcesCompact)
                        root.setCompactStats(!root.forceCompactStats);
                }
            }
        ];
    }

    function openStatsMenu(anchorItem, localX, localY) {
        if (!ShellRegistry.contextMenu)
            return;
        const p = anchorItem.mapToItem(null, localX, localY);
        ShellRegistry.contextMenu.openAt(
            root.screen,
            statsWin.margins.left + p.x,
            p.y,
            _buildStatsMenuItems(),
            "TELEMETRY",
            "",
            { owner: "stats-island" }
        );
    }

    Connections {
        target: Windows
        function onWindowsChanged() {
            if (!ShellRegistry.contextMenu?.shown || ShellRegistry.contextMenu.owner !== "left-island")
                return;
            const live = root._liveWindowByAddr(root._menuWindowAddr);
            if (!live) {
                root._menuWindowAddr = "";
                ShellRegistry.contextMenu.close();
                return;
            }
            ShellRegistry.contextMenu.updateItems(
                root._buildLeftAppMenuItems(live, root._menuWindowAddr),
                root._windowDisplayName(live),
                ""
            );
        }
    }

    onLayoutForcesCompactChanged: {
        if (ShellRegistry.contextMenu?.shown && ShellRegistry.contextMenu.owner === "stats-island")
            ShellRegistry.contextMenu.updateItems(_buildStatsMenuItems(), "TELEMETRY", "");
    }
    onForceCompactStatsChanged: {
        if (ShellRegistry.contextMenu?.shown && ShellRegistry.contextMenu.owner === "stats-island")
            ShellRegistry.contextMenu.updateItems(_buildStatsMenuItems(), "TELEMETRY", "");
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

    function handleVolumeWheel(ev) {
        const dy = ev.angleDelta.y;
        const dx = ev.angleDelta.x;
        if (dy === 0 || Math.abs(dx) > Math.abs(dy)) {
            ev.accepted = false;
            return;
        }
        ev.accepted = true;
        if ((volumeWheelAccum > 0 && dy < 0) || (volumeWheelAccum < 0 && dy > 0))
            volumeWheelAccum = 0;
        volumeWheelAccum += dy;
        wheelResetTimer.restart();
        const step = Theme.component.volumeWheelStep ?? 0.05;
        while (Math.abs(volumeWheelAccum) >= 120) {
            const dir = volumeWheelAccum > 0 ? 1 : -1;
            Audio.stepVolume(dir * step);
            volumeWheelAccum -= dir * 120;
        }
    }

    function updateFullscreenPeek() {
        if (!root.screenFullscreen) {
            peekDwellTimer.stop();
            peekHideTimer.stop();
            root.fullscreenPeeking = false;
            return;
        }
        const overPeekSurface = topEdgeHover.hovered || centreHover.hovered || rightHover.hovered;
        if (!root.fullscreenPeeking) {
            peekHideTimer.stop();
            if (topEdgeHover.hovered)
                peekDwellTimer.start();
            else
                peekDwellTimer.stop();
        } else {
            if (overPeekSurface)
                peekHideTimer.stop();
            else
                peekHideTimer.restart();
        }
    }

    onScreenFullscreenChanged: updateFullscreenPeek()

    Timer {
        id: wheelResetTimer
        interval: 400
        repeat: false
        onTriggered: root.volumeWheelAccum = 0
    }

    Timer {
        id: peekDwellTimer
        interval: Theme.component.fullscreenPeekDwell ?? 250
        repeat: false
        onTriggered: {
            if (root.screenFullscreen && topEdgeHover.hovered)
                root.fullscreenPeeking = true;
        }
    }

    Timer {
        id: peekHideTimer
        interval: Theme.component.fullscreenPeekHideDelay ?? 250
        repeat: false
        onTriggered: root.fullscreenPeeking = false
    }

    // Thin top-edge sensor active only while fullscreen on this screen.
    PanelWindow {
        id: topPeekSensor
        screen: root.screen
        visible: root.screenFullscreen && (root.centreEnabled || root.rightEnabled)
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

    component IslandWindow: PanelWindow {
        screen: root.screen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
        WlrLayershell.namespace: "uling-dots-islands"
        WlrLayershell.layer: root.screenFullscreen ? WlrLayer.Overlay : WlrLayer.Top
        anchors.top: true
        margins.top: 0
    }

    // Left island: 3x3 launcher dot-grid + divider + active app label (hidden on compact & fullscreen).
    IslandWindow {
        id: leftWin
        visible: root.leftEnabled && (root.leftShown || left.opacity > 0.01)
        anchors.left: true
        margins.left: root.leftX
        implicitWidth: Math.ceil(left.implicitWidth)
        implicitHeight: Math.ceil(root.topGap + root.islandHeight)

        Region { id: leftEmptyMask }
        Region { id: leftMask; item: left }
        mask: root.leftShown ? leftMask : leftEmptyMask

        Island {
            id: left
            anchors.left: parent.left
            y: root.leftShown ? root.topGap : -(root.islandHeight + 4)
            opacity: root.leftShown ? 1 : 0

            Behavior on y {
                NumberAnimation {
                    duration: root.leftShown
                        ? (Theme.motion.standard ?? 190)
                        : (Theme.motion.exit ?? 110)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve(root.leftShown ? "enter" : "exit")
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: root.leftShown
                        ? (Theme.motion.quick ?? 140)
                        : (Theme.motion.exit ?? 110)
                }
            }

            IslandHit {
                hitHeight: Theme.iconSizes.bar ?? 18
                padX: 0
                overhang: 0
                hoverRadius: Theme.component.launcherBtn?.radius ?? 4
                onClicked: ShellRegistry.toggleFromIsland("launcher", root.screen)

                BarDotIcon {
                    cols: 3
                    rows: 3
                    lit: (x, y) => (x === 1 && y === 1) ? 1 : 2
                }
            }

            VDivider {}

            Text {
                id: activeAppLabel
                Layout.maximumWidth: Theme.component.statsPill?.leftAppMaxWidth ?? 220
                elide: Text.ElideRight
                text: root.activeAppName
                textFormat: Text.PlainText
                color: Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                font.letterSpacing: (Theme.fontSizes.ui.caption ?? 11) * (Theme.tracking.label ?? 0.08)
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering

                MouseArea {
                    anchors.fill: parent
                    anchors.leftMargin: -(Theme.layout.island?.hitOverhang ?? 4)
                    anchors.rightMargin: -(Theme.layout.island?.padX ?? 12)
                    anchors.topMargin: -Math.floor(((Theme.layout.island?.height ?? 28) - (Theme.fontSizes.ui.caption ?? 11)) / 2)
                    anchors.bottomMargin: -Math.floor(((Theme.layout.island?.height ?? 28) - (Theme.fontSizes.ui.caption ?? 11)) / 2)
                    acceptedButtons: Qt.RightButton
                    onClicked: ev => root.openLeftAppMenu(activeAppLabel, ev.x, ev.y)
                }
            }
        }
    }

    TextMetrics {
        id: statsPercent
        text: "100%"
        font.family: Theme.font.mono
        font.pixelSize: Theme.fontSizes.mono.body ?? 12
        font.features: ({ "tnum": 1 })
    }

    TextMetrics {
        id: statsTemperature
        text: "100°"
        font: statsPercent.font
    }

    TextMetrics {
        id: statsSleep
        text: "SLEEP"
        font.family: statsPercent.font.family
        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
        font.features: statsPercent.font.features
    }

    TextMetrics {
        id: statsNetRate
        text: "99.9M"
        font: statsPercent.font
    }

    // CPU (% + temp) | GPU (% + temp) | RAM % | network rates. Compact: CPU % | RAM %.
    IslandWindow {
        id: statsWin
        visible: root.statsEnabled && (root.statsShown || statsIsland.opacity > 0.01)
        anchors.left: true
        margins.left: root.statsLeftX
        implicitWidth: Math.ceil(statsIsland.implicitWidth)
        implicitHeight: Math.ceil(root.topGap + root.islandHeight)

        Region { id: statsEmptyMask }
        Region { id: statsMask; item: statsIsland }
        mask: root.statsShown ? statsMask : statsEmptyMask

        Island {
            id: statsIsland
            anchors.left: parent.left
            y: root.statsShown ? root.topGap : -(root.islandHeight + 4)
            opacity: root.statsShown ? 1 : 0
            padX: Theme.layout.island?.rightPadX ?? 10

            Behavior on y {
                NumberAnimation {
                    duration: root.statsShown
                        ? (Theme.motion.standard ?? 190)
                        : (Theme.motion.exit ?? 110)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve(root.statsShown ? "enter" : "exit")
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: root.statsShown
                        ? (Theme.motion.quick ?? 140)
                        : (Theme.motion.exit ?? 110)
                }
            }

            IslandHit {
                id: statsHit
                forceHover: ShellRegistry.sysMonitorPopup?.shown ?? false
                onClicked: ev => {
                    if (ev.button === Qt.RightButton)
                        root.openStatsMenu(statsHit, ev.x, ev.y);
                    else
                        ShellRegistry.toggleFromIsland("sysMonitorPopup", root.screen);
                }

                Text {
                    text: "CPU"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                StatsValue {
                    reservedWidth: statsPercent.advanceWidth
                    text: `${SysStats.cpuPct}%`
                }

                StatsValue {
                    visible: !root.statsCompact && SysStats.hasCpuTemp
                    reservedWidth: statsTemperature.advanceWidth
                    text: SysStats.cpuTempReady ? `${SysStats.cpuTempC}°` : ""
                    color: Theme.color.textSecondary
                }

                VDivider {
                    visible: !root.statsCompact && SysStats.gpuName.length > 0
                }

                Text {
                    visible: !root.statsCompact && SysStats.gpuName.length > 0
                    text: "GPU"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                StatsValue {
                    visible: !root.statsCompact && SysStats.gpuName.length > 0
                    reservedWidth: Math.max(statsPercent.advanceWidth, statsSleep.advanceWidth)
                    text: SysStats.gpuReady ? `${SysStats.gpuPct}%` : (SysStats.gpuAsleep ? statsSleep.text : "–")
                    color: SysStats.gpuReady ? Theme.color.text : Theme.color.textMuted
                    font: SysStats.gpuAsleep ? statsSleep.font : statsPercent.font
                }

                StatsValue {
                    visible: !root.statsCompact && SysStats.gpuName.length > 0 && !SysStats.gpuTempMissing
                    reservedWidth: statsTemperature.advanceWidth
                    text: SysStats.gpuTempReady ? `${SysStats.gpuTempC}°` : ""
                    color: Theme.color.textSecondary
                }

                VDivider {}

                Text {
                    text: "RAM"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                StatsValue {
                    reservedWidth: statsPercent.advanceWidth
                    text: `${SysStats.ramPct}%`
                }

                VDivider {
                    visible: !root.statsCompact
                }

                Text {
                    visible: !root.statsCompact
                    text: "↓"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                StatsValue {
                    visible: !root.statsCompact
                    reservedWidth: statsNetRate.advanceWidth
                    horizontalAlignment: Text.AlignLeft
                    text: SysStats.pillNetDownLabel
                }

                Text {
                    visible: !root.statsCompact
                    Layout.leftMargin: Theme.component.statsPill?.netPairGap ?? 3
                    text: "↑"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                StatsValue {
                    visible: !root.statsCompact
                    reservedWidth: statsNetRate.advanceWidth
                    horizontalAlignment: Text.AlignLeft
                    text: SysStats.pillNetUpLabel
                }
            }
        }
    }

    Loader {
        id: aiUsageLoader
        active: Theme.ready && root.aiEnabled

        sourceComponent: AiUsageIsland {
            screen: root.screen
            topGap: root.topGap
            leftX: root.aiUsageLeftX
            availableWidth: Math.max(0, root.statsAvailW - root.statsSpan)
            allowed: !root.screenFullscreen && (!root.statsEnabled || root.statsFits)
            screenFullscreen: root.screenFullscreen
        }
    }

    // Centre island: dot-font clock | date | weather (or clock | battery in compact mode).
    IslandWindow {
        id: centreWin
        visible: root.centreEnabled && (root.centreShown || centre.opacity > 0.01)
        implicitWidth: Math.ceil(centre.implicitWidth + (root.screenFullscreen ? root.shadowBlur * 2 : 0))
        implicitHeight: Math.ceil(root.topGap + root.islandHeight + (root.screenFullscreen ? root.peekShadowBottomPad : 0))

        Region { id: centreEmptyMask }
        Region { id: centreMask; item: centre }
        mask: root.centreShown ? centreMask : centreEmptyMask

        RectangularShadow {
            anchors.fill: centre
            visible: root.screenFullscreen && centre.opacity > 0.01
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: centre.radius
            color: Theme.popupShadowColor
            opacity: centre.opacity
        }

        Island {
            id: centre
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.centreShown ? root.topGap : -(root.islandHeight + 4)
            opacity: root.centreShown ? 1 : 0

            Behavior on y {
                NumberAnimation {
                    duration: root.centreShown
                        ? (Theme.motion.standard ?? 190)
                        : (Theme.motion.exit ?? 110)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve(root.centreShown ? "enter" : "exit")
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: root.centreShown
                        ? (Theme.motion.quick ?? 140)
                        : (Theme.motion.exit ?? 110)
                }
            }

            HoverHandler {
                id: centreHover
                onHoveredChanged: root.updateFullscreenPeek()
            }

            SystemClock {
                id: clock
                precision: Settings.showSeconds ? SystemClock.Seconds : SystemClock.Minutes
            }

            Item {
                id: clockText
                readonly property var tokens: Theme.component.clockPopup ?? {}
                readonly property string wallTime: TimeFormat.time(clock.date, Settings.showSeconds)
                readonly property int wallMinute: clock.date.getHours() * 60 + clock.date.getMinutes()
                readonly property string widestWallTime: Settings.use12Hour
                    ? (Settings.showSeconds ? "12:00:00 AM" : "12:00 AM")
                    : (Settings.showSeconds ? "23:59:59" : "23:59")
                readonly property bool showingTimer: Timers.active && !clockMouse.containsMouse
                readonly property string digits: showingTimer ? Timers.countdown : wallTime
                readonly property bool shimmering: root.centreShown && !Theme.reducedMotion
                    && showingTimer && Timers.running && Timers.shimmer
                readonly property int passMs: Timers.phase === "work"
                    ? tokens.shimmerFocusMs ?? 1200 : tokens.shimmerBreakMs ?? 2000
                readonly property real band: tokens.shimmerBand ?? 0.38
                property real shimmerPosition: -band

                implicitWidth: Math.max(wallWidthMetric.advanceWidth, timerWidthMetric.advanceWidth)
                implicitHeight: digitMetric.height
                Layout.topMargin: tokens.islandBaselineOffset ?? 1
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: "Open Clock, " + digits
                Accessible.onPressAction: ShellRegistry.toggleFromIsland("clockPopup", root.screen)
                Keys.onReturnPressed: ShellRegistry.toggleFromIsland("clockPopup", root.screen)
                Keys.onEnterPressed: ShellRegistry.toggleFromIsland("clockPopup", root.screen)
                Keys.onSpacePressed: ShellRegistry.toggleFromIsland("clockPopup", root.screen)

                onWallMinuteChanged: {
                    if (!Timers.active && root.centreShown)
                        clockSweep.restart();
                }

                TextMetrics {
                    id: digitMetric
                    text: "0"
                    font.family: Theme.font.display
                    font.pixelSize: Theme.fontSizes.display.bar ?? 15
                    font.bold: true
                    font.features: ({ "tnum": 1 })
                }

                TextMetrics {
                    id: wallWidthMetric
                    text: clockText.widestWallTime
                    font: digitMetric.font
                }

                TextMetrics {
                    id: timerWidthMetric
                    text: "99:59"
                    font: digitMetric.font
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -(Theme.layout.island?.hitOverhang ?? 4)
                    radius: Theme.radius.control ?? 8
                    color: clockMouse.containsMouse ? Theme.color.hover : "transparent"
                    border.width: clockText.activeFocus ? Theme.hairlineWidth : 0
                    border.color: Theme.color.text
                }

                Row {
                    id: clockFace
                    anchors.centerIn: parent

                    Repeater {
                        model: clockText.digits.length
                        delegate: Text {
                            required property int index
                            text: clockText.digits[index] ?? ""
                            color: clockText.showingTimer && Timers.paused ? Theme.color.textSecondary : Theme.color.text
                            font: digitMetric.font
                            textFormat: Text.PlainText
                            horizontalAlignment: Text.AlignHCenter
                            renderType: Text.NativeRendering
                            Accessible.ignored: true
                            opacity: {
                                if (!clockText.shimmering)
                                    return 1;
                                const base = clockText.tokens.shimmerBaseOpacity ?? 0.9;
                                const distance = Math.abs(clockText.shimmerPosition - (x + width / 2) / clockFace.width);
                                const weight = Math.max(0, 1 - distance / clockText.band);
                                return base + (1 - base) * weight * weight * (3 - 2 * weight);
                            }
                        }
                    }
                }

                MouseArea {
                    id: clockMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ShellRegistry.toggleFromIsland("clockPopup", root.screen)
                }

                NumberAnimation {
                    id: clockSweep
                    target: clockFace
                    property: "opacity"
                    from: 0.45
                    to: 1.0
                    duration: Theme.motion.clockSweep ?? 160
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve("enter")
                }

                SequentialAnimation {
                    running: clockText.shimmering
                    loops: Animation.Infinite

                    NumberAnimation {
                        target: clockText
                        property: "shimmerPosition"
                        from: -clockText.band
                        to: 1 + clockText.band
                        duration: clockText.passMs
                    }

                    PauseAnimation { duration: Math.max(0, (clockText.tokens.shimmerPeriodMs ?? 6000) - clockText.passMs) }
                }
            }

            VDivider {
                visible: !root.compact || Power.ready
            }

            IslandHit {
                id: dateHit
                visible: !root.compact
                forceHover: ShellRegistry.calendarPopup?.shown ?? false
                onClicked: ev => {
                    if (ev.button === Qt.RightButton)
                        root.openCentreMenu(dateHit, ev.x, ev.y);
                    else
                        ShellRegistry.toggleFromIsland("calendarPopup", root.screen);
                }

                Text {
                    text: Qt.formatDate(clock.date, "ddd d MMM").toUpperCase()
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.date ?? 0.06)
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }

            VDivider {
                visible: !root.compact && Weather.hasLocation
            }

            IslandHit {
                id: weatherHit
                visible: !root.compact && Weather.hasLocation
                forceHover: root.weatherHoverOverride || (ShellRegistry.weatherPopup?.shown ?? false)
                onClicked: ev => {
                    if (ev.button === Qt.RightButton)
                        root.openCentreMenu(weatherHit, ev.x, ev.y);
                    else
                        ShellRegistry.toggleFromIsland("weatherPopup", root.screen);
                }

                Text {
                    text: Weather.hasData ? `${Weather.tempC}°` : "--°"
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                Icon {
                    name: Weather.iconName
                    size: Theme.iconSizes.bar ?? 18
                    color: Weather.stale ? Theme.color.textSecondary : Theme.color.text
                }
            }

            BatteryInline {
                visible: root.compact && Power.ready
            }
        }
    }

    // Right island: hardware status (morphs in place to Volume OSD) | tray | notification badge.
    IslandWindow {
        id: rightWin
        visible: root.rightEnabled && (root.rightShown || right.opacity > 0.01)
        anchors.right: true
        margins.right: root.screenFullscreen ? 0 : root.sideGap
        implicitWidth: Math.ceil(right.implicitWidth + (root.screenFullscreen ? (root.shadowBlur + root.sideGap) : 0))
        implicitHeight: Math.ceil(root.topGap + root.islandHeight + (root.screenFullscreen ? root.peekShadowBottomPad : 0))

        Region { id: rightEmptyMask }
        Region { id: rightMask; item: right }
        mask: root.rightShown ? rightMask : rightEmptyMask

        RectangularShadow {
            anchors.fill: right
            visible: root.screenFullscreen && right.opacity > 0.01
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: right.radius
            color: Theme.popupShadowColor
            opacity: right.opacity
        }

        Island {
            id: right
            anchors.right: parent.right
            anchors.rightMargin: root.screenFullscreen ? root.sideGap : 0
            y: root.rightShown ? root.topGap : -(root.islandHeight + 4)
            opacity: root.rightShown ? 1 : 0
            padX: Theme.layout.island?.rightPadX ?? 10
            alignRight: true

            Behavior on y {
                NumberAnimation {
                    duration: root.rightShown
                        ? (Theme.motion.standard ?? 190)
                        : (Theme.motion.exit ?? 110)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.curve(root.rightShown ? "enter" : "exit")
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: root.rightShown
                        ? (Theme.motion.quick ?? 140)
                        : (Theme.motion.exit ?? 110)
                }
            }

            HoverHandler {
                id: rightHover
                onHoveredChanged: root.updateFullscreenPeek()
            }

            Item {
                id: morphBox
                implicitHeight: Theme.layout.island?.hitHeight ?? 20
                implicitWidth: Audio.osdVisible ? osdSeg.implicitWidth : statusRow.implicitWidth

                Behavior on implicitWidth {
                    NumberAnimation {
                        duration: Theme.motion.standard ?? 190
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.curve("enter")
                    }
                }

                RowLayout {
                    id: statusRow
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    spacing: Theme.layout.island?.gap ?? 8
                    opacity: Audio.osdVisible ? 0 : 1
                    visible: opacity > 0.01

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Audio.osdVisible ? (Theme.motion.exit ?? 110) : (Theme.motion.quick ?? 140)
                        }
                    }

                    IslandHit {
                        id: wifiHit
                        readonly property bool on: NetworkService.wifiEnabled || NetworkService.wiredConnected
                        onClicked: ShellRegistry.toggleOnly(ShellRegistry.controlCenter)
                        Icon {
                            name: NetworkService.primaryIcon
                            size: Theme.iconSizes.bar ?? 18
                            color: wifiHit.on ? Theme.color.text : Theme.color.textMuted
                        }
                    }

                    IslandHit {
                        id: btHit
                        readonly property bool available: BluetoothService.available
                        readonly property bool on: BluetoothService.enabled
                        onClicked: ShellRegistry.toggleOnly(ShellRegistry.controlCenter)
                        Icon {
                            name: btHit.on ? "bluetooth" : "bluetooth_disabled"
                            size: Theme.iconSizes.bar ?? 18
                            color: btHit.on ? Theme.color.text : Theme.color.textMuted
                        }
                    }

                    IslandHit {
                        onClicked: ev => {
                            if (ev.button === Qt.RightButton || ev.button === Qt.MiddleButton)
                                Audio.toggleMute();
                            else
                                ShellRegistry.toggleOnly(ShellRegistry.controlCenter);
                        }
                        onWheeled: ev => root.handleVolumeWheel(ev)

                        Icon {
                            name: Audio.muted
                                ? "volume_off"
                                : Audio.volumePercent > 50
                                    ? "volume_up"
                                    : Audio.volumePercent > 0
                                        ? "volume_down"
                                        : "volume_mute"
                            size: Theme.iconSizes.bar ?? 18
                            color: Audio.muted ? Theme.color.textMuted : Theme.color.text
                        }
                    }

                    IslandHit {
                        visible: Power.ready
                        onClicked: ShellRegistry.toggleOnly(ShellRegistry.controlCenter)
                        BatteryInline {}
                    }
                }

                VolumeOsdSegment {
                    id: osdSeg
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    opacity: Audio.osdVisible ? 1 : 0
                    visible: opacity > 0.01

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Audio.osdVisible ? (Theme.motion.quick ?? 140) : (Theme.motion.exit ?? 110)
                        }
                    }
                }

                MouseArea {
                    anchors.fill: osdSeg
                    visible: Audio.osdVisible
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Audio.toggleMute()
                    onWheel: ev => root.handleVolumeWheel(ev)
                }
            }

            VDivider {
                visible: !root.compact || Power.ready
            }

            IslandHit {
                id: trayHit
                visible: root.trayCount > 0
                forceHover: ShellRegistry.trayPopup?.shown ?? false
                onClicked: ShellRegistry.toggleFromIsland("trayPopup", root.screen)

                BarDotIcon {
                    cols: 2
                    rows: 2
                    revision: (root.trayAttention ? 2 : 1) + (trayHit.hovered ? 10 : 0)
                    lit: (x, y) => {
                        if (root.trayAttention)
                            return (x === 1 && y === 0) ? 1 : Theme.color.text;
                        return trayHit.hovered ? Theme.color.text : Theme.color.textSecondary;
                    }
                }
            }

            IslandHit {
                spacing: Theme.layout.island?.notifGap ?? 6
                onClicked: ev => {
                    if (ev.button === Qt.RightButton)
                        Quiet.setEnabled(!Notifications.dnd);
                    else
                        ShellRegistry.toggleOnly(ShellRegistry.notificationCenter);
                }

                Item { // 18 px icon slot, like the other bar icons
                    implicitWidth: Theme.iconSizes.bar ?? 18
                    implicitHeight: implicitWidth
                    LedDot {
                        anchors.centerIn: parent
                        visible: !Notifications.dnd
                        active: Notifications.count > 0
                    }

                    Icon {
                        anchors.centerIn: parent
                        visible: Notifications.dnd
                        name: "do_not_disturb_on"
                        size: Theme.iconSizes.bar ?? 18
                        fill: 1
                        color: Theme.color.accent
                    }
                }

                Text {
                    text: String(Notifications.count)
                    textFormat: Text.PlainText
                    color: Notifications.dnd ? Theme.color.textMuted : Theme.color.text
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }
            }
        }
    }
}
