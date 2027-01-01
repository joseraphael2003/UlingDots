import QtQuick
import QtQuick.Layouts
import Quickshell.Services.SystemTray
import qs.services
import qs.modules
import "../services/islandLayout.js" as IslandLayout

// Single-item top bar editor: proportional read-only preview, wrapping Left/Centre/Right
// zone rows, Hidden tray, mouse drag-and-drop with live limits, keyboard Move mode,
// 25-step undo/redo, and one flat inspector below.
Item {
    id: root

    implicitHeight: mainColumn.implicitHeight

    readonly property var metrics: Theme.component.settings ?? ({})
    property var _moveDraft: null
    readonly property var islands: _moveDraft ?? Settings.islands ?? []
    readonly property var zoneLabels: ({ left: "Left", centre: "Centre", right: "Right" })
    readonly property var peekZones: ["centre", "right"]

    readonly property var itemMeta: ({
        launcher: { label: "Launcher", icon: "apps" },
        workspaces: { label: "Workspaces", icon: "view_carousel" },
        activeApp: { label: "Active app", icon: "web_asset" },
        cpu: { label: "CPU", icon: "memory" },
        gpu: { label: "GPU", icon: "developer_board" },
        ram: { label: "RAM", icon: "storage" },
        network: { label: "Network", icon: "swap_vert" },
        aiUsage: { label: "AI usage", icon: "token" },
        clock: { label: "Clock", icon: "schedule" },
        date: { label: "Date", icon: "calendar_today" },
        weather: { label: "Weather", icon: "partly_cloudy_day" },
        wifi: { label: "Wi-Fi", icon: "wifi" },
        bluetooth: { label: "Bluetooth", icon: "bluetooth" },
        volume: { label: "Volume", icon: "volume_up" },
        battery: { label: "Battery", icon: "battery_full" },
        tray: { label: "System tray", icon: "more_horiz" },
        notifications: { label: "Notifications", icon: "notifications" }
    })

    readonly property var inactiveReasons: {
        const out = {};
        if (!SysStats.gpuName || SysStats.gpuName.length === 0)
            out.gpu = "No graphics card found";
        if (!Power.ready)
            out.battery = "No battery";
        if (!Weather.hasLocation)
            out.weather = "No location set";
        if (SystemTray.items.values.length === 0)
            out.tray = "No tray icons right now";
        if (!AiUsage.available)
            out.aiUsage = "No AI tool found";
        if (!Settings.workspacesEnabled)
            out.workspaces = "Off in Workspaces";
        return out;
    }

    readonly property var hiddenItems: IslandLayout.ITEMS.filter(id => !IslandLayout.shown(islands, id))
    readonly property bool allCcHidden: ["wifi", "bluetooth", "volume", "battery"].every(id => !IslandLayout.shown(islands, id))

    property var selection: null // { kind: "island", zone, at } | { kind: "item", item } | null
    property var undoStack: []
    property var redoStack: []
    property string _lastWritten: ""

    // Active pointer drag state.
    property bool dragging: false
    property string dragKind: "" // "item" | "island"
    property string dragItem: ""
    property var dragOrigin: null // { zone, at }
    property real dragX: 0
    property real dragY: 0
    property real _dragPaneX: 0
    property real _dragPaneY: 0
    property var dropTarget: null // { kind, zone, at, index, change, error, barRect, ghostRect }
    property bool moveMode: false
    property bool _moveRefocusing: false

    // Live item geometry caches (plain JS objects; not reactive bindings).
    property var _zoneRefs: ({})
    property var _pillRefs: ({})
    property var _chipRefs: ({})
    property var _paneFlickable: null
    property bool _savedInteractive: true

    readonly property int dragThreshold: 6
    readonly property int maxUndo: 25

    function _zoneList(zone) {
        return islands.filter(i => i.zone === zone);
    }

    function _screenBadge(screen) {
        if (!screen || screen === "primary")
            return "";
        return screen === "both" ? "Both" : screen;
    }

    function _errorText(code, zone) {
        if (code === "zone")
            return "Max " + IslandLayout.LIMITS[zone] + " islands";
        if (code === "total")
            return "Max " + IslandLayout.LIMITS.total + " islands";
        return "";
    }

    function _cloneList(list) {
        return list.map(i => ({ zone: i.zone, screen: i.screen, items: i.items.slice() }));
    }

    function _findPane() {
        let p = root.parent;
        while (p) {
            if (p.contentY !== undefined && p.interactive !== undefined)
                return p;
            p = p.parent;
        }
        return null;
    }

    function _setPaneScrolling(locked) {
        if (!_paneFlickable)
            _paneFlickable = _findPane();
        if (!_paneFlickable)
            return;
        if (locked) {
            _savedInteractive = _paneFlickable.interactive;
            _paneFlickable.interactive = false;
        } else {
            _paneFlickable.interactive = _savedInteractive;
        }
    }

    function _commitList(nextList, recordUndo) {
        const curText = JSON.stringify(islands);
        const nextText = JSON.stringify(nextList);
        if (curText === nextText)
            return false;
        if (recordUndo !== false) {
            const stack = undoStack.concat([_cloneList(islands)]);
            undoStack = stack.length > maxUndo ? stack.slice(stack.length - maxUndo) : stack;
            redoStack = [];
        }
        _lastWritten = nextText;
        Settings.setIslands(nextList);
        return true;
    }

    function applyChange(change, focusAfter) {
        const res = IslandLayout.move(islands, change);
        if (res.error)
            return false;
        const committed = _commitList(res.islands, true);
        if (committed && focusAfter)
            Qt.callLater(() => _focusEntity(focusAfter));
        return committed;
    }

    function showItem(itemId, focusAfter) {
        const res = IslandLayout.show(islands, itemId);
        if (res.error)
            return false;
        const committed = _commitList(res.islands, true);
        if (committed && focusAfter)
            Qt.callLater(() => _focusEntity(focusAfter));
        return committed;
    }

    function undo() {
        cancelDrag();
        cancelMoveMode();
        while (undoStack.length > 0) {
            const stack = undoStack.slice();
            const candidate = stack.pop();
            undoStack = stack;
            if (IslandLayout.valid(candidate)) {
                redoStack = redoStack.concat([_cloneList(islands)]);
                _lastWritten = JSON.stringify(candidate);
                Settings.setIslands(candidate);
                return;
            }
        }
    }

    function redo() {
        cancelDrag();
        cancelMoveMode();
        while (redoStack.length > 0) {
            const stack = redoStack.slice();
            const candidate = stack.pop();
            redoStack = stack;
            if (IslandLayout.valid(candidate)) {
                undoStack = undoStack.concat([_cloneList(islands)]);
                _lastWritten = JSON.stringify(candidate);
                Settings.setIslands(candidate);
                return;
            }
        }
    }

    function resetLayout() {
        cancelDrag();
        cancelMoveMode();
        selection = null;
        _commitList(IslandLayout.defaults(), true);
    }

    function enterMoveMode(sel) {
        cancelDrag();
        selection = sel;
        _moveDraft = _cloneList(Settings.islands ?? []);
        moveMode = true;
    }

    function commitMoveMode() {
        if (!moveMode)
            return;
        const draft = _moveDraft;
        moveMode = false;
        _moveDraft = null;
        _moveRefocusing = false;
        if (draft)
            _commitList(draft, true);
    }

    function cancelMoveMode() {
        if (!moveMode && _moveDraft === null)
            return;
        moveMode = false;
        _moveDraft = null;
        _moveRefocusing = false;
    }

    function _applyDraftChange(change, focusAfter) {
        const res = IslandLayout.move(islands, change);
        if (res.error)
            return false;
        if (JSON.stringify(res.islands) === JSON.stringify(islands))
            return false;
        _moveRefocusing = !!focusAfter;
        _moveDraft = res.islands;
        if (focusAfter) {
            Qt.callLater(() => {
                _focusEntity(focusAfter);
                Qt.callLater(() => { root._moveRefocusing = false; });
            });
        }
        return true;
    }

    function _focusEntity(spec) {
        if (!spec)
            return;
        if (spec.kind === "item") {
            const chip = _chipRefs[spec.item];
            if (chip)
                chip.forceActiveFocus();
        } else if (spec.kind === "island") {
            const pill = _pillRefs[spec.zone + ":" + spec.at];
            if (pill)
                pill.forceActiveFocus();
        }
    }

    function _itemLocation(itemId) {
        const counts = { left: 0, centre: 0, right: 0 };
        for (let i = 0; i < islands.length; ++i) {
            const isl = islands[i];
            const at = counts[isl.zone] ?? 0;
            counts[isl.zone] = at + 1;
            const idx = isl.items.indexOf(itemId);
            if (idx >= 0)
                return { zone: isl.zone, at: at, index: idx, islandCount: _zoneList(isl.zone).length, itemCount: isl.items.length };
        }
        return null;
    }

    // ---- Drag handling ----

    function _recordPanePos(px, py) {
        if (!_paneFlickable)
            _paneFlickable = _findPane();
        if (!_paneFlickable)
            return;
        const p = root.mapToItem(_paneFlickable, px, py);
        _dragPaneX = p.x;
        _dragPaneY = p.y;
    }

    function beginDrag(kind, payload, px, py) {
        cancelMoveMode();
        dragging = true;
        dragKind = kind;
        dragItem = kind === "item" ? payload.item : "";
        dragOrigin = kind === "island" ? payload.origin : null;
        dragX = px;
        dragY = py;
        _setPaneScrolling(true);
        _recordPanePos(px, py);
        dropTarget = _computeDrop(px, py);
        autoScrollTimer.start();
    }

    function updateDrag(px, py) {
        if (!dragging)
            return;
        dragX = px;
        dragY = py;
        _recordPanePos(px, py);
        dropTarget = _computeDrop(px, py);
    }

    function finishDrag() {
        if (!dragging)
            return;
        const target = dropTarget;
        dragging = false;
        autoScrollTimer.stop();
        _setPaneScrolling(false);
        dropTarget = null;
        if (target && !target.error && target.change) {
            const ok = applyChange(target.change, dragKind === "item"
                ? { kind: "item", item: dragItem }
                : null);
            if (ok && dragKind === "item")
                selection = { kind: "item", item: dragItem };
        }
        dragKind = "";
        dragItem = "";
        dragOrigin = null;
    }

    function cancelDrag() {
        if (!dragging)
            return;
        dragging = false;
        autoScrollTimer.stop();
        _setPaneScrolling(false);
        dropTarget = null;
        dragKind = "";
        dragItem = "";
        dragOrigin = null;
    }

    function _rectInEditor(item) {
        if (!item)
            return null;
        const p = item.mapToItem(root, 0, 0);
        return { x: p.x, y: p.y, w: item.width, h: item.height };
    }

    function _computeDrop(px, py) {
        // 1. Check Hidden tray first.
        const hRect = _rectInEditor(hiddenBox);
        if (hRect && px >= hRect.x && px <= hRect.x + hRect.w && py >= hRect.y && py <= hRect.y + hRect.h) {
            if (dragKind === "item") {
                if (!IslandLayout.shown(islands, dragItem))
                    return null;
                return { kind: "hide", change: { item: dragItem }, error: "" };
            }
            return { kind: "hide", change: { island: dragOrigin, hide: true }, error: "" };
        }

        // 2. Check Left / Centre / Right zone rows.
        for (let z = 0; z < IslandLayout.ZONES.length; ++z) {
            const zone = IslandLayout.ZONES[z];
            const zBox = _zoneRefs[zone];
            const zRect = _rectInEditor(zBox);
            if (!zRect || py < zRect.y - 6 || py > zRect.y + zRect.h + 6 || px < zRect.x - 6 || px > zRect.x + zRect.w + 6)
                continue;

            const zIslands = _zoneList(zone);
            if (zIslands.length === 0) {
                const change = dragKind === "item"
                    ? { item: dragItem, zone: zone, at: 0, fresh: true }
                    : { island: dragOrigin, to: zone, index: 0 };
                const res = IslandLayout.move(islands, change);
                if (res.error)
                    return { kind: "invalid", zone: zone, error: _errorText(res.error, zone), change: null };
                return {
                    kind: dragKind === "item" ? "newIsland" : "islandSlot",
                    zone: zone, at: 0, index: 0, change: change, error: "",
                    ghostRect: { x: zRect.x + 8, y: zRect.y + 8, w: 112, h: Math.min(34, zRect.h - 16) },
                    barRect: { x: zRect.x + 6, y: zRect.y + 8, h: Math.min(34, zRect.h - 16) }
                };
            }

            // Collect pill rects in this zone.
            const pills = [];
            for (let at = 0; at < zIslands.length; ++at) {
                const r = _rectInEditor(_pillRefs[zone + ":" + at]);
                if (r)
                    pills.push({ at: at, island: zIslands[at], rect: r });
            }

            // Item drag inside a pill -> nearest line of chips first, then left/right half.
            if (dragKind === "item") {
                for (let p = 0; p < pills.length; ++p) {
                    const pr = pills[p].rect;
                    if (py >= pr.y - 4 && py <= pr.y + pr.h + 4 && px >= pr.x && px <= pr.x + pr.w) {
                        const items = pills[p].island.items;
                        const chips = [];
                        for (let k = 0; k < items.length; ++k) {
                            const cr = _rectInEditor(_chipRefs[items[k]]);
                            if (cr)
                                chips.push({ index: k, rect: cr, cy: cr.y + cr.h / 2 });
                        }
                        let bestDist = Infinity;
                        let targetCy = 0;
                        for (let k = 0; k < chips.length; ++k) {
                            const d = Math.abs(py - chips[k].cy);
                            if (d < bestDist) {
                                bestDist = d;
                                targetCy = chips[k].cy;
                            }
                        }
                        const lineChips = chips.filter(c => Math.abs(c.cy - targetCy) < 16);
                        let insertIdx = lineChips.length > 0 ? lineChips[lineChips.length - 1].index + 1 : items.length;
                        let barX = lineChips.length > 0 ? lineChips[lineChips.length - 1].rect.x + lineChips[lineChips.length - 1].rect.w + 2 : pr.x + pr.w - 6;
                        let barY = lineChips.length > 0 ? lineChips[0].rect.y : pr.y + 5;
                        let barH = lineChips.length > 0 ? lineChips[0].rect.h : Math.max(16, pr.h - 10);
                        for (let k = 0; k < lineChips.length; ++k) {
                            const cr = lineChips[k].rect;
                            if (px < cr.x + cr.w / 2) {
                                insertIdx = lineChips[k].index;
                                barX = cr.x - 3;
                                barY = cr.y;
                                barH = cr.h;
                                break;
                            }
                        }
                        const change = { item: dragItem, zone: zone, at: pills[p].at, index: insertIdx };
                        const res = IslandLayout.move(islands, change);
                        return {
                            kind: "itemSlot",
                            zone: zone, at: pills[p].at, index: insertIdx,
                            change: res.error ? null : change,
                            error: res.error ? _errorText(res.error, zone) : "",
                            barRect: { x: barX, y: barY, h: barH }
                        };
                    }
                }
            }

            // Gap / edge between pills -> island slot (or new island ghost pill for item drag).
            let bestAt = pills.length;
            let barX = pills[pills.length - 1].rect.x + pills[pills.length - 1].rect.w + 4;
            let barY = pills[pills.length - 1].rect.y;
            let barH = pills[pills.length - 1].rect.h;
            for (let p = 0; p < pills.length; ++p) {
                const pr = pills[p].rect;
                const sameRow = py >= pr.y - 10 && py <= pr.y + pr.h + 10;
                if (sameRow && px < pr.x + pr.w / 2) {
                    bestAt = pills[p].at;
                    barX = pr.x - 4;
                    barY = pr.y;
                    barH = pr.h;
                    break;
                }
                if (sameRow) {
                    bestAt = pills[p].at + 1;
                    barX = pr.x + pr.w + 4;
                    barY = pr.y;
                    barH = pr.h;
                }
            }
            const change = dragKind === "item"
                ? { item: dragItem, zone: zone, at: bestAt, fresh: true }
                : { island: dragOrigin, to: zone, index: bestAt };
            const res = IslandLayout.move(islands, change);
            if (res.error)
                return { kind: "invalid", zone: zone, error: _errorText(res.error, zone), change: null };
            return {
                kind: dragKind === "item" ? "newIsland" : "islandSlot",
                zone: zone, at: bestAt, index: bestAt, change: change, error: "",
                barRect: { x: barX, y: barY, h: barH },
                ghostRect: { x: Math.max(zRect.x + 4, Math.min(zRect.x + zRect.w - 108, barX - 50)), y: barY, w: 104, h: barH }
            };
        }

        return null;
    }

    // ---- Keyboard Move mode helpers (updates local draft until Enter/Space/blur) ----

    function _moveItemByKey(itemId, dx, dy) {
        const loc = _itemLocation(itemId);
        if (!loc)
            return;
        if (dx !== 0) {
            const zIslands = _zoneList(loc.zone);
            const curIsl = zIslands[loc.at];
            const targetIdx = loc.index + dx;
            if (targetIdx >= 0 && targetIdx < curIsl.items.length) {
                const index = dx > 0 ? targetIdx + 1 : targetIdx;
                _applyDraftChange({ item: itemId, zone: loc.zone, at: loc.at, index: index }, { kind: "item", item: itemId });
                return;
            }
            // Cross into neighbour island in same zone.
            const nextAt = loc.at + dx;
            if (nextAt >= 0 && nextAt < zIslands.length) {
                const targetIsl = zIslands[nextAt];
                const index = dx > 0 ? 0 : targetIsl.items.length;
                _applyDraftChange({ item: itemId, zone: loc.zone, at: nextAt, index: index }, { kind: "item", item: itemId });
                return;
            }
            // Otherwise create a new island at the outer end if allowed.
            const freshAt = dx > 0 ? zIslands.length : 0;
            _applyDraftChange({ item: itemId, zone: loc.zone, at: freshAt, fresh: true }, { kind: "item", item: itemId });
        } else if (dy !== 0) {
            const zIdx = IslandLayout.ZONES.indexOf(loc.zone) + dy;
            if (zIdx < 0 || zIdx >= IslandLayout.ZONES.length)
                return;
            const toZone = IslandLayout.ZONES[zIdx];
            const zIslands = _zoneList(toZone);
            if (zIslands.length > 0) {
                const target = zIslands[0];
                _applyDraftChange({ item: itemId, zone: toZone, at: 0, index: target.items.length }, { kind: "item", item: itemId });
            } else {
                _applyDraftChange({ item: itemId, zone: toZone, at: 0, fresh: true }, { kind: "item", item: itemId });
            }
        }
    }

    function _moveIslandByKey(zone, at, dx, dy) {
        const zIslands = _zoneList(zone);
        if (dx !== 0) {
            const target = at + dx;
            if (target >= 0 && target < zIslands.length) {
                const index = dx > 0 ? target + 1 : target;
                if (_applyDraftChange({ island: { zone: zone, at: at }, to: zone, index: index }, { kind: "island", zone: zone, at: target }))
                    selection = { kind: "island", zone: zone, at: target };
                return;
            }
        } else if (dy !== 0) {
            const zIdx = IslandLayout.ZONES.indexOf(zone) + dy;
            if (zIdx < 0 || zIdx >= IslandLayout.ZONES.length)
                return;
            const toZone = IslandLayout.ZONES[zIdx];
            const newAt = _zoneList(toZone).length;
            if (_applyDraftChange({ island: { zone: zone, at: at }, to: toZone, index: newAt }, { kind: "island", zone: toZone, at: newAt }))
                selection = { kind: "island", zone: toZone, at: newAt };
        }
    }

    Connections {
        target: Settings
        function onIslandsChanged() {
            const text = JSON.stringify(Settings.islands ?? []);
            if (root._lastWritten && text !== root._lastWritten) {
                root.cancelDrag();
                root.cancelMoveMode();
                root.undoStack = [];
                root.redoStack = [];
            }
            root._lastWritten = text;
        }
    }

    Component.onCompleted: _lastWritten = JSON.stringify(Settings.islands ?? [])
    Component.onDestruction: {
        autoScrollTimer.stop();
        _setPaneScrolling(false);
    }

    Shortcut {
        sequences: ["Ctrl+Z"]
        context: Qt.WindowShortcut
        enabled: root.visible && root.undoStack.length > 0
        onActivated: root.undo()
    }
    Shortcut {
        sequences: ["Ctrl+Shift+Z", "Ctrl+Y"]
        context: Qt.WindowShortcut
        enabled: root.visible && root.redoStack.length > 0
        onActivated: root.redo()
    }
    Shortcut {
        sequence: "Escape"
        enabled: root.dragging || root.moveMode
        onActivated: {
            if (root.dragging)
                root.cancelDrag();
            else
                root.cancelMoveMode();
        }
    }

    Timer {
        id: autoScrollTimer
        interval: 24
        repeat: true
        onTriggered: {
            if (!root.dragging || !root._paneFlickable)
                return;
            const pane = root._paneFlickable;
            const edge = 36;
            const maxY = Math.max(0, pane.contentHeight - pane.height);
            const beforeY = pane.contentY;
            if (root._dragPaneY < edge)
                pane.contentY = Math.max(0, pane.contentY - 10);
            else if (root._dragPaneY > pane.height - edge)
                pane.contentY = Math.min(maxY, pane.contentY + 10);
            if (pane.contentY !== beforeY) {
                const mapped = pane.mapToItem(root, root._dragPaneX, root._dragPaneY);
                root.dragX = mapped.x;
                root.dragY = mapped.y;
                root.dropTarget = root._computeDrop(mapped.x, mapped.y);
            }
        }
    }

    ColumnLayout {
        id: mainColumn
        width: root.width
        spacing: root.metrics.sectionGap ?? 16

    // ---- Header ----
    RowLayout {
        Layout.fillWidth: true
        spacing: root.metrics.controlGap ?? 8

        Text {
            Layout.fillWidth: true
            text: "TOP ISLANDS"
            textFormat: Text.PlainText
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
        }

        SettingsAction {
            text: "Undo"
            enabled: root.undoStack.length > 0
            onClicked: root.undo()
        }

        SettingsAction {
            text: "Reset layout"
            enabled: JSON.stringify(root.islands) !== JSON.stringify(IslandLayout.defaults())
            onClicked: root.resetLayout()
        }
    }

    // ---- Read-only proportional preview ----
    SettingsIslandsPreview {
        Layout.fillWidth: true
        islands: root.islands
        itemMeta: root.itemMeta
        inactiveReasons: root.inactiveReasons
        selectedZone: root.selection?.kind === "island" ? root.selection.zone : ""
        selectedAt: root.selection?.kind === "island" ? root.selection.at : -1
        onIslandPicked: (zone, at) => {
            root.selection = { kind: "island", zone: zone, at: at };
        }
    }

    // ---- Zone editor rows ----
    Repeater {
        model: IslandLayout.ZONES

        delegate: ColumnLayout {
            id: zoneBlock
            required property string modelData
            readonly property string zone: modelData
            readonly property var zoneIslands: root._zoneList(zone)
            readonly property bool isPeek: root.peekZones.includes(zone)
            readonly property string zoneError: (root.dropTarget?.zone === zone && root.dropTarget?.error) ? root.dropTarget.error : ""

            Layout.fillWidth: true
            spacing: root.metrics.navGap ?? 6

            RowLayout {
                Layout.fillWidth: true
                spacing: root.metrics.controlGap ?? 8

                Text {
                    text: (root.zoneLabels[zoneBlock.zone] ?? zoneBlock.zone).toUpperCase()
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                }

                Item { Layout.fillWidth: true }

                RowLayout {
                    visible: zoneBlock.zoneError.length > 0
                    spacing: 4

                    Icon {
                        name: "error"
                        size: 13
                        color: Theme.color.error
                    }

                    Text {
                        text: zoneBlock.zoneError
                        textFormat: Text.PlainText
                        color: Theme.color.errorText
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    }
                }

                RowLayout {
                    visible: zoneBlock.isPeek && zoneBlock.zoneError.length === 0
                    spacing: 4

                    Icon {
                        name: "visibility"
                        size: 13
                        color: Theme.color.textMuted
                    }

                    Text {
                        text: "Shown on fullscreen peek"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                    }
                }
            }

            Rectangle {
                id: zoneWell
                Layout.fillWidth: true
                implicitHeight: Math.max(50, zoneFlow.implicitHeight + 16)
                radius: Theme.radius.tile ?? 12
                color: Theme.color.well
                border.width: Theme.hairlineWidth
                border.color: root.dropTarget?.zone === zoneBlock.zone && !root.dropTarget?.error
                    ? Theme.color.accent
                    : Theme.color.hairline

                Component.onCompleted: root._zoneRefs[zoneBlock.zone] = zoneWell

                Text {
                    anchors.centerIn: parent
                    visible: zoneBlock.zoneIslands.length === 0
                    text: "Drop here for new island"
                    textFormat: Text.PlainText
                    color: Theme.color.textMuted
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                }

                Flow {
                    id: zoneFlow
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8

                    Repeater {
                        model: zoneBlock.zoneIslands.length

                        delegate: Rectangle {
                            id: islandPill
                            required property int index
                            readonly property var isl: zoneBlock.zoneIslands[index]
                            readonly property bool selected: root.selection?.kind === "island"
                                && root.selection.zone === zoneBlock.zone
                                && root.selection.at === index
                            readonly property bool movingThis: root.moveMode && selected
                            readonly property string badge: root._screenBadge(isl?.screen)

                            readonly property real maxPillW: Math.max(80, zoneFlow.width)
                            property real _singleLineW: 0

                            function _measureSingleLine() {
                                let w = 0;
                                let count = 0;
                                for (let i = 0; i < pillFlow.children.length; ++i) {
                                    const c = pillFlow.children[i];
                                    if (c.visible && c.implicitWidth > 0) {
                                        w += c.implicitWidth;
                                        count++;
                                    }
                                }
                                _singleLineW = w + Math.max(0, count - 1) * pillFlow.spacing;
                            }

                            implicitWidth: Math.min(maxPillW, _singleLineW + 12)
                            implicitHeight: Math.max(36, pillFlow.implicitHeight + 8)
                            radius: Theme.radius.island ?? 14
                            opacity: (root.dragging && root.dragKind === "island" && root.dragOrigin
                                && root.dragOrigin.zone === zoneBlock.zone && root.dragOrigin.at === islandPill.index) ? 0.35 : 1.0
                            color: movingThis || selected
                                ? Theme.accentAlpha(0.10)
                                : Theme.c(root.metrics.sectionPanelFill)
                            border.width: Theme.hairlineWidth
                            border.color: movingThis || selected || activeFocus
                                ? Theme.color.accent
                                : Theme.color.hairline
                            activeFocusOnTab: true

                            onActiveFocusChanged: {
                                if (!activeFocus && movingThis && !root._moveRefocusing)
                                    root.commitMoveMode();
                            }

                            Accessible.role: Accessible.Button
                            Accessible.name: (root.zoneLabels[zoneBlock.zone] ?? zoneBlock.zone)
                                + ", island " + (index + 1) + " of " + zoneBlock.zoneIslands.length
                                + (badge ? ", " + badge : "")
                            Accessible.description: movingThis ? "Move mode: arrows move, Enter drops, Esc cancels" : "Space to move, Down for items"
                            Accessible.onPressAction: root.selection = { kind: "island", zone: zoneBlock.zone, at: index }

                            Component.onCompleted: {
                                root._pillRefs[zoneBlock.zone + ":" + index] = islandPill;
                                Qt.callLater(islandPill._measureSingleLine);
                            }
                            Component.onDestruction: {
                                if (typeof root !== "undefined" && root && root._pillRefs && root._pillRefs[zoneBlock.zone + ":" + index] === islandPill)
                                    delete root._pillRefs[zoneBlock.zone + ":" + index];
                            }

                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Space) {
                                    event.accepted = true;
                                    if (movingThis)
                                        root.commitMoveMode();
                                    else
                                        root.enterMoveMode({ kind: "island", zone: zoneBlock.zone, at: islandPill.index });
                                } else if (event.key === Qt.Key_Escape && movingThis) {
                                    event.accepted = true;
                                    root.cancelMoveMode();
                                } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                                    if (movingThis)
                                        root.commitMoveMode();
                                    event.accepted = false;
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    event.accepted = true;
                                    if (movingThis)
                                        root.commitMoveMode();
                                    else if (islandPill.isl?.items.length > 0)
                                        root._focusEntity({ kind: "item", item: islandPill.isl.items[0] });
                                } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_H) {
                                    event.accepted = true;
                                    root.cancelMoveMode();
                                    root.applyChange({ island: { zone: zoneBlock.zone, at: islandPill.index }, hide: true }, null);
                                    root.selection = null;
                                } else if (movingThis && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
                                    event.accepted = true;
                                    root._moveIslandByKey(zoneBlock.zone, islandPill.index, event.key === Qt.Key_Left ? -1 : 1, 0);
                                } else if (movingThis && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                                    event.accepted = true;
                                    root._moveIslandByKey(zoneBlock.zone, islandPill.index, 0, event.key === Qt.Key_Up ? -1 : 1);
                                } else if (!movingThis && event.key === Qt.Key_Down && islandPill.isl?.items.length > 0) {
                                    event.accepted = true;
                                    root._focusEntity({ kind: "item", item: islandPill.isl.items[0] });
                                } else if (!movingThis && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
                                    const nextAt = islandPill.index + (event.key === Qt.Key_Left ? -1 : 1);
                                    if (nextAt >= 0 && nextAt < zoneBlock.zoneIslands.length) {
                                        event.accepted = true;
                                        root._focusEntity({ kind: "island", zone: zoneBlock.zone, at: nextAt });
                                    }
                                }
                            }

                            MouseArea {
                                id: pillDrag
                                anchors.fill: parent
                                preventStealing: true
                                hoverEnabled: true
                                cursorShape: root.dragging && root.dropTarget?.error
                                    ? Qt.ForbiddenCursor
                                    : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)

                                property real pressX: 0
                                property real pressY: 0
                                property bool started: false

                                onPressed: ev => {
                                    const p = mapToItem(root, ev.x, ev.y);
                                    pressX = p.x;
                                    pressY = p.y;
                                    started = false;
                                    islandPill.forceActiveFocus(Qt.MouseFocusReason);
                                    root.selection = { kind: "island", zone: zoneBlock.zone, at: islandPill.index };
                                }
                                onPositionChanged: ev => {
                                    if (!(ev.buttons & Qt.LeftButton))
                                        return;
                                    const p = mapToItem(root, ev.x, ev.y);
                                    if (!started && Math.hypot(p.x - pressX, p.y - pressY) >= root.dragThreshold) {
                                        started = true;
                                        root.beginDrag("island", { origin: { zone: zoneBlock.zone, at: islandPill.index } }, p.x, p.y);
                                    } else if (started) {
                                        root.updateDrag(p.x, p.y);
                                    }
                                }
                                onReleased: {
                                    if (started)
                                        root.finishDrag();
                                    started = false;
                                }
                                onCanceled: {
                                    if (started)
                                        root.cancelDrag();
                                    started = false;
                                }
                            }

                            Flow {
                                id: pillFlow
                                anchors.centerIn: parent
                                width: Math.min(Math.max(0, islandPill.maxPillW - 12), islandPill._singleLineW)
                                spacing: 4
                                onChildrenChanged: Qt.callLater(islandPill._measureSingleLine)

                                Icon {
                                    name: "drag_indicator"
                                    size: 16
                                    color: Theme.color.textMuted
                                    height: 26
                                }

                                Repeater {
                                    model: islandPill.isl ? islandPill.isl.items : []
                                    onItemAdded: Qt.callLater(islandPill._measureSingleLine)
                                    onItemRemoved: Qt.callLater(islandPill._measureSingleLine)

                                    delegate: RowLayout {
                                        id: chipSlot
                                        required property string modelData
                                        required property int index
                                        readonly property string itemId: modelData
                                        readonly property var meta: root.itemMeta[itemId] ?? ({ label: itemId, icon: "widgets" })
                                        readonly property string reason: root.inactiveReasons[itemId] ?? ""
                                        readonly property bool inactive: reason.length > 0
                                        readonly property bool selected: root.selection?.kind === "item" && root.selection.item === itemId
                                        readonly property bool movingThis: root.moveMode && selected
                                        readonly property bool showDiv: index > 0 && IslandLayout.divided(islandPill.isl.items[index - 1], itemId)

                                        spacing: 4

                                        Rectangle {
                                            visible: chipSlot.showDiv
                                            Layout.preferredWidth: Math.max(1, Theme.hairlineWidth)
                                            Layout.preferredHeight: 16
                                            color: Theme.color.divider
                                        }

                                        Rectangle {
                                            id: chip
                                            implicitWidth: chipRow.implicitWidth + 12
                                            implicitHeight: 26
                                            radius: Theme.radius.control ?? 8
                                            opacity: (root.dragging && root.dragKind === "item" && root.dragItem === chipSlot.itemId) ? 0.35 : 1.0
                                            color: chipSlot.movingThis || chipSlot.selected
                                                ? Theme.accentAlpha(0.16)
                                                : (chipSlot.inactive ? "transparent" : Theme.color.well)
                                            border.width: chipSlot.inactive ? 0 : Theme.hairlineWidth
                                            border.color: chipSlot.movingThis || chipSlot.selected || activeFocus
                                                ? Theme.color.accent
                                                : Theme.color.hairline
                                            activeFocusOnTab: false

                                            Accessible.role: Accessible.Button
                                            Accessible.name: chipSlot.meta.label
                                                + ", item " + (chipSlot.index + 1) + " of " + islandPill.isl.items.length
                                                + ", island " + (islandPill.index + 1) + " of " + zoneBlock.zoneIslands.length
                                                + ", " + (root.zoneLabels[zoneBlock.zone] ?? zoneBlock.zone)
                                                + (chipSlot.inactive ? ", " + chipSlot.reason : "")
                                            Accessible.description: chipSlot.movingThis ? "Move mode: arrows move, H hides, Esc cancels" : "Space to move, H to hide"
                                            Accessible.onPressAction: root.selection = { kind: "item", item: chipSlot.itemId }

                                            Component.onCompleted: {
                                                root._chipRefs[chipSlot.itemId] = chip;
                                                Qt.callLater(islandPill._measureSingleLine);
                                            }
                                            Component.onDestruction: {
                                                if (typeof root !== "undefined" && root && root._chipRefs && root._chipRefs[chipSlot.itemId] === chip)
                                                    delete root._chipRefs[chipSlot.itemId];
                                            }
                                            onActiveFocusChanged: {
                                                if (!activeFocus && chipSlot.movingThis && !root._moveRefocusing)
                                                    root.commitMoveMode();
                                            }

                                            SettingsIslandsDash {
                                                anchors.fill: parent
                                                visible: chipSlot.inactive
                                                radius: chip.radius
                                                strokeColor: chipSlot.selected || chip.activeFocus
                                                    ? Theme.color.accent
                                                    : Theme.color.hairlineFocus
                                            }

                                            Keys.onPressed: event => {
                                                if (event.key === Qt.Key_Space) {
                                                    event.accepted = true;
                                                    if (chipSlot.movingThis)
                                                        root.commitMoveMode();
                                                    else
                                                        root.enterMoveMode({ kind: "item", item: chipSlot.itemId });
                                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                                    event.accepted = true;
                                                    if (chipSlot.movingThis)
                                                        root.commitMoveMode();
                                                    else
                                                        root.selection = { kind: "item", item: chipSlot.itemId };
                                                } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                                                    if (chipSlot.movingThis)
                                                        root.commitMoveMode();
                                                    event.accepted = false;
                                                } else if (event.key === Qt.Key_Escape) {
                                                    event.accepted = true;
                                                    if (chipSlot.movingThis)
                                                        root.cancelMoveMode();
                                                    else
                                                        islandPill.forceActiveFocus();
                                                } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_H) {
                                                    event.accepted = true;
                                                    root.cancelMoveMode();
                                                    // Selected first: the change removes this chip.
                                                    root.selection = { kind: "item", item: chipSlot.itemId };
                                                    root.applyChange({ item: chipSlot.itemId }, null);
                                                } else if (chipSlot.movingThis && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
                                                    event.accepted = true;
                                                    root._moveItemByKey(chipSlot.itemId, event.key === Qt.Key_Left ? -1 : 1, 0);
                                                } else if (chipSlot.movingThis && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                                                    event.accepted = true;
                                                    root._moveItemByKey(chipSlot.itemId, 0, event.key === Qt.Key_Up ? -1 : 1);
                                                } else if (!chipSlot.movingThis && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
                                                    const nextIdx = chipSlot.index + (event.key === Qt.Key_Left ? -1 : 1);
                                                    if (nextIdx >= 0 && nextIdx < islandPill.isl.items.length) {
                                                        event.accepted = true;
                                                        root._focusEntity({ kind: "item", item: islandPill.isl.items[nextIdx] });
                                                    }
                                                } else if (!chipSlot.movingThis && event.key === Qt.Key_Up) {
                                                    event.accepted = true;
                                                    islandPill.forceActiveFocus();
                                                }
                                            }

                                            MouseArea {
                                                id: chipMouse
                                                anchors.fill: parent
                                                preventStealing: true
                                                hoverEnabled: true
                                                cursorShape: root.dragging && root.dropTarget?.error
                                                    ? Qt.ForbiddenCursor
                                                    : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)

                                                property real pressX: 0
                                                property real pressY: 0
                                                property bool started: false

                                                onPressed: ev => {
                                                    const p = mapToItem(root, ev.x, ev.y);
                                                    pressX = p.x;
                                                    pressY = p.y;
                                                    started = false;
                                                    chip.forceActiveFocus(Qt.MouseFocusReason);
                                                    root.selection = { kind: "item", item: chipSlot.itemId };
                                                }
                                                onPositionChanged: ev => {
                                                    if (!(ev.buttons & Qt.LeftButton))
                                                        return;
                                                    const p = mapToItem(root, ev.x, ev.y);
                                                    if (!started && Math.hypot(p.x - pressX, p.y - pressY) >= root.dragThreshold) {
                                                        started = true;
                                                        root.beginDrag("item", { item: chipSlot.itemId }, p.x, p.y);
                                                    } else if (started) {
                                                        root.updateDrag(p.x, p.y);
                                                    }
                                                }
                                                onReleased: {
                                                    if (started)
                                                        root.finishDrag();
                                                    started = false;
                                                }
                                                onCanceled: {
                                                    if (started)
                                                        root.cancelDrag();
                                                    started = false;
                                                }
                                            }

                                            SettingsToolTip {
                                                visible: chipSlot.inactive && chipMouse.containsMouse && !root.dragging
                                                text: chipSlot.reason
                                            }

                                            RowLayout {
                                                id: chipRow
                                                anchors.centerIn: parent
                                                spacing: 4

                                                Icon {
                                                    name: chipSlot.meta.icon
                                                    size: 14
                                                    color: chipSlot.inactive ? Theme.color.textMuted : Theme.color.textSecondary
                                                }

                                                Text {
                                                    text: chipSlot.meta.label
                                                    textFormat: Text.PlainText
                                                    elide: Text.ElideRight
                                                    color: chipSlot.inactive ? Theme.color.textMuted : Theme.color.text
                                                    font.family: Theme.font.ui
                                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                                }
                                            }
                                        }
                                    }
                                }

                                Item {
                                    visible: islandPill.badge.length > 0
                                    implicitWidth: badgeBox.implicitWidth
                                    implicitHeight: 26 // as the chips

                                    Rectangle {
                                        id: badgeBox
                                        anchors.verticalCenter: parent.verticalCenter
                                        implicitWidth: badgeText.implicitWidth + 8
                                        implicitHeight: 18
                                        radius: Theme.radius.pill ?? 999
                                        color: Theme.color.well
                                        border.width: Theme.hairlineWidth
                                        border.color: Theme.color.hairline

                                        Text {
                                            id: badgeText
                                            anchors.centerIn: parent
                                            text: islandPill.badge
                                            textFormat: Text.PlainText
                                            color: Theme.color.textSecondary
                                            font.family: Theme.font.mono
                                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Hidden tray ----
    ColumnLayout {
        Layout.fillWidth: true
        spacing: root.metrics.navGap ?? 6

        RowLayout {
            Layout.fillWidth: true
            spacing: root.metrics.controlGap ?? 8

            Text {
                Layout.fillWidth: true
                text: "HIDDEN"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
            }

            Text {
                visible: root.dropTarget?.kind === "hide"
                text: "Hide"
                textFormat: Text.PlainText
                color: Theme.color.accentText
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            }
        }

        Rectangle {
            id: hiddenBox
            Layout.fillWidth: true
            implicitHeight: Math.max(46, hiddenFlow.implicitHeight + 16)
            radius: Theme.radius.tile ?? 12
            color: root.dropTarget?.kind === "hide" ? Theme.accentAlpha(0.08) : Theme.color.well
            border.width: Theme.hairlineWidth
            border.color: root.dropTarget?.kind === "hide" ? Theme.color.accent : Theme.color.hairline

            Text {
                anchors.centerIn: parent
                visible: root.hiddenItems.length === 0
                text: "Drag items here to hide them"
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            }

            Flow {
                id: hiddenFlow
                anchors.fill: parent
                anchors.margins: 8
                spacing: 6

                Repeater {
                    model: root.hiddenItems

                    delegate: Rectangle {
                        id: hiddenChip
                        required property string modelData
                        readonly property var meta: root.itemMeta[modelData] ?? ({ label: modelData, icon: "widgets" })
                        readonly property string reason: root.inactiveReasons[modelData] ?? ""
                        readonly property bool inactive: reason.length > 0
                        readonly property bool selected: root.selection?.kind === "item" && root.selection.item === modelData

                        implicitWidth: hiddenChipRow.implicitWidth + 12
                        implicitHeight: 26
                        radius: Theme.radius.control ?? 8
                        opacity: (root.dragging && root.dragKind === "item" && root.dragItem === hiddenChip.modelData) ? 0.35 : 1.0
                        color: selected ? Theme.accentAlpha(0.16) : (inactive ? "transparent" : Theme.c(root.metrics.sectionPanelFill))
                        border.width: inactive ? 0 : Theme.hairlineWidth
                        border.color: selected || activeFocus ? Theme.color.accent : Theme.color.hairline
                        activeFocusOnTab: true

                        Accessible.role: Accessible.Button
                        Accessible.name: hiddenChip.meta.label + ", hidden" + (inactive ? ", " + reason : "")
                        Accessible.description: "Enter to show in the top bar"
                        Accessible.onPressAction: root.showItem(hiddenChip.modelData, { kind: "item", item: hiddenChip.modelData })

                        SettingsIslandsDash {
                            anchors.fill: parent
                            visible: hiddenChip.inactive
                            radius: hiddenChip.radius
                            strokeColor: hiddenChip.selected || hiddenChip.activeFocus ? Theme.color.accent : Theme.color.hairlineFocus
                        }

                        Keys.onReturnPressed: event => {
                            event.accepted = true;
                            root.showItem(hiddenChip.modelData, { kind: "item", item: hiddenChip.modelData });
                        }
                        Keys.onEnterPressed: event => {
                            event.accepted = true;
                            root.showItem(hiddenChip.modelData, { kind: "item", item: hiddenChip.modelData });
                        }
                        Keys.onSpacePressed: event => {
                            event.accepted = true;
                            root.showItem(hiddenChip.modelData, { kind: "item", item: hiddenChip.modelData });
                        }

                        MouseArea {
                            id: hiddenChipMouse
                            anchors.fill: parent
                            preventStealing: true
                            hoverEnabled: true
                            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                            property real pressX: 0
                            property real pressY: 0
                            property bool started: false

                            onPressed: ev => {
                                const p = mapToItem(root, ev.x, ev.y);
                                pressX = p.x;
                                pressY = p.y;
                                started = false;
                                hiddenChip.forceActiveFocus(Qt.MouseFocusReason);
                                root.selection = { kind: "item", item: hiddenChip.modelData };
                            }
                            onPositionChanged: ev => {
                                if (!(ev.buttons & Qt.LeftButton))
                                    return;
                                const p = mapToItem(root, ev.x, ev.y);
                                if (!started && Math.hypot(p.x - pressX, p.y - pressY) >= root.dragThreshold) {
                                    started = true;
                                    root.beginDrag("item", { item: hiddenChip.modelData }, p.x, p.y);
                                } else if (started) {
                                    root.updateDrag(p.x, p.y);
                                }
                            }
                            onReleased: {
                                if (started)
                                    root.finishDrag();
                                started = false;
                            }
                            onCanceled: {
                                if (started)
                                    root.cancelDrag();
                                started = false;
                            }
                        }

                        SettingsToolTip {
                            visible: hiddenChip.inactive && hiddenChipMouse.containsMouse && !root.dragging
                            text: hiddenChip.reason
                        }

                        RowLayout {
                            id: hiddenChipRow
                            anchors.centerIn: parent
                            spacing: 4

                            Icon {
                                name: hiddenChip.meta.icon
                                size: 14
                                color: hiddenChip.inactive ? Theme.color.textMuted : Theme.color.textSecondary
                            }

                            Text {
                                text: hiddenChip.meta.label
                                textFormat: Text.PlainText
                                color: hiddenChip.inactive ? Theme.color.textMuted : Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Control Center notice ----
    Text {
        Layout.fillWidth: true
        visible: root.allCcHidden
        text: "The Control Center opens with its shortcut or from the desktop menu."
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: Theme.color.textSecondary
        font.family: Theme.font.ui
        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
    }

    // ---- Flat inspector (only when something is selected) ----
    SettingsIslandsInspector {
        islands: root.islands
        selection: root.selection
        itemMeta: root.itemMeta
        inactiveReasons: root.inactiveReasons
        onChangeRequested: change => {
            root.applyChange(change, null);
            if (change.hide)
                root.selection = null;
        }
        onShowItemRequested: item => root.showItem(item, { kind: "item", item: item })
    }
    }

    // ---- Drag feedback overlays (positioned in root coordinates) ----
    Item {
        anchors.fill: parent
        z: 10
        visible: root.dragging

        Rectangle {
            visible: root.dropTarget?.kind === "itemSlot" || root.dropTarget?.kind === "islandSlot"
            x: root.dropTarget?.barRect?.x ?? 0
            y: root.dropTarget?.barRect?.y ?? 0
            width: 2
            height: root.dropTarget?.barRect?.h ?? 24
            radius: 1
            color: Theme.color.accent
        }

        Item {
            visible: root.dropTarget?.kind === "newIsland"
            x: root.dropTarget?.ghostRect?.x ?? 0
            y: root.dropTarget?.ghostRect?.y ?? 0
            width: root.dropTarget?.ghostRect?.w ?? 104
            height: root.dropTarget?.ghostRect?.h ?? 34

            Rectangle {
                anchors.fill: parent
                radius: Theme.radius.island ?? 14
                color: Theme.accentAlpha(0.08)
            }

            SettingsIslandsDash {
                anchors.fill: parent
                radius: Theme.radius.island ?? 14
                strokeColor: Theme.color.accent
            }

            Text {
                anchors.centerIn: parent
                text: "+ New island"
                textFormat: Text.PlainText
                color: Theme.color.accentText
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
            }
        }

        // Lifted chip / island ghost following the pointer; never catches mouse events.
        Rectangle {
            id: dragGhost
            readonly property var draggedIsland: (root.dragKind === "island" && root.dragOrigin)
                ? (root._zoneList(root.dragOrigin.zone)[root.dragOrigin.at] ?? null)
                : null
            readonly property string firstItemId: root.dragKind === "item"
                ? root.dragItem
                : (draggedIsland?.items?.[0] ?? "")
            readonly property var ghostMeta: root.itemMeta[firstItemId] ?? ({ label: firstItemId, icon: "widgets" })
            readonly property int extraCount: draggedIsland ? Math.max(0, draggedIsland.items.length - 1) : 0

            enabled: false
            x: root.dragX - width / 2
            y: root.dragY - height / 2
            implicitWidth: ghostRow.implicitWidth + 16
            implicitHeight: root.dragKind === "island" ? 32 : 26
            radius: root.dragKind === "island" ? (Theme.radius.island ?? 14) : (Theme.radius.control ?? 8)
            color: Theme.c(root.metrics.sectionPanelFill)
            border.width: Theme.hairlineWidth
            border.color: Theme.color.accent
            opacity: 0.92

            RowLayout {
                id: ghostRow
                anchors.centerIn: parent
                spacing: 4

                Icon {
                    visible: root.dragKind === "island"
                    name: "drag_indicator"
                    size: 14
                    color: Theme.color.textMuted
                }

                Icon {
                    name: dragGhost.ghostMeta.icon
                    size: 14
                    color: Theme.color.textSecondary
                }

                Text {
                    text: dragGhost.ghostMeta.label
                    textFormat: Text.PlainText
                    color: Theme.color.text
                    font.family: Theme.font.ui
                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                }

                Text {
                    visible: dragGhost.extraCount > 0
                    text: "+" + dragGhost.extraCount
                    textFormat: Text.PlainText
                    color: Theme.color.textSecondary
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                    font.features: ({ "tnum": 1 })
                }
            }
        }
    }
}
