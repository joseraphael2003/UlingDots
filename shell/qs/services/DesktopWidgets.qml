pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// Desktop widgets: which are on each screen, on which cells, and whether they can be seen.
// The saved layouts live in Settings; this maps them to pixels and is the only place that edits them.
//
//   sizes[type]                               sizes a type offers, e.g. ["2x1", "2x2"]
//   shownOn(screen)                           widgets to draw: [{ type, size, col, row, x, y, width, height }]
//   grid(screen), rectFor(screen, entry)      cell grid and pixel rect
//   freeCell(screen, size, ignoreType)        first free { col, row }, or null
//   canPlace(screen, type, size, col, row)    true if the cells are free and inside the grid
//   place(screen, type, size, col, row)       add or move; false if the cells are taken or outside
//   resize(screen, type, size)                same place, or nearest free cell; false if no room
//   addWidget(screen, type, size)             add at the first free cell; false if no room
//   remove(screen, type)
//   clearScreen(screen)
//   suggestedLayout(screen), applySuggestedLayout(screen)
//   isLive(screen, widget)                    on show and not fully behind one window
//   editing, editScreen, startEdit(name), stopEdit(), toggleEdit(name), focusEditScreen(name)
//
// Cell positions in shownOn() may differ from the saved ones when a screen is too small.
Singleton {
    id: root

    readonly property var tokens: Theme.component.desktopWidgets ?? ({})
    readonly property int cell: tokens.cell ?? 144
    readonly property int gap: tokens.gap ?? 12
    readonly property int marginTop: tokens.marginTop ?? 42
    readonly property int marginSide: tokens.marginSide ?? 16

    readonly property var widgetTypes: ["clock", "weather", "agenda", "media", "focus", "usage", "system"]
    readonly property var _labels: ({
        clock: "Clock",
        weather: "Weather",
        agenda: "Agenda",
        media: "Media",
        focus: "Focus",
        usage: "AI usage",
        system: "System monitor"
    })

    property bool editing: false
    property string editScreen: ""
    property var _beforeEdit: null
    readonly property QtObject editHandle: QtObject {
        readonly property bool shown: root.editing
        function open() { root.startEdit(""); }
        function close() { root.stopEdit(); }
        function toggle() { root.toggleEdit(""); }
    }

    readonly property bool enabled: Settings.desktopWidgetsEnabled
    readonly property var sizes: Settings.desktopWidgetSizes
    // Same outputs as Config.resolvedPrimaryScreen: Hyprland's invisible stand-ins do not count.
    readonly property var screens: Quickshell.screens
        .filter(s => s.name !== "FALLBACK" && !s.name.startsWith("HEADLESS-"))
    readonly property string _dockScreen: Settings.widgetEnabled("dock") ? (Config.widgetScreenObject("dock")?.name ?? "") : ""

    onScreensChanged: {
        if (editing && editScreen.length > 0 && !screens.some(s => s.name === editScreen))
            stopEdit();
    }

    // Output name -> widgets to draw.
    readonly property var _shown: {
        const out = {};
        for (const screen of screens)
            out[screen.name] = enabled ? _arrange(screen, layout(screen)) : [];
        return out;
    }

    function widgetLabel(type) {
        return _labels[type] ?? type;
    }

    function startEdit(screenName) {
        const candidate = screenName && screens.some(s => s.name === screenName) ? screenName : "";
        const focused = Hyprland.focusedMonitor?.name ?? "";
        const fallback = screens.some(s => s.name === focused) ? focused : (screens[0]?.name ?? "");
        const target = candidate || fallback;
        if (!target)
            return false;
        if (_beforeEdit)
            _beforeEdit();
        if (!Settings.desktopWidgetsEnabled)
            Settings.set("desktopWidgets.enabled", true);
        editScreen = target;
        editing = true;
        return true;
    }

    function stopEdit() {
        editing = false;
        editScreen = "";
    }

    function toggleEdit(screenName) {
        if (editing)
            stopEdit();
        else
            startEdit(screenName ?? "");
    }

    function focusEditScreen(screenName) {
        if (editing && screenName && screens.some(s => s.name === screenName))
            editScreen = screenName;
    }

    // The laptop panel has a layout of its own for when it is the only screen.
    function layoutKey(screen) {
        return screens.length === 1 && screen.name === Settings.builtInOutput ? screen.name + "+solo" : screen.name;
    }

    function layout(screen) {
        return Settings.desktopWidgetLayouts[layoutKey(screen)] ?? [];
    }

    function shownOn(screen) {
        return _shown[screen?.name ?? ""] ?? [];
    }

    function grid(screen) {
        const bottom = screen.name === _dockScreen ? (tokens.marginBottomDock ?? 80) : (tokens.marginBottom ?? 16);
        return {
            cols: Math.max(0, Math.floor((screen.width - marginSide * 2 + gap) / (cell + gap))),
            rows: Math.max(0, Math.floor((screen.height - marginTop - bottom + gap) / (cell + gap)))
        };
    }

    function _span(size) {
        const parts = size.split("x");
        return { cols: Number(parts[0]), rows: Number(parts[1]) };
    }

    // Top-left aligned cells, so the pixel position does not depend on the screen.
    function rectFor(screen, entry) {
        const span = _span(entry.size);
        return Qt.rect(marginSide + entry.col * (cell + gap), marginTop + entry.row * (cell + gap),
            span.cols * (cell + gap) - gap, span.rows * (cell + gap) - gap);
    }

    function _fits(area, size, col, row, taken) {
        const span = _span(size);
        if (col < 0 || row < 0 || col + span.cols > area.cols || row + span.rows > area.rows)
            return false;
        return !taken.some(other => {
            const o = _span(other.size);
            return col < other.col + o.cols && other.col < col + span.cols
                && row < other.row + o.rows && other.row < row + span.rows;
        });
    }

    // Free cell closest to (col, row), or null. Column by column from the left on a tie.
    function _nearest(area, size, col, row, taken) {
        let best = null;
        let bestDistance = Infinity;
        for (let c = 0; c < area.cols; ++c) {
            for (let r = 0; r < area.rows; ++r) {
                const distance = (c - col) * (c - col) + (r - row) * (r - row);
                if (distance < bestDistance && _fits(area, size, c, r, taken)) {
                    best = { col: c, row: r };
                    bestDistance = distance;
                }
            }
        }
        return best;
    }

    // Cell for the System monitor's corner and offsets from before the grid.
    function _cellFromCorner(screen, entry) {
        const width = Theme.component.sysMonitor?.width ?? 608;
        const height = Theme.component.sysMonitor?.heightDocked ?? 800;
        const x = entry.corner.endsWith("-left") ? entry.offsetX : screen.width - width - marginSide * 2 - entry.offsetX;
        const y = entry.corner.startsWith("top-") ? entry.offsetY : screen.height - height - marginSide - marginTop - entry.offsetY;
        const area = grid(screen);
        const span = _span(entry.size);
        const clamp = (value, max) => Math.max(0, Math.min(Math.round(value / (cell + gap)), max));
        return { col: clamp(x, area.cols - span.cols), row: clamp(y, area.rows - span.rows) };
    }

    // Widgets that fit where they were saved keep their cells; the others take the nearest free
    // ones, or are left out if there are none.
    function _arrange(screen, entries) {
        const area = grid(screen);
        const placed = [];
        const displaced = [];
        for (const entry of entries) {
            const at = entry.col === undefined ? _cellFromCorner(screen, entry) : entry;
            const widget = { type: entry.type, size: entry.size, col: at.col, row: at.row };
            (_fits(area, widget.size, widget.col, widget.row, placed) ? placed : displaced).push(widget);
        }
        for (const widget of displaced) {
            const at = _nearest(area, widget.size, widget.col, widget.row, placed);
            if (at)
                placed.push(Object.assign(widget, at));
        }
        for (const widget of placed) {
            const rect = rectFor(screen, widget);
            Object.assign(widget, { x: rect.x, y: rect.y, width: rect.width, height: rect.height });
        }
        return placed;
    }

    function _othersOn(screen, type) {
        return _arrange(screen, layout(screen)).filter(widget => widget.type !== type);
    }

    function freeCell(screen, size, ignoreType) {
        return _nearest(grid(screen), size, 0, 0, _othersOn(screen, ignoreType ?? ""));
    }

    function canPlace(screen, type, size, col, row) {
        return !!screen && !!sizes[type]?.includes(size) && _fits(grid(screen), size, col, row, _othersOn(screen, type));
    }

    function _save(screen, entries) {
        return Settings.set("desktopWidgets.layouts",
            Object.assign({}, Settings.desktopWidgetLayouts, { [layoutKey(screen)]: entries }));
    }

    function place(screen, type, size, col, row) {
        if (!canPlace(screen, type, size, col, row))
            return false;
        const next = { type: type, size: size, col: col, row: row };
        const entries = layout(screen);
        return _save(screen, entries.some(entry => entry.type === type)
            ? entries.map(entry => entry.type === type ? next : entry)
            : entries.concat([next]));
    }

    function resize(screen, type, size) {
        if (!screen || !sizes[type]?.includes(size))
            return false;
        const widget = _arrange(screen, layout(screen)).find(item => item.type === type);
        if (!widget)
            return false;
        if (place(screen, type, size, widget.col, widget.row))
            return true;
        const fallback = _nearest(grid(screen), size, widget.col, widget.row, _othersOn(screen, type));
        return !!fallback && place(screen, type, size, fallback.col, fallback.row);
    }

    function addWidget(screen, type, size) {
        if (!screen || !sizes[type])
            return false;
        const chosen = size && sizes[type].includes(size) ? size : sizes[type][0];
        const cellAt = freeCell(screen, chosen, type);
        return !!cellAt && place(screen, type, chosen, cellAt.col, cellAt.row);
    }

    function remove(screen, type) {
        return _save(screen, layout(screen).filter(entry => entry.type !== type));
    }

    function clearScreen(screen) {
        return _save(screen, []);
    }

    function suggestedLayout(screen) {
        if (!screen)
            return [];
        const area = grid(screen);
        const isSolo = screens.length === 1 && screen.name === Settings.builtInOutput;
        const desired = area.cols >= 16 && area.rows >= 8
            ? [
                { type: "clock", size: "2x2", col: 0, row: 0 },
                { type: "agenda", size: "2x2", col: 0, row: 2 },
                { type: "weather", size: "2x1", col: 0, row: 4 },
                { type: "usage", size: "2x1", col: 14, row: 0 },
                { type: "focus", size: "2x1", col: 14, row: 1 }
            ]
            : (area.cols >= 12 && area.rows >= 6 && !isSolo)
                ? [
                    { type: "system", size: "4x6", col: 0, row: 0 },
                    { type: "clock", size: "2x1", col: 10, row: 0 },
                    { type: "weather", size: "2x1", col: 10, row: 1 }
                ]
                : [
                    { type: "clock", size: "2x1", col: 0, row: 0 },
                    { type: "weather", size: "2x1", col: 0, row: 1 },
                    { type: "agenda", size: "2x2", col: 0, row: 2 }
                ];
        const placed = [];
        for (const item of desired) {
            if (_fits(area, item.size, item.col, item.row, placed)) {
                placed.push(item);
            } else {
                const at = _nearest(area, item.size, 0, 0, placed);
                if (at)
                    placed.push({ type: item.type, size: item.size, col: at.col, row: at.row });
            }
        }
        return placed;
    }

    function applySuggestedLayout(screen) {
        if (!screen)
            return false;
        return _save(screen, suggestedLayout(screen));
    }

    // Windows.rects are window contents; the title bar sits above them.
    function isLive(screen, widget) {
        if (!enabled || editing || Windows.fullscreenScreens.includes(screen.name))
            return false;
        const bar = SettingsSystem.windowMetrics?.barHeight ?? (Theme.component.settings?.titleBarHeight ?? 30);
        return !Windows.rects.some(r => r.screen === screen.name && r.x <= widget.x && r.y - bar <= widget.y
            && r.x + r.w >= widget.x + widget.width && r.y + r.h >= widget.y + widget.height);
    }

    function _anyLive(type) {
        return screens.some(screen => shownOn(screen).some(widget => widget.type === type && isLive(screen, widget)));
    }

    // Costly sources only run while a widget showing them can be seen.
    Binding { target: SysStats; property: "widgetVisible"; value: root._anyLive("system") }
    Binding { target: Media; property: "widgetVisible"; value: root._anyLive("media") }
    Binding { target: AiUsage; property: "widgetVisible"; value: root._anyLive("usage") }

    // Give entries from before the grid their cell as soon as their screen is there.
    readonly property var _uncelled: Settings.ready && Theme.ready
        ? screens.filter(screen => layout(screen).some(entry => entry.col === undefined)) : []
    on_UncelledChanged: Qt.callLater(_saveCells)

    function _saveCells() {
        for (const screen of _uncelled) {
            _save(screen, layout(screen).map(entry => entry.col !== undefined ? entry
                : Object.assign({ type: entry.type, size: entry.size }, _cellFromCorner(screen, entry))));
        }
    }
}
