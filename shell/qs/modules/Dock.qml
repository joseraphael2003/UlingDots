import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.components

// Floating dock: pinned apps + separator + running unpinned apps, LED dots / focus pill,
// hover lift + tooltip, window-overlap / fullscreen dodge + reveal hint, and right-click context menu.
PanelWindow {
    id: root

    readonly property string screenName: root.screen?.name ?? ""
    readonly property real screenW: root.screen?.width ?? 2560
    readonly property real screenH: root.screen?.height ?? 1440
    readonly property real dockHeight: Theme.layout.dock?.height ?? 56
    readonly property real dockBottomGap: (screen?.height ?? 1440) <= 1080
        ? (Theme.layout.dock?.bottomGapLaptop ?? 8)
        : (Theme.layout.dock?.bottomGap ?? 12)
    readonly property real revealHintWidth: Theme.component.dockRevealHint?.[0] ?? 104
    readonly property real revealHintHeight: Theme.component.dockRevealHint?.[1] ?? 3
    readonly property real restW: Math.ceil(plate.implicitWidth)
    readonly property real restH: root.dockHeight
    readonly property real restX: Math.round((screenW - restW) / 2)
    readonly property real restRightX: restX + restW
    readonly property real restY: Math.round(screenH - dockBottomGap - restH)
    readonly property bool screenFullscreen: screenName.length > 0 && Windows.fullscreenScreens.includes(screenName)
    readonly property bool rawOverlaps: screenName.length > 0
        && restW > 0
        && Windows.overlaps(screenName, restX, restY, restW, restH)
    property bool windowOverlaps: false
    property bool mediaPopupOpen: false
    readonly property bool hasLaunching: Object.keys(launchingKeys).length > 0
    readonly property bool forcedShown: menuOpen || previewOpen || hasLaunching || mediaPopupOpen || dragging
    readonly property bool pointerOverDock: dragging || edgeMouse.containsMouse
        || gapMouse.containsMouse
        || plateBgMouse.containsMouse
        || hoveredTile !== null
        || hoverOverrideKey.length > 0
        || dockPreview.cardHovered
    readonly property bool dodgeActive: screenFullscreen || windowOverlaps
    property bool placementAvailable: true
    readonly property bool dockEnabled: placementAvailable && Settings.widgetEnabled("dock")
    readonly property bool dockShown: dockEnabled && !screenFullscreen && (!windowOverlaps || edgeRevealed || forcedShown)
    readonly property bool hintShown: dockEnabled && windowOverlaps && !screenFullscreen && !dockShown

    onDockEnabledChanged: {
        if (!dockEnabled) {
            closeMenu();
            closePreview();
        }
    }

    color: "transparent"
    anchors.bottom: true
    margins.bottom: 0
    exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
    visible: root.dockEnabled && (!root.screenFullscreen || plate.showProgress > 0.01)
    implicitWidth: Math.max(Math.ceil(plate.implicitWidth), Math.ceil(revealHintWidth))
    implicitHeight: Math.ceil(dockHeight + dockBottomGap)
    WlrLayershell.namespace: "uling-dots-dock"
    WlrLayershell.layer: WlrLayer.Top

    property Item hoveredTile: null
    property string hoveredAppKey: ""
    property Item previewTile: null
    property string previewAppKey: ""
    property bool previewOpen: false
    property Item menuTile: null
    property string menuAppKey: ""
    property bool menuOpen: false
    property string hoverOverrideKey: ""
    property var launchingKeys: Object.create(null)
    property bool edgeRevealed: false

    property var runningOrder: []
    property Item dragTile: null
    property var dragKeys: []
    property int dragFrom: -1
    property int dragTo: -1
    property real dragLeft: 0
    property real dragGrabX: 0
    readonly property bool dragging: dragTile !== null
    readonly property var menuGroup: menuTile ? groupKeys(menuTile.pinned) : []
    readonly property int menuIndex: menuGroup.indexOf(menuAppKey)

    Region { id: emptyMask }
    Region { id: plateMask; item: restPlateBox }
    Region { id: revealedMask; item: revealedHitBox }
    Region { id: edgeMask; item: edgeSensor }

    mask: root.screenFullscreen
        ? emptyMask
        : (!root.dodgeActive
            ? plateMask
            : (root.dockShown ? revealedMask : edgeMask))

    readonly property var _desiredKeys: {
        const pinned = PinnedApps.shown;
        const pinnedSet = Object.create(null);
        for (const key of pinned)
            pinnedSet[key] = true;

        const unpinned = [];
        const unpinnedSet = Object.create(null);
        for (const w of Windows.windows) {
            const key = w.appKey;
            if (!key || pinnedSet[key] || unpinnedSet[key])
                continue;
            unpinnedSet[key] = true;
            unpinned.push(key);
        }

        if (runningOrder.length === 0)
            return { pinned: pinned, unpinned: unpinned };

        const ordered = [];
        for (const key of runningOrder) {
            if (unpinnedSet[key]) {
                ordered.push(key);
                delete unpinnedSet[key];
            }
        }
        for (const key of unpinned) {
            if (unpinnedSet[key])
                ordered.push(key);
        }
        return { pinned: pinned, unpinned: ordered };
    }

    ScriptModel {
        id: pinnedModel
        values: root._desiredKeys.pinned
    }

    ScriptModel {
        id: unpinnedModel
        values: root._desiredKeys.unpinned
    }

    function reconcileOpenState() {
        const d = _desiredKeys;
        if (menuOpen && menuAppKey.length > 0 && !d.pinned.includes(menuAppKey) && !d.unpinned.includes(menuAppKey))
            closeMenu();
        if (hoveredAppKey.length > 0 && !d.pinned.includes(hoveredAppKey) && !d.unpinned.includes(hoveredAppKey)) {
            hoveredTile = null;
            hoveredAppKey = "";
        }
        if (previewOpen && previewAppKey.length > 0 && !d.pinned.includes(previewAppKey) && !d.unpinned.includes(previewAppKey))
            closePreview();
        if (dragging) {
            const keys = groupKeys(dragTile.pinned);
            if (keys.length !== dragKeys.length || keys.some((key, i) => key !== dragKeys[i]))
                endReorder(dragTile, false);
        }
    }

    on_DesiredKeysChanged: reconcileOpenState()

    Component.onCompleted: {
        reconcileOpenState();
        windowOverlaps = rawOverlaps;
        ShellRegistry.dock = root;
    }

    Component.onDestruction: {
        if (ShellRegistry.dock === root)
            ShellRegistry.dock = null;
    }

    Connections {
        target: Windows
        function onWindowsChanged() {
            const keys = Object.keys(root.launchingKeys);
            if (!keys.length)
                return;
            let changed = false;
            const next = Object.assign(Object.create(null), root.launchingKeys);
            for (const k of keys) {
                if (Windows.windowsFor(k).length > 0) {
                    delete next[k];
                    changed = true;
                }
            }
            if (changed)
                root.launchingKeys = next;
            if (root.previewOpen && root.previewAppKey.length > 0 && Windows.windowsFor(root.previewAppKey).length === 0)
                root.closePreview();
        }
    }

    Connections {
        target: SnapPreview
        function onActiveChanged() {
            if (SnapPreview.active)
                root.closePreview();
        }
    }

    Timer {
        id: launchClearTimer
        interval: Theme.layout.dock?.launchTimeout ?? 3000
        repeat: false
        onTriggered: root.launchingKeys = Object.create(null)
    }

    Timer {
        id: overlapDebounce
        interval: Theme.component.dockDodgeDebounce ?? 30
        repeat: false
        onTriggered: root.applyOverlap(root.rawOverlaps)
    }

    Timer {
        id: hideGraceTimer
        interval: Theme.component.dockHideDelay ?? 200
        repeat: false
        onTriggered: {
            if (!root.pointerOverDock && !root.forcedShown)
                root.edgeRevealed = false;
        }
    }

    function applyOverlap(overlaps) {
        if (overlaps && !windowOverlaps && pointerOverDock)
            edgeRevealed = true;
        windowOverlaps = overlaps;
        if (!overlaps) {
            hideGraceTimer.stop();
            edgeRevealed = false;
        }
    }

    function updateRevealHover() {
        if (!root.windowOverlaps || root.screenFullscreen) {
            hideGraceTimer.stop();
            root.edgeRevealed = false;
            return;
        }
        if (edgeMouse.containsMouse) {
            hideGraceTimer.stop();
            root.edgeRevealed = true;
        } else if (root.pointerOverDock || root.forcedShown) {
            hideGraceTimer.stop();
        } else if (root.edgeRevealed) {
            hideGraceTimer.restart();
        }
    }

    onRawOverlapsChanged: {
        if (rawOverlaps === windowOverlaps)
            overlapDebounce.stop();
        else
            overlapDebounce.restart();
    }

    Timer {
        id: previewShowTimer
        interval: Theme.component.dockPreview?.showDelayMs ?? 300
        repeat: false
        onTriggered: {
            if (root.dragging || root.menuOpen || root.screenFullscreen || SnapPreview.active || !root.dockShown)
                return;
            if (root.hoveredTile && root.hoveredTile.winCount > 0) {
                root.previewTile = root.hoveredTile;
                root.previewAppKey = root.hoveredTile.appKey;
                root.previewOpen = true;
            }
        }
    }

    Timer {
        id: previewHideTimer
        interval: Theme.component.dockPreview?.hideDelayMs ?? 220
        repeat: false
        onTriggered: {
            if (!dockPreview.cardHovered && !(root.hoveredTile && root.hoveredTile.winCount > 0))
                root.closePreview();
        }
    }

    function closePreview() {
        previewShowTimer.stop();
        previewHideTimer.stop();
        previewOpen = false;
        previewAppKey = "";
        previewTile = null;
    }

    function _syncPreviewHover() {
        if (dragging || menuOpen || screenFullscreen || SnapPreview.active || !dockShown) {
            closePreview();
            return;
        }
        if (hoveredTile && hoveredTile.winCount > 0) {
            previewHideTimer.stop();
            if (previewOpen) {
                previewTile = hoveredTile;
                previewAppKey = hoveredTile.appKey;
            } else {
                previewShowTimer.restart();
            }
        } else if (hoveredTile && hoveredTile.winCount === 0) {
            closePreview();
        } else {
            previewShowTimer.stop();
            if (previewOpen && !dockPreview.cardHovered)
                previewHideTimer.restart();
        }
    }

    onHoveredTileChanged: _syncPreviewHover()
    onDraggingChanged: _syncPreviewHover()

    onScreenFullscreenChanged: {
        if (screenFullscreen) {
            hideGraceTimer.stop();
            edgeRevealed = false;
            hoveredTile = null;
            hoveredAppKey = "";
            closePreview();
            closeMenu();
            endReorder(dragTile, false);
        }
    }

    onPointerOverDockChanged: updateRevealHover()
    onForcedShownChanged: updateRevealHover()

    function launchTile(tile) {
        if (!tile?.entry)
            return;
        if (tile.winCount === 0) {
            const next = Object.assign(Object.create(null), launchingKeys);
            next[tile.appKey] = true;
            launchingKeys = next;
            launchClearTimer.restart();
        }
        Apps.launch(tile.entry);
    }

    function closeMenu() {
        menuOpen = false;
        menuAppKey = "";
        menuTile = null;
    }

    function groupKeys(pinned) {
        return pinned ? _desiredKeys.pinned : _desiredKeys.unpinned;
    }

    function moveTile(tile, toIndex) {
        const keys = groupKeys(tile.pinned);
        const from = keys.indexOf(tile.appKey);
        if (from < 0 || toIndex < 0 || toIndex >= keys.length || toIndex === from)
            return;
        if (tile.pinned) {
            PinnedApps.move(tile.appKey, toIndex);
        } else {
            const next = keys.slice();
            next.splice(from, 1);
            next.splice(toIndex, 0, tile.appKey);
            runningOrder = next;
        }
    }

    function beginReorder(tile, sceneX, grabX) {
        if (dragging || screenFullscreen)
            return;
        const keys = groupKeys(tile.pinned);
        const from = keys.indexOf(tile.appKey);
        if (from < 0)
            return;
        dragKeys = keys;
        dragFrom = from;
        dragTo = from;
        dragLeft = tile.x;
        dragGrabX = grabX;
        dragTile = tile;
        closeMenu();
        hoverOverrideKey = "";
        updateReorder(tile, sceneX);
    }

    function updateReorder(tile, sceneX) {
        if (dragTile !== tile)
            return;
        const first = tile.pinned ? 0 : row.runningStart;
        const last = first + (dragKeys.length - 1) * row.pitch;
        const pointerX = row.mapFromItem(null, sceneX, 0).x;
        dragLeft = Math.max(first, Math.min(last, pointerX - dragGrabX));
        dragTo = Math.round((dragLeft - first) / row.pitch);
    }

    function endReorder(tile, dropped) {
        if (!tile || dragTile !== tile)
            return;
        const target = dragTo;
        dragTile = null;
        dragKeys = [];
        if (dropped)
            moveTile(tile, target);
    }

    function tileOffset(tile) {
        if (!dragging || tile.pinned !== dragTile.pinned)
            return 0;
        if (tile === dragTile)
            return dragLeft - tile.x;
        if (dragFrom < tile.index && tile.index <= dragTo)
            return -row.pitch;
        if (dragTo <= tile.index && tile.index < dragFrom)
            return row.pitch;
        return 0;
    }

    function findTileByKey(key) {
        const canonical = Windows.canonicalAppKey(key);
        const lower = (key || "").toLowerCase();
        for (let i = 0; i < pinnedRep.count; i++) {
            const item = pinnedRep.itemAt(i);
            if (item && (item.appKey === canonical || item.appKey === lower))
                return item;
        }
        for (let i = 0; i < unpinnedRep.count; i++) {
            const item = unpinnedRep.itemAt(i);
            if (item && (item.appKey === canonical || item.appKey === lower))
                return item;
        }
        return null;
    }

    function toggleMenuForTile(tile, appKey) {
        if (screenFullscreen || !tile || !appKey)
            return;
        closePreview();
        if (menuOpen && menuAppKey === appKey) {
            closeMenu();
            return;
        }
        ShellRegistry.closeOthers(root);
        if (windowOverlaps)
            edgeRevealed = true;
        menuTile = tile;
        menuAppKey = appKey;
        menuOpen = true;
        hoverOverrideKey = "";
        hoveredTile = null;
        hoveredAppKey = "";
    }

    function openMenu(appKey) {
        if (!dockEnabled)
            return;
        if (screenFullscreen || dragging)
            return;
        closePreview();
        const tile = findTileByKey(appKey);
        if (!tile)
            return;
        ShellRegistry.closeOthers(root);
        if (windowOverlaps)
            edgeRevealed = true;
        menuTile = tile;
        menuAppKey = tile.appKey;
        menuOpen = true;
        hoverOverrideKey = "";
        hoveredTile = null;
        hoveredAppKey = "";
    }

    function hoverApp(appKey) {
        if (!dockEnabled)
            return;
        if (dragging)
            return;
        const lower = appKey ? Windows.canonicalAppKey(appKey) : "";
        hoverOverrideKey = lower;
        if (!lower) {
            hoveredTile = null;
            hoveredAppKey = "";
            return;
        }
        const tile = findTileByKey(lower);
        if (tile) {
            hoveredTile = tile;
            hoveredAppKey = tile.appKey;
        }
    }

    Item {
        id: restPlateBox
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: plate.width
        height: root.dockHeight
    }

    Item {
        id: revealedHitBox
        x: plate.x
        y: 0
        width: plate.width
        height: root.height

        MouseArea {
            id: gapMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
        }
    }

    Item {
        id: edgeSensor
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(plate.width, root.revealHintWidth)
        height: Theme.component.dockEdgeSensorHeight ?? 6

        MouseArea {
            id: edgeMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
        }
    }

    Rectangle {
        id: revealHint
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.component.dockRevealHintBottom ?? 3
        width: root.revealHintWidth
        height: root.revealHintHeight
        radius: Theme.radius.pill ?? 999
        color: Theme.c(Theme.component.dockRevealHintColor ?? "rgba(255,255,255,0.24)")
        opacity: root.hintShown ? 1 : 0
        visible: opacity > 0.01

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.motion.quick ?? 140
            }
        }
    }

    Rectangle {
        id: plate
        property real showProgress: root.dockShown ? 1 : 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        opacity: showProgress
        implicitWidth: row.implicitWidth + (Theme.layout.dock?.pad ?? 7) * 2
        implicitHeight: root.dockHeight
        height: root.dockHeight
        radius: Theme.radius.outer ?? 20
        color: Theme.color.surfaceShell
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairline

        transform: Translate {
            y: Math.round((1 - plate.showProgress) * (root.height + 4))
        }

        Behavior on showProgress {
            NumberAnimation {
                duration: root.dockShown
                    ? (Theme.motion.standard ?? 190)
                    : (Theme.motion.dockExit ?? 160)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.curve(root.dockShown ? "enter" : "exit")
            }
        }

        MouseArea {
            id: plateBgMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
        }

        Item {
            id: row
            readonly property real tileSize: Theme.layout.dock?.plate ?? 42
            readonly property real gap: Theme.layout.dock?.gap ?? 6
            readonly property real pitch: tileSize + gap
            readonly property real pinnedWidth: Math.max(0, root._desiredKeys.pinned.length * pitch - gap)
            readonly property real runningStart: separator.x + separator.width + gap

            anchors {
                top: parent.top
                topMargin: (Theme.layout.dock?.padY ?? 6) + Theme.hairlineWidth
                bottom: parent.bottom
                horizontalCenter: parent.horizontalCenter
            }
            implicitWidth: root._desiredKeys.unpinned.length > 0
                ? runningStart + root._desiredKeys.unpinned.length * pitch - gap
                : pinnedWidth

            Repeater {
                id: pinnedRep
                model: pinnedModel
                DockAppTile {
                    dock: root
                    slotPitch: row.pitch
                    pinned: true
                }
            }

            // 3-dot vertical separator between pinned and unpinned apps.
            Item {
                id: separator
                visible: root._desiredKeys.unpinned.length > 0
                x: root._desiredKeys.pinned.length > 0 ? row.pinnedWidth + row.gap : 0
                width: (Theme.dots.specs?.bar?.size ?? 2) + (Theme.layout.dock?.sepPadX ?? 2) * 2
                height: row.tileSize

                DotGrid {
                    anchors.centerIn: parent
                    cols: 1
                    rows: 3
                    pitch: Theme.dots.specs?.bar?.pitch ?? 4
                    dotSize: Theme.dots.specs?.bar?.size ?? 2
                    round: false
                    lit: (x, y) => Theme.color.hairlineFocus
                }
            }

            Repeater {
                id: unpinnedRep
                model: unpinnedModel
                DockAppTile {
                    dock: root
                    slotPitch: row.pitch
                    groupStart: row.runningStart
                }
            }
        }
    }

    DockTooltip {
        dockWindow: root
        targetItem: root.hoveredTile
        appName: root.hoveredTile?.appName ?? ""
        windowCount: root.hoveredTile?.winCount ?? 0
        shown: root.dockShown && !root.dragging && !root.menuOpen && !root.previewOpen && root.hoveredTile !== null && root.hoveredTile.winCount === 0
    }

    DockWindowPreview {
        id: dockPreview
        dockWindow: root
        targetItem: root.previewTile
        appKey: root.previewAppKey
        shown: root.previewOpen && !root.dragging && !root.menuOpen && !root.screenFullscreen && !SnapPreview.active && root.dockShown
        onCardHoveredChanged: root._syncPreviewHover()
        onActivateWindow: winId => {
            root.closePreview();
            Windows.activate(winId);
        }
        onCloseWindow: winId => Windows.close(winId)
    }

    DockContextMenu {
        dockWindow: root
        targetItem: root.menuTile
        appKey: root.menuAppKey
        appPinned: root.menuTile?.pinned ?? false
        canMoveLeft: root.menuIndex > 0
        canMoveRight: root.menuIndex >= 0 && root.menuIndex < root.menuGroup.length - 1
        shown: root.menuOpen && root.menuTile !== null && root.menuAppKey.length > 0 && !root.screenFullscreen
        onDismissed: root.closeMenu()
        onActivateWindow: winId => Windows.activate(winId)
        onMinimizeWindow: winId => Windows.minimize(winId)
        onMaximizeWindow: winId => Windows.maximize(winId)
        onCloseWindow: winId => Windows.close(winId)
        onLaunchNewWindow: {
            if (root.menuTile)
                root.launchTile(root.menuTile);
        }
        onTogglePin: {
            if (root.menuAppKey.length > 0)
                PinnedApps.togglePin(root.menuAppKey);
        }
        onMoveRequested: direction => {
            if (root.menuTile)
                root.moveTile(root.menuTile, root.menuIndex + direction);
        }
        onQuitApp: {
            const wins = root.menuAppKey.length > 0 ? Windows.windowsFor(root.menuAppKey) : [];
            for (const w of wins)
                Windows.close(w.id);
        }
    }
}
