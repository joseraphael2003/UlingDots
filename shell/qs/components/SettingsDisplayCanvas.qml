import QtQuick
import QtQuick.Layouts
import qs.services

// The screen arrangement: screens to scale in a well, off and mirrored ones in a strip below.
// Also holds the layout geometry; coordinates are logical pixels, rects are { name, x, y, w, h }.
ColumnLayout {
    id: root

    required property var names // every connected output
    required property var placed // name -> { x, y, w, h, detail } for screens in the layout
    required property var parked // name -> status text for the others
    required property string primary
    required property string selectedName
    required property bool editable
    signal picked(string name)
    signal moved(string name, real x, real y)

    readonly property var metrics: Theme.component.settings ?? ({})
    readonly property real pad: metrics.canvasPad ?? 16
    readonly property var rects: names.filter(name => placed[name])
        .map(name => Object.assign({ name }, placed[name]))
    // Bounding box of the layout. It only changes on a committed move, so a drag keeps its scale.
    readonly property var bounds: {
        if (rects.length === 0)
            return { x: 0, y: 0, w: 1, h: 1, widest: 0 };
        const left = Math.min(...rects.map(r => r.x));
        const top = Math.min(...rects.map(r => r.y));
        return {
            x: left, y: top,
            w: Math.max(...rects.map(r => r.x + r.w)) - left,
            h: Math.max(...rects.map(r => r.y + r.h)) - top,
            widest: Math.max(...rects.map(r => r.w))
        };
    }
    // Room for one more screen width, so there is somewhere to drag to.
    readonly property real zoom: Math.max(0.001, Math.min((well.width - 2 * pad) / (bounds.w + bounds.widest),
        (well.height - 2 * pad) / bounds.h))
    readonly property real originX: (well.width - bounds.w * zoom) / 2 - bounds.x * zoom
    readonly property real originY: (well.height - bounds.h * zoom) / 2 - bounds.y * zoom

    // Every position where `rect` shares at least a quarter of the shorter edge with one of `others`
    // (a corner contact would be of no use to the pointer) and overlaps none: the aligned ones, plus `wantX`/`wantY` slid along each edge when given.
    function positions(rect, others, wantX, wantY) {
        const found = [];
        const add = (x, y) => {
            if (!others.some(o => x < o.x + o.w && x + rect.w > o.x && y < o.y + o.h && y + rect.h > o.y))
                found.push({ x, y });
        };
        const along = (edge, axis, size, want) => {
            const shared = Math.ceil(Math.min(rect[size], edge[size]) / 4);
            const low = edge[axis] - rect[size] + shared;
            const high = edge[axis] + edge[size] - shared;
            const values = [];
            for (const o of others)
                values.push(o[axis], o[axis] + o[size] - rect[size], o[axis] - rect[size], o[axis] + o[size]);
            const list = values.filter(v => v >= low && v <= high);
            if (want !== undefined)
                list.push(Math.max(low, Math.min(high, Math.round(want))));
            return list;
        };
        for (const edge of others) {
            for (const y of along(edge, "y", "h", wantY)) {
                add(edge.x - rect.w, y);
                add(edge.x + edge.w, y);
            }
            for (const x of along(edge, "x", "w", wantX)) {
                add(x, edge.y - rect.h);
                add(x, edge.y + edge.h);
            }
        }
        return found;
    }

    // The valid position nearest to (x, y).
    function place(rect, others, x, y) {
        const distance = p => (p.x - x) * (p.x - x) + (p.y - y) * (p.y - y);
        return positions(rect, others, x, y)
            .reduce((best, p) => !best || distance(p) < distance(best) ? p : best, null) ?? { x, y };
    }

    // Keeps the first rect where it is and moves each following one as little as needed.
    function pack(list) {
        const done = [];
        for (const rect of list)
            done.push(done.length ? Object.assign({}, rect, place(rect, done, rect.x, rect.y)) : rect);
        return done;
    }

    // Top-left of the layout becomes 0x0.
    function normalise(list) {
        const left = Math.min(...list.map(r => r.x));
        const top = Math.min(...list.map(r => r.y));
        return list.map(r => Object.assign({}, r, { x: r.x - left, y: r.y - top }));
    }

    // Aligns the edges of a dragged rect with other screens' edges within the snap distance.
    function snap(rect, x, y) {
        const reach = (metrics.canvasSnap ?? 8) / zoom;
        const others = rects.filter(r => r.name !== rect.name);
        const nearest = (value, targets) => targets.reduce((best, t) =>
            Math.abs(t - value) <= reach && (best === value || Math.abs(t - value) < Math.abs(best - value)) ? t : best, value);
        return {
            x: Math.round(nearest(x, [].concat(...others.map(o => [o.x, o.x + o.w - rect.w, o.x - rect.w, o.x + o.w])))),
            y: Math.round(nearest(y, [].concat(...others.map(o => [o.y, o.y + o.h - rect.h, o.y - rect.h, o.y + o.h]))))
        };
    }

    // Arrow keys: the next valid edge in that direction, staying level when possible.
    function step(name, dx, dy) {
        const rect = rects.find(r => r.name === name);
        if (!editable || !rect)
            return;
        const axis = dx ? "x" : "y";
        const cross = dx ? "y" : "x";
        const sign = dx || dy;
        const rank = p => [p[cross] === rect[cross] ? 0 : 1, (p[axis] - rect[axis]) * sign, Math.abs(p[cross] - rect[cross])];
        const next = positions(rect, rects.filter(r => r.name !== name))
            .filter(p => (p[axis] - rect[axis]) * sign > 0)
            .sort((a, b) => {
                const first = rank(a), second = rank(b);
                return first[0] - second[0] || first[1] - second[1] || first[2] - second[2];
            })[0];
        if (next)
            moved(name, next.x, next.y);
    }

    spacing: metrics.controlGap ?? 8

    Rectangle {
        id: well
        Layout.fillWidth: true
        implicitHeight: root.metrics.canvasHeight ?? 220
        radius: Theme.radius.tile ?? 12
        color: Theme.color.well
        border.width: Theme.hairlineWidth
        border.color: Theme.color.divider
        clip: true

        Repeater {
            // A count, not the list: delegates and keyboard focus survive every layout edit.
            model: root.names.length
            delegate: Item {
                id: screen
                required property int index
                readonly property string name: root.names[index] ?? ""
                readonly property var rect: root.placed[name] ? Object.assign({ name }, root.placed[name]) : null
                readonly property bool selected: name === root.selectedName
                property var dragAt: null
                property point grab

                visible: rect !== null
                x: root.originX + (dragAt?.x ?? rect?.x ?? 0) * root.zoom
                y: root.originY + (dragAt?.y ?? rect?.y ?? 0) * root.zoom
                z: dragAt ? 2 : activeFocus ? 1 : 0
                width: (rect?.w ?? 0) * root.zoom
                height: (rect?.h ?? 0) * root.zoom
                activeFocusOnTab: visible

                Accessible.role: Accessible.Button
                Accessible.name: `${name}, ${rect?.detail ?? ""}${name === root.primary ? ", primary" : ""}`
                Accessible.description: "Arrow keys move the screen"
                Accessible.selected: selected
                Accessible.onPressAction: root.picked(name)

                onActiveFocusChanged: {
                    if (activeFocus)
                        root.picked(name);
                }
                Keys.onLeftPressed: root.step(name, -1, 0)
                Keys.onRightPressed: root.step(name, 1, 0)
                Keys.onUpPressed: root.step(name, 0, -1)
                Keys.onDownPressed: root.step(name, 0, 1)
                Keys.onSpacePressed: root.picked(name)
                Keys.onReturnPressed: root.picked(name)
                Keys.onEnterPressed: root.picked(name)

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radius.keycap ?? 5
                    color: Theme.color.tile
                    border.width: Theme.hairlineWidth
                    border.color: screen.selected ? Theme.color.accent : Theme.color.hairlineFocus
                    clip: true

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 2 * (root.metrics.navGap ?? 4)

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: screen.name
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.body ?? 12
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            text: screen.rect?.detail ?? ""
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            visible: screen.name === root.primary
                            text: "Primary"
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        }
                    }
                }

                // Focus ring, apart from the selection border.
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -(root.metrics.navItemGap ?? 2)
                    visible: screen.activeFocus
                    radius: Theme.radius.control ?? 8
                    color: "transparent"
                    border.width: Theme.hairlineWidth
                    border.color: Theme.color.text
                }

                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    cursorShape: !root.editable ? Qt.PointingHandCursor : pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: mouse => {
                        screen.grab = mapToItem(well, mouse.x, mouse.y);
                        screen.forceActiveFocus(Qt.MouseFocusReason);
                        root.picked(screen.name);
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || !root.editable)
                            return;
                        const at = mapToItem(well, mouse.x, mouse.y);
                        const dx = at.x - screen.grab.x, dy = at.y - screen.grab.y;
                        if (screen.dragAt || Math.abs(dx) + Math.abs(dy) >= Qt.styleHints.startDragDistance)
                            screen.dragAt = root.snap(screen.rect, screen.rect.x + dx / root.zoom, screen.rect.y + dy / root.zoom);
                    }
                    onReleased: {
                        const at = screen.dragAt;
                        screen.dragAt = null;
                        if (at)
                            root.moved(screen.name, at.x, at.y);
                    }
                    onCanceled: screen.dragAt = null
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: Object.keys(root.parked).length > 0
        spacing: root.metrics.controlGap ?? 8

        Text {
            // Mirrored screens wait here too; they are not placed on their own.
            text: Object.values(root.parked).includes("Off") ? "OFF" : "MIRRORED"
            color: Theme.color.textMuted
            font.family: Theme.font.mono
            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
        }

        Flow {
            Layout.fillWidth: true
            spacing: root.metrics.controlGap ?? 8

            Repeater {
                model: root.names.length
                delegate: SettingsAction {
                    required property int index
                    readonly property string name: root.names[index] ?? ""
                    visible: root.parked[name] !== undefined
                    text: `${name} · ${root.parked[name] ?? ""}`
                    border.color: activeFocus ? Theme.color.text
                        : name === root.selectedName ? Theme.color.accent : Theme.color.hairline
                    Accessible.selected: name === root.selectedName
                    onClicked: root.picked(name)
                }
            }
        }
    }
}
