import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import qs.services

// Workspace indicator inside the left top island.
// Five states differ in shape and colour across Dots, Segmented, and Level.
// Hovering the group swaps marks for 10 px tabular numbers without changing width.
Item {
    id: root

    required property string screenName
    signal menuRequested(Item cell, real x, real y, var items, string title)
    property bool compactMode: false

    readonly property var wm: Theme.component.workspaces ?? ({})
    readonly property int cellW: wm.cellWidth ?? 20
    readonly property int cellH: wm.cellHeight ?? (Theme.layout.island?.height ?? 28)
    readonly property int minCount: wm.minCount ?? 4
    readonly property int maxCount: wm.maxCount ?? 10
    readonly property int menuMaxWindows: wm.menuMaxWindows ?? 8
    readonly property int shapeMs: Theme.motion.quick ?? 140
    readonly property int colorMs: Theme.motion.instant ?? 80
    readonly property bool hovered: groupHover.hovered

    // Gather non-minimized window counts and urgent state per numbered workspace.
    readonly property var _wsData: {
        const map = Object.create(null);
        const hlList = Hyprland.workspaces.values;
        let highest = 0;
        for (let i = 0; i < hlList.length; ++i) {
            const ws = hlList[i];
            if (!ws || Windows.isMinimizedWorkspace(ws.name))
                continue;
            const id = Number(ws.id);
            if (!Number.isInteger(id) || id < 1 || id > root.maxCount)
                continue;
            if (id > highest)
                highest = id;
            const monName = ws.monitor?.name ?? "";
            const isActiveOnMon = !!(ws.active || (ws.monitor?.activeWorkspace?.id === ws.id));
            map[id] = {
                id: id,
                monName: monName,
                activeHere: isActiveOnMon && monName === root.screenName,
                activeOther: isActiveOnMon && monName !== "" && monName !== root.screenName,
                urgent: !!ws.urgent,
                count: 0,
                windows: []
            };
        }
        const wins = Windows.windows;
        for (let i = 0; i < wins.length; ++i) {
            const w = wins[i];
            if (!w || w.minimized)
                continue;
            const id = Number(w.workspaceId);
            if (!Number.isInteger(id) || id < 1 || id > root.maxCount)
                continue;
            if (id > highest)
                highest = id;
            if (!map[id]) {
                map[id] = {
                    id: id,
                    monName: w.screen ?? "",
                    activeHere: false,
                    activeOther: false,
                    urgent: false,
                    count: 0,
                    windows: []
                };
            }
            map[id].count += 1;
            map[id].windows.push(w);
        }
        return { map: map, highest: highest };
    }

    readonly property var _busyCells: Object.values(_wsData.map)
        .filter(entry => entry.count > 0 || entry.activeHere || entry.activeOther || entry.urgent)

    readonly property var cells: {
        const map = _wsData.map;
        const out = [];
        if (compactMode) {
            out.push(..._busyCells);
            if (out.length === 0)
                out.push(map[1] ?? { id: 1, monName: "", activeHere: false, activeOther: false, urgent: false, count: 0, windows: [] });
        } else {
            const upper = Math.min(maxCount, Math.max(minCount, _wsData.highest));
            for (let id = 1; id <= upper; ++id) {
                out.push(map[id] ?? {
                    id: id,
                    monName: "",
                    activeHere: false,
                    activeOther: false,
                    urgent: false,
                    count: 0,
                    windows: []
                });
            }
        }
        return out;
    }

    // Both widths, whichever is shown: the bar decides from them.
    readonly property int fullCount: Math.min(maxCount, Math.max(minCount, _wsData.highest))
    readonly property int fullWidth: fullCount * cellW
    readonly property int compactWidth: Math.max(1, _busyCells.length) * cellW

    property int _wheelAccum: 0

    implicitWidth: cells.length * cellW
    implicitHeight: cellH

    function focusWorkspace(entry) {
        if (!entry || entry.activeHere)
            return;
        if (entry.activeOther) {
            Hyprland.dispatch('hl.dsp.focus({ workspace = ' + entry.id + ' })');
            return;
        }
        // Empty workspace opens on this bar's monitor.
        if (root.screenName)
            Hyprland.dispatch('hl.dsp.focus({ monitor = "' + root.screenName + '" })');
        Hyprland.dispatch('hl.dsp.focus({ workspace = ' + entry.id + ' })');
    }

    function stepWorkspace(delta) {
        const list = [];
        for (let id = 1; id <= maxCount; ++id) {
            const e = _wsData.map[id];
            if (e && (e.monName === root.screenName || e.activeHere))
                list.push(e);
        }
        if (list.length === 0)
            return;
        let idx = list.findIndex(e => e.activeHere);
        if (idx < 0)
            idx = 0;
        const target = idx + delta;
        if (target < 0 || target >= list.length)
            return;
        focusWorkspace(list[target]);
    }

    function openContextMenu(cellItem, entry, mx, my) {
        const items = [];
        const wins = (entry.windows ?? []).slice(0, root.menuMaxWindows);
        if (wins.length > 0) {
            for (let i = 0; i < wins.length; ++i) {
                const win = wins[i];
                const title = (win.title || "").trim() || Windows.appDisplayName(win);
                items.push({
                    label: Windows.appDisplayName(win) + (title && title !== Windows.appDisplayName(win) ? " — " + title : ""),
                    iconSource: Windows.appIconSource(win),
                    action: () => Windows.activate(win.id)
                });
            }
            items.push({ type: "separator" });
        }
        const activeWin = Windows.activeWindow;
        if (activeWin && activeWin.id && !entry.activeHere) {
            const addr = Windows.windowAddress(activeWin.id);
            if (addr) {
                items.push({
                    label: "Move active window here",
                    icon: "drive_file_move",
                    action: () => {
                        Hyprland.dispatch('hl.dsp.window.move({ workspace = ' + entry.id
                            + ', follow = false, window = "' + Windows.windowSelector(addr) + '" })');
                    }
                });
            }
        }
        if (entry.activeOther && root.screenName) {
            items.push({
                label: "Bring to this monitor",
                icon: "move_to_inbox",
                action: () => {
                    Hyprland.dispatch('hl.dsp.workspace.move({ workspace = ' + entry.id
                        + ', monitor = "' + root.screenName + '" })');
                    Hyprland.dispatch('hl.dsp.focus({ workspace = ' + entry.id + ' })');
                }
            });
        }
        while (items.length && items[items.length - 1].type === "separator")
            items.pop();
        if (items.length)
            root.menuRequested(cellItem, mx, my, items, "WORKSPACE " + entry.id);
    }

    function cellAccessibleName(entry) {
        const parts = ["Workspace " + entry.id];
        if (entry.count === 1) parts.push("1 window");
        else if (entry.count > 1) parts.push(entry.count + " windows");
        else parts.push("empty");
        if (entry.activeHere) parts.push("active");
        else if (entry.activeOther) parts.push("active on another monitor");
        if (entry.urgent) parts.push("urgent");
        return parts.join(", ");
    }

    HoverHandler {
        id: groupHover
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            if (Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y))
                return;
            root._wheelAccum += event.angleDelta.y;
            if (root._wheelAccum <= -120) {
                root._wheelAccum = 0;
                root.stepWorkspace(1);
            } else if (root._wheelAccum >= 120) {
                root._wheelAccum = 0;
                root.stepWorkspace(-1);
            }
            event.accepted = true;
        }
    }

    Row {
        id: row
        anchors.fill: parent
        spacing: 0

        Repeater {
            model: root.cells
            delegate: Item {
                id: cell
                required property var modelData
                readonly property string mark: modelData.urgent ? "urgent"
                    : modelData.activeHere ? "activeHere"
                    : modelData.activeOther ? "activeOther"
                    : modelData.count > 0 ? "occupied"
                    : "empty"

                width: root.cellW
                height: root.cellH

                Accessible.role: Accessible.Button
                Accessible.name: root.cellAccessibleName(modelData)
                Accessible.onPressAction: root.focusWorkspace(modelData)

                // Urgent "!" text (no pulsing)
                Text {
                    anchors.centerIn: parent
                    visible: !root.hovered && cell.mark === "urgent"
                    text: "!"
                    textFormat: Text.PlainText
                    color: Theme.color.warningText
                    font.family: Theme.font.mono
                    font.pixelSize: Theme.fontSizes.mono.body ?? 12
                    font.weight: Font.Bold
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                // Hover number (same 20 px cell width, zero shift)
                Text {
                    anchors.centerIn: parent
                    visible: root.hovered
                    text: String(cell.modelData.id)
                    textFormat: Text.PlainText
                    color: cell.mark === "urgent" ? Theme.color.warningText
                        : cell.mark === "activeHere" ? Theme.color.accentText
                        : cell.mark === "activeOther" ? Theme.color.text
                        : cell.mark === "occupied" ? Theme.color.textSecondary
                        : Theme.color.textMuted
                    font.family: Theme.font.mono
                    font.pixelSize: root.wm.hoverNumberSize ?? 10
                    font.features: ({ "tnum": 1 })
                    lineHeight: 1.0
                    renderType: Text.NativeRendering
                }

                // Dots style marks
                Row {
                    anchors.centerIn: parent
                    visible: !root.hovered && cell.mark !== "urgent" && Theme.style === "dots"
                    spacing: root.wm.dots?.activeDotGap ?? 2

                    Repeater {
                        model: cell.mark === "activeHere" ? 3
                            : cell.mark === "activeOther" ? 2
                            : 1
                        Rectangle {
                            readonly property real d: cell.mark === "occupied"
                                ? (root.wm.dots?.occupiedSize ?? 6)
                                : (root.wm.dots?.emptySize ?? 3)
                            width: d
                            height: d
                            radius: d / 2
                            color: cell.mark === "activeHere" ? Theme.color.accent
                                : cell.mark === "activeOther" ? Theme.color.text
                                : cell.mark === "occupied" ? Theme.color.textSecondary
                                : Theme.color.textMuted

                            Behavior on width { NumberAnimation { duration: root.shapeMs } }
                            Behavior on height { NumberAnimation { duration: root.shapeMs } }
                            Behavior on color { ColorAnimation { duration: root.colorMs } }
                        }
                    }
                }

                // Segmented style marks
                Rectangle {
                    anchors.centerIn: parent
                    visible: !root.hovered && cell.mark !== "urgent" && Theme.style === "segmented"
                    width: (cell.mark === "activeHere" || cell.mark === "activeOther")
                        ? (root.wm.segmented?.activeWidth ?? 12)
                        : (root.wm.segmented?.emptyWidth ?? 4)
                    height: cell.mark === "empty"
                        ? (root.wm.segmented?.emptyHeight ?? 2)
                        : (root.wm.segmented?.occupiedHeight ?? 8)
                    radius: root.wm.segmented?.radius ?? 1
                    color: cell.mark === "activeOther" ? "transparent"
                        : cell.mark === "activeHere" ? Theme.color.accent
                        : cell.mark === "occupied" ? Theme.color.textSecondary
                        : Theme.color.textMuted
                    border.width: cell.mark === "activeOther" ? (root.wm.outlineWidth ?? 1.5) : 0
                    border.color: Theme.color.text

                    Behavior on width { NumberAnimation { duration: root.shapeMs } }
                    Behavior on height { NumberAnimation { duration: root.shapeMs } }
                    Behavior on color { ColorAnimation { duration: root.colorMs } }
                }

                // Level style marks
                Rectangle {
                    anchors.centerIn: parent
                    visible: !root.hovered && cell.mark !== "urgent" && Theme.style === "level"
                    width: (cell.mark === "activeHere" || cell.mark === "activeOther")
                        ? (root.wm.level?.activeWidth ?? 14)
                        : cell.mark === "occupied" ? (root.wm.level?.occupiedSize ?? 6)
                        : (root.wm.level?.emptySize ?? 4)
                    height: (cell.mark === "activeHere" || cell.mark === "activeOther")
                        ? (root.wm.level?.activeHeight ?? 6)
                        : cell.mark === "occupied" ? (root.wm.level?.occupiedSize ?? 6)
                        : (root.wm.level?.emptySize ?? 4)
                    radius: height / 2
                    color: cell.mark === "activeOther" ? "transparent"
                        : cell.mark === "activeHere" ? Theme.color.accent
                        : cell.mark === "occupied" ? Theme.color.textSecondary
                        : Theme.color.textMuted
                    border.width: cell.mark === "activeOther" ? (root.wm.outlineWidth ?? 1.5) : 0
                    border.color: Theme.color.text

                    Behavior on width { NumberAnimation { duration: root.shapeMs } }
                    Behavior on height { NumberAnimation { duration: root.shapeMs } }
                    Behavior on color { ColorAnimation { duration: root.colorMs } }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ev => {
                        if (ev.button === Qt.RightButton)
                            root.openContextMenu(cell, cell.modelData, ev.x, ev.y);
                        else
                            root.focusWorkspace(cell.modelData);
                    }
                }
            }
        }
    }
}
