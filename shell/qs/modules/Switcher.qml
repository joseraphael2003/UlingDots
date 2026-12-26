import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components

// Centered Alt+Tab MRU window switcher grid with 120 ms quick-tap suppression,
// full-screen modal scrim backdrop, staggered one-at-a-time ScreencopyView thumbnails
// (icons drawn first, zero capture sessions while hidden or for off-screen rows),
// and in-place window closing.
PanelWindow {
    id: root

    property bool active: false
    property bool shown: false
    property var itemIds: []
    property var _windowById: ({})
    property int selectedIndex: 0
    property var targetScreen: null
    property string _pendingActivateId: ""

    // Staggered capture queue state, keyed by window id.
    property bool _firstFrameDrawn: false
    property int _drawnFrameCount: 0
    property string _activeCaptureId: ""
    property var _captureQueue: []
    property var _capturedIds: ({})
    property var _timedOutIds: ({})

    // Closing windows state: id -> expiry epoch ms.
    property var _closingIds: ({})

    // Frozen grid dimensions while shown so closing a window does not shrink the card.
    property bool _gridFrozen: false
    property int _frozenCols: 1
    property int _frozenRows: 1

    readonly property real panelPad: Theme.component.switcher?.pad ?? 16
    readonly property real panelGap: Theme.component.switcher?.gap ?? 12
    readonly property real tileWidth: Theme.component.switcher?.tileWidth ?? 212
    readonly property real tileHeight: Theme.component.switcher?.tileHeight ?? 164
    readonly property real tileGap: Theme.component.switcher?.tileGap ?? 8
    readonly property int maxCols: Theme.component.switcher?.maxCols ?? 6
    readonly property int maxRows: Theme.component.switcher?.maxRows ?? 4
    readonly property real minCardWidth: Theme.component.switcher?.minCardWidth ?? 440
    readonly property real screenMarginX: Theme.component.switcher?.screenMarginX ?? 96
    readonly property real screenMarginY: Theme.component.switcher?.screenMarginY ?? 64
    readonly property int showDelayMs: Theme.component.switcher?.showDelayMs ?? 120
    readonly property int closingMs: Theme.component.switcher?.closingMs ?? 600
    readonly property int captureWaitMs: Theme.component.switcher?.captureWaitMs ?? 150
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property real scrollWidth: Theme.component.clockPopup?.scrollWidth ?? 4
    readonly property real scrollBarOpacity: Theme.component.clockPopup?.scrollBarOpacity ?? 0.55

    readonly property real cellWidth: tileWidth + tileGap
    readonly property real cellHeight: tileHeight + tileGap
    readonly property int capCols: {
        const sw = screen?.width ?? 1920;
        const availW = Math.max(tileWidth, sw - screenMarginX - panelPad * 2);
        const fitCols = Math.max(1, Math.floor((availW + tileGap) / cellWidth));
        return Math.max(1, Math.min(maxCols, fitCols));
    }
    readonly property real estimatedChromeHeight: panelPad * 2
        + panelGap * 3
        + Math.max(12, Math.ceil(Theme.fontSizes.mono.caption ?? 10))
        + Theme.hairlineWidth
        + Math.max(20, Math.ceil((Theme.fontSizes.ui.menu ?? 12) * 1.2))
    readonly property int fitRows: {
        const sh = screen?.height ?? 1080;
        const availH = Math.max(tileHeight, sh - screenMarginY - estimatedChromeHeight);
        return Math.max(1, Math.floor((availH + tileGap) / cellHeight));
    }
    readonly property int maxVisibleRows: Math.max(1, Math.min(maxRows, fitRows))
    readonly property int _autoGridRows: Math.max(1, Math.ceil(Math.max(1, itemIds.length) / capCols))
    readonly property int _autoGridCols: {
        const n = Math.max(1, itemIds.length);
        if (_autoGridRows === 1)
            return n;
        if (_autoGridRows > maxVisibleRows)
            return capCols;
        return Math.min(capCols, Math.ceil(n / _autoGridRows));
    }
    readonly property int gridRows: _gridFrozen ? _frozenRows : _autoGridRows
    readonly property int gridCols: _gridFrozen ? _frozenCols : _autoGridCols
    readonly property int visibleRows: Math.max(1, Math.min(gridRows, maxVisibleRows))
    readonly property bool scrollable: gridRows > visibleRows

    readonly property string selectedId: (selectedIndex >= 0 && selectedIndex < itemIds.length)
        ? itemIds[selectedIndex]
        : ""
    readonly property var selectedWindow: selectedId ? (_windowById[selectedId] ?? null) : null

    function windowById(id) {
        return id ? (_windowById[id] ?? null) : null;
    }

    function isClosing(id) {
        return !!(id && _closingIds[id]);
    }

    function _rebuildWindowMap() {
        const map = Object.create(null);
        const list = Windows.windows;
        for (let i = 0; i < list.length; i++) {
            const w = list[i];
            if (w && w.id)
                map[w.id] = w;
        }
        _windowById = map;
        return map;
    }

    function _resetSessionState() {
        captureTimeoutTimer.stop();
        closingTimer.stop();
        _firstFrameDrawn = false;
        _drawnFrameCount = 0;
        _activeCaptureId = "";
        _captureQueue = [];
        _capturedIds = Object.create(null);
        _timedOutIds = Object.create(null);
        _closingIds = Object.create(null);
        _gridFrozen = false;
    }

    function _isCapturable(id) {
        if (!id)
            return false;
        if (_capturedIds[id] || _timedOutIds[id])
            return false;
        const w = _windowById[id];
        if (!w || w.minimized)
            return false;
        return !!Windows.toplevelById(id);
    }

    function enqueueCapture(id, front) {
        if (!shown || !id)
            return;
        if (!_isCapturable(id))
            return;
        if (id === _activeCaptureId)
            return;
        const idx = _captureQueue.indexOf(id);
        if (idx >= 0) {
            if (front && idx > 0) {
                const nextQ = _captureQueue.slice();
                nextQ.splice(idx, 1);
                nextQ.unshift(id);
                _captureQueue = nextQ;
            }
            return;
        }
        const nextQ = _captureQueue.slice();
        if (front)
            nextQ.unshift(id);
        else
            nextQ.push(id);
        _captureQueue = nextQ;
        if (_firstFrameDrawn && !_activeCaptureId)
            _advanceCapture();
    }

    function _advanceCapture() {
        captureTimeoutTimer.stop();
        if (!shown || !_firstFrameDrawn) {
            _activeCaptureId = "";
            return;
        }
        const nextQ = _captureQueue.slice();
        let nextId = "";
        while (nextQ.length > 0) {
            const candidate = nextQ.shift();
            if (itemIds.indexOf(candidate) >= 0 && _isCapturable(candidate)) {
                nextId = candidate;
                break;
            }
        }
        _captureQueue = nextQ;
        _activeCaptureId = nextId;
        if (nextId)
            captureTimeoutTimer.restart();
    }

    // A tile scrolled out of view loses its thumbnail, so it has to queue again when it returns.
    function releaseCapture(id) {
        if (!shown)
            return;
        if (_capturedIds[id]) {
            const nextCaptured = Object.assign(Object.create(null), _capturedIds);
            delete nextCaptured[id];
            _capturedIds = nextCaptured;
        }
        if (_captureQueue.indexOf(id) >= 0)
            _captureQueue = _captureQueue.filter(queued => queued !== id);
        if (id === _activeCaptureId)
            _advanceCapture();
    }

    function _onCaptureReady(id) {
        if (!id || _capturedIds[id])
            return;
        const nextCaptured = Object.assign(Object.create(null), _capturedIds);
        nextCaptured[id] = true;
        _capturedIds = nextCaptured;
        if (id === _activeCaptureId) {
            captureTimeoutTimer.stop();
            _activeCaptureId = "";
            Qt.callLater(() => root._advanceCapture());
        }
    }

    function _scheduleClosingTimer() {
        closingTimer.stop();
        const keys = Object.keys(_closingIds);
        if (keys.length === 0)
            return;
        const now = Date.now();
        let minExpiry = Infinity;
        for (let i = 0; i < keys.length; i++) {
            const exp = _closingIds[keys[i]];
            if (exp < minExpiry)
                minExpiry = exp;
        }
        closingTimer.interval = Math.max(1, Math.round(minExpiry - now));
        closingTimer.restart();
    }

    function _pruneExpiredClosing() {
        const now = Date.now();
        const keys = Object.keys(_closingIds);
        let changed = false;
        const nextClosing = Object.create(null);
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            if (_closingIds[k] > now)
                nextClosing[k] = _closingIds[k];
            else
                changed = true;
        }
        if (changed)
            _closingIds = nextClosing;
        _scheduleClosingTimer();
    }

    function closeItem(id) {
        if (!active || !id)
            return;
        if (itemIds.indexOf(id) < 0)
            return;
        const nextClosing = Object.assign(Object.create(null), _closingIds);
        nextClosing[id] = Date.now() + closingMs;
        _closingIds = nextClosing;
        _scheduleClosingTimer();
        Windows.close(id);
    }

    function _resolveFocusedScreen() {
        const screens = Quickshell.screens;
        const focusName = Windows.focusedMonitorName;
        if (focusName) {
            for (const s of screens) {
                if (s && s.name === focusName)
                    return s;
            }
        }
        const primaryName = Config.resolvedPrimaryScreen;
        for (const s of screens) {
            if (s && s.name === primaryName)
                return s;
        }
        return screens.length > 0 ? screens[0] : null;
    }

    function _step(delta) {
        if (!active) {
            const list = Windows.mruWindows;
            if (!list || list.length === 0)
                return;
            ShellRegistry.closeOthers(root);
            targetScreen = _resolveFocusedScreen();
            _resetSessionState();
            const map = Object.create(null);
            const ids = [];
            for (let i = 0; i < list.length; i++) {
                const w = list[i];
                if (w && w.id) {
                    map[w.id] = w;
                    ids.push(w.id);
                }
            }
            if (ids.length === 0)
                return;
            _windowById = map;
            itemIds = ids;
            selectedIndex = ids.length === 1 ? 0 : (delta > 0 ? 1 : ids.length - 1);
            active = true;
            shown = false;
            revealTimer.restart();
            return;
        }
        if (itemIds.length === 0) {
            cancel();
            return;
        }
        selectedIndex = (selectedIndex + delta + itemIds.length) % itemIds.length;
        if (!shown) {
            revealTimer.stop();
            shown = true;
        } else if (_firstFrameDrawn) {
            enqueueCapture(selectedId, true);
        }
    }

    function _moveRow(dir) {
        if (!active)
            return;
        const n = itemIds.length;
        if (n === 0) {
            cancel();
            return;
        }
        if (!shown) {
            revealTimer.stop();
            shown = true;
        }
        if (gridRows <= 1)
            return;
        const cols = gridCols;
        const row = Math.floor(selectedIndex / cols);
        const col = selectedIndex % cols;
        const lastRow = Math.floor((n - 1) / cols);
        let nextRow = row + dir;
        if (nextRow > lastRow)
            nextRow = 0;
        else if (nextRow < 0)
            nextRow = lastRow;
        const candidate = nextRow * cols + col;
        selectedIndex = candidate >= n ? n - 1 : candidate;
        if (_firstFrameDrawn)
            enqueueCapture(selectedId, true);
    }

    function next() {
        _step(1);
    }

    function prev() {
        _step(-1);
    }

    function open() {
        next();
    }

    function toggle() {
        if (active)
            cancel();
        else
            next();
    }

    function commit() {
        if (!active)
            return;
        const wasShown = shown;
        const targetId = selectedId;
        const shouldActivate = !!(targetId && !isClosing(targetId));
        revealTimer.stop();
        shown = false;
        active = false;
        _resetSessionState();
        itemIds = [];
        _windowById = Object.create(null);
        if (shouldActivate) {
            if (wasShown) {
                // Wait past WlrKeyboardFocus.Exclusive / HyprlandFocusGrab teardown before focusing.
                _pendingActivateId = targetId;
                commitActivateTimer.restart();
            } else {
                Windows.activate(targetId);
            }
        }
    }

    function cancel() {
        revealTimer.stop();
        shown = false;
        active = false;
        _resetSessionState();
        itemIds = [];
        _windowById = Object.create(null);
    }

    function close() {
        cancel();
    }

    function activateItem(index) {
        if (index < 0 || index >= itemIds.length)
            return;
        if (isClosing(itemIds[index]))
            return;
        selectedIndex = index;
        commit();
    }

    onShownChanged: {
        if (shown) {
            _frozenCols = _autoGridCols;
            _frozenRows = _autoGridRows;
            _gridFrozen = true;
            _firstFrameDrawn = false;
            _drawnFrameCount = 0;
            Qt.callLater(() => keyScope.forceActiveFocus());
        } else {
            captureTimeoutTimer.stop();
            _firstFrameDrawn = false;
            _drawnFrameCount = 0;
            _activeCaptureId = "";
            _gridFrozen = false;
        }
    }

    Component.onCompleted: ShellRegistry.switcher = root
    Component.onDestruction: {
        if (ShellRegistry.switcher === root)
            ShellRegistry.switcher = null;
    }

    // Wait until the first frame (tile, icon, badge, title) has been drawn before starting captures.
    FrameAnimation {
        running: root.shown && !root._firstFrameDrawn
        onTriggered: {
            if (!root.shown || root._firstFrameDrawn)
                return;
            root._drawnFrameCount++;
            if (root._drawnFrameCount < 2)
                return;
            root._firstFrameDrawn = true;
            // Prioritize the currently selected tile at the front of the queue.
            if (root.selectedId)
                root.enqueueCapture(root.selectedId, true);
            root._advanceCapture();
        }
    }

    Timer {
        id: revealTimer
        interval: root.showDelayMs
        repeat: false
        onTriggered: {
            if (root.active && root.itemIds.length > 0)
                root.shown = true;
        }
    }

    Timer {
        id: captureTimeoutTimer
        interval: root.captureWaitMs
        repeat: false
        onTriggered: {
            const id = root._activeCaptureId;
            if (!id)
                return;
            if (!root._capturedIds[id]) {
                const nextTimedOut = Object.assign(Object.create(null), root._timedOutIds);
                nextTimedOut[id] = true;
                root._timedOutIds = nextTimedOut;
            }
            root._activeCaptureId = "";
            root._advanceCapture();
        }
    }

    Timer {
        id: closingTimer
        interval: root.closingMs
        repeat: false
        onTriggered: root._pruneExpiredClosing()
    }

    Timer {
        id: commitActivateTimer
        interval: 40
        repeat: false
        onTriggered: {
            const id = root._pendingActivateId;
            root._pendingActivateId = "";
            if (id)
                Windows.activate(id);
        }
    }

    // Prune closed windows cleanly if one disappears while switching (without re-sorting MRU
    // or rebuilding surviving tiles).
    Connections {
        target: Windows
        enabled: root.active
        function onWindowsChanged() {
            const liveById = root._rebuildWindowMap();
            const currentId = root.selectedId;
            const nextIds = [];
            for (let i = 0; i < root.itemIds.length; i++) {
                const id = root.itemIds[i];
                if (liveById[id])
                    nextIds.push(id);
            }
            if (nextIds.length === 0) {
                root.cancel();
                return;
            }
            // Drop dead ids from closing map.
            const closingKeys = Object.keys(root._closingIds);
            if (closingKeys.length > 0) {
                let closingChanged = false;
                const nextClosing = Object.create(null);
                for (let i = 0; i < closingKeys.length; i++) {
                    const k = closingKeys[i];
                    if (liveById[k])
                        nextClosing[k] = root._closingIds[k];
                    else
                        closingChanged = true;
                }
                if (closingChanged) {
                    root._closingIds = nextClosing;
                    root._scheduleClosingTimer();
                }
            }
            if (root._activeCaptureId && !liveById[root._activeCaptureId]) {
                root._activeCaptureId = "";
                Qt.callLater(() => root._advanceCapture());
            }
            if (nextIds.length !== root.itemIds.length) {
                root.itemIds = nextIds;
                const keptIdx = currentId ? nextIds.indexOf(currentId) : -1;
                root.selectedIndex = keptIdx >= 0
                    ? keptIdx
                    : Math.max(0, Math.min(root.selectedIndex, nextIds.length - 1));
            }
        }
    }

    screen: root.targetScreen ?? (Quickshell.screens.length > 0 ? Quickshell.screens[0] : null)
    visible: root.shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: {
            if (root.shown)
                root.cancel();
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible

        // Tab / Shift+Tab come from the Hyprland Alt+Tab binds (handling them here too would
        // step twice per press); Alt release is detected in hypr/binds.lua.
        Keys.onPressed: ev => {
            if (ev.key === Qt.Key_Escape) {
                ev.accepted = true;
                root.cancel();
            } else if (ev.key === Qt.Key_Right) {
                ev.accepted = true;
                root.next();
            } else if (ev.key === Qt.Key_Left) {
                ev.accepted = true;
                root.prev();
            } else if (ev.key === Qt.Key_Down) {
                ev.accepted = true;
                root._moveRow(1);
            } else if (ev.key === Qt.Key_Up) {
                ev.accepted = true;
                root._moveRow(-1);
            } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                ev.accepted = true;
                root.commit();
            } else if (ev.key === Qt.Key_W || ev.key === Qt.Key_Delete) {
                ev.accepted = true;
                if (!ev.isAutoRepeat && root.selectedId)
                    root.closeItem(root.selectedId);
            }
        }

        Loader {
            id: contentLoader
            anchors.fill: parent
            active: root.shown
            sourceComponent: switcherContent
        }
    }

    Component {
        id: switcherContent

        // Dimmed desktop scrim; clicking outside the card cancels switching.
        Rectangle {
            id: contentRoot
            anchors.fill: parent
            color: Theme.c(Theme.elevation.modalScrim?.color ?? "rgba(0,0,0,0.36)")

            readonly property real gridWidth: root.gridCols * root.cellWidth - root.tileGap
            readonly property real gridHeight: root.visibleRows * root.cellHeight - root.tileGap
            readonly property real cardWidth: Math.max(root.minCardWidth, gridWidth + root.panelPad * 2)
            readonly property real cardHeight: mainCol.implicitHeight + root.panelPad * 2

            Component.onCompleted: {
                tileGrid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
            }

            Connections {
                target: root
                function onSelectedIndexChanged() {
                    tileGrid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: root.cancel()
            }

            RectangularShadow {
                anchors.fill: card
                offset: Qt.vector2d(0, root.shadowOffsetY)
                blur: root.shadowBlur
                radius: card.radius
                color: Theme.popupShadowColor
            }

            Rectangle {
                id: card
                anchors.centerIn: parent
                width: contentRoot.cardWidth
                height: contentRoot.cardHeight
                radius: Theme.radius.outer ?? 20
                color: Theme.color.surface
                border.width: Theme.hairlineWidth
                border.color: Theme.color.hairline

                // Prevent backdrop cancel clicks from triggering inside card.
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                ColumnLayout {
                    id: mainCol
                    anchors {
                        fill: parent
                        margins: root.panelPad
                    }
                    spacing: root.panelGap

                    // Header: active LED + WINDOWS · SELECTED APP on left; index / count on right
                    RowLayout {
                        id: headerRow
                        Layout.fillWidth: true
                        Layout.leftMargin: 2
                        Layout.rightMargin: 2
                        spacing: 8

                        LedDot {
                            active: true
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.selectedWindow
                                ? `WINDOWS · ${Windows.appDisplayName(root.selectedWindow).toUpperCase()}`
                                : "WINDOWS"
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            font.features: ({ "tnum": 1 })
                            elide: Text.ElideRight
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Text {
                            text: `${root.selectedIndex + 1} / ${root.itemIds.length}`
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }

                    // Responsive MRU window grid directly on popup surface.
                    // The viewport clips the trailing cell gap so card paddings stay symmetric,
                    // while GridView itself gets full cols*cellWidth x visibleRows*cellHeight so
                    // floor(width / cellWidth) never drops a column and rows never clip or scroll early.
                    Item {
                        id: gridViewport
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: contentRoot.gridWidth
                        implicitHeight: contentRoot.gridHeight
                        clip: true

                        GridView {
                            id: tileGrid
                            x: 0
                            y: 0
                            width: root.gridCols * root.cellWidth
                            height: root.visibleRows * root.cellHeight
                            cellWidth: root.cellWidth
                            cellHeight: root.cellHeight
                            flow: GridView.FlowLeftToRight
                            cacheBuffer: 0
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            currentIndex: root.selectedIndex
                            interactive: root.scrollable
                            model: ScriptModel {
                                values: root.itemIds
                            }

                            delegate: SwitcherTile {
                                required property string modelData
                                required property int index
                                windowId: modelData
                                windowData: root.windowById(modelData)
                                toplevel: Windows.toplevelById(modelData)
                                selected: index === root.selectedIndex
                                captureActive: root.shown && (modelData === root._activeCaptureId || !!root._capturedIds[modelData])
                                captureTimedOut: !!root._timedOutIds[modelData]
                                closing: root.isClosing(modelData)
                                onClicked: root.activateItem(index)
                                onCloseRequested: root.closeItem(modelData)
                                onCaptureReady: root._onCaptureReady(modelData)
                                Component.onCompleted: root.enqueueCapture(modelData, modelData === root.selectedId)
                                Component.onDestruction: root.releaseCapture(windowId)
                            }
                        }
                    }

                    HDivider {
                        id: footerDivider
                    }

                    // Footer: selected window title on left, keycap hints on right
                    RowLayout {
                        id: footerRow
                        Layout.fillWidth: true
                        Layout.leftMargin: 2
                        Layout.rightMargin: 2
                        spacing: 12

                        Text {
                            Layout.fillWidth: true
                            text: {
                                const w = root.selectedWindow;
                                if (!w)
                                    return "";
                                const title = (w.title || "").trim() || Windows.appDisplayName(w);
                                return w.minimized ? `${title} · Minimized` : title;
                            }
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                            elide: Text.ElideRight
                            lineHeight: 1.2
                            renderType: Text.NativeRendering
                        }

                        RowLayout {
                            spacing: 10

                            RowLayout {
                                spacing: 5
                                Keycap { text: "Tab" }
                                Text {
                                    text: "Next"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    renderType: Text.NativeRendering
                                }
                            }

                            RowLayout {
                                spacing: 5
                                Keycap { text: "↑↓←→" }
                                Text {
                                    text: "Move"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    renderType: Text.NativeRendering
                                }
                            }

                            RowLayout {
                                spacing: 5
                                Keycap { text: "W" }
                                Text {
                                    text: "Close"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    renderType: Text.NativeRendering
                                }
                            }

                            RowLayout {
                                spacing: 5
                                Keycap { text: "Esc" }
                                Text {
                                    text: "Cancel"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    renderType: Text.NativeRendering
                                }
                            }
                        }
                    }
                }

                // Vertical scrollbar positioned in the card's right padding gutter so it never
                // overlaps the last column's tiles, without changing card width or tile centering.
                Controls.ScrollBar {
                    id: gridScrollBar
                    x: card.width - Math.round((root.panelPad + width) / 2)
                    y: mainCol.y + gridViewport.y
                    width: root.scrollWidth
                    height: gridViewport.height
                    orientation: Qt.Vertical
                    policy: Controls.ScrollBar.AsNeeded
                    visible: root.scrollable && size < 0.999
                    hoverEnabled: true
                    padding: 0
                    position: tileGrid.visibleArea.yPosition
                    size: tileGrid.visibleArea.heightRatio
                    active: tileGrid.moving || tileGrid.flicking || hovered || pressed
                    background: null
                    Binding {
                        target: gridScrollBar
                        property: "position"
                        value: tileGrid.visibleArea.yPosition
                        when: !gridScrollBar.pressed
                    }
                    onPositionChanged: {
                        if (pressed && tileGrid.contentHeight > 0) {
                            const maxY = Math.max(0, tileGrid.contentHeight - tileGrid.height);
                            tileGrid.contentY = Math.max(0, Math.min(maxY, position * tileGrid.contentHeight));
                        }
                    }
                    contentItem: Rectangle {
                        implicitWidth: root.scrollWidth
                        radius: width / 2
                        color: Theme.color.textSecondary
                        opacity: gridScrollBar.active || gridScrollBar.hovered ? root.scrollBarOpacity : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.motion.quick ?? 140 } }
                    }
                }
            }
        }
    }
}
