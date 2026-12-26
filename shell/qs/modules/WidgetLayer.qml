import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.services
import qs.components

// The desktop widgets of one screen.
// Normal mode: bottom layer, no keyboard, clicks pass through outside inputItems.
// Edit mode: overlay layer over the modal scrim with a cell grid, drag/resize/add/remove controls,
// and Exclusive keyboard only on DesktopWidgets.editScreen.
PanelWindow {
    id: root

    // The window's own `screen` changes with `visible`, which must not depend on it.
    required property ShellScreen output
    readonly property bool editing: DesktopWidgets.editing
    readonly property bool hasEditFocus: editing && DesktopWidgets.editScreen === output.name
    readonly property var widgets: DesktopWidgets.shownOn(output)
    readonly property var gridArea: DesktopWidgets.grid(output)
    readonly property int cellStep: DesktopWidgets.cell + DesktopWidgets.gap
    readonly property var missingTypes: DesktopWidgets.widgetTypes.filter(type =>
        !root.widgets.some(widget => widget.type === type))

    property string selectedType: ""
    property bool addMenuOpen: false
    property string _dragType: ""
    property string _dragSize: ""
    property int _dragCol: 0
    property int _dragRow: 0
    property bool _dragValid: true
    property string _statusType: ""
    property string _statusNote: ""
    property string _barNote: ""

    readonly property var _dragRect: _dragType.length > 0
        ? DesktopWidgets.rectFor(output, { size: _dragSize, col: _dragCol, row: _dragRow })
        : Qt.rect(0, 0, 0, 0)

    function _clearDrag() {
        _dragType = "";
        _dragSize = "";
        _dragValid = true;
    }

    function _showStatus(type, note) {
        _statusType = type;
        _statusNote = note;
        statusTimer.restart();
    }

    function _showBarNote(note) {
        _barNote = note;
        barNoteTimer.restart();
    }

    function _selectNext(delta) {
        if (root.widgets.length === 0) {
            selectedType = "";
            return;
        }
        const idx = root.widgets.findIndex(w => w.type === root.selectedType);
        const next = idx < 0 ? 0 : (idx + delta + root.widgets.length) % root.widgets.length;
        selectedType = root.widgets[next].type;
    }

    function _failNote(longForm) {
        if (Settings.loadError)
            return "Not saved";
        return longForm ? "No room on this screen" : "No room";
    }

    function _moveSelected(dc, dr) {
        if (!selectedType)
            return;
        const w = root.widgets.find(item => item.type === root.selectedType);
        if (!w)
            return;
        if (!DesktopWidgets.place(root.output, w.type, w.size, w.col + dc, w.row + dr))
            _showStatus(w.type, _failNote(false));
    }

    function _openWidgetMenu(widget, localX, localY) {
        if (!ShellRegistry.contextMenu || !widget)
            return;
        const label = DesktopWidgets.widgetLabel(widget.type);
        ShellRegistry.contextMenu.openAt(root.output, widget.x + localX, widget.y + localY, [
            {
                label: "Edit widgets",
                icon: "widgets",
                action: () => DesktopWidgets.startEdit(root.output.name)
            },
            { type: "separator" },
            {
                label: "Remove " + label,
                icon: "delete",
                action: () => DesktopWidgets.remove(root.output, widget.type)
            }
        ], label.toUpperCase());
    }

    onEditingChanged: {
        addMenuOpen = false;
        _clearDrag();
        _statusType = "";
        _statusNote = "";
        _barNote = "";
        if (editing) {
            if (selectedType.length === 0 || !widgets.some(w => w.type === selectedType))
                selectedType = widgets.length > 0 ? widgets[0].type : "";
            if (hasEditFocus)
                Qt.callLater(() => keyTrap.forceActiveFocus());
        } else {
            selectedType = "";
        }
    }

    onHasEditFocusChanged: {
        if (hasEditFocus)
            Qt.callLater(() => keyTrap.forceActiveFocus());
    }

    onWidgetsChanged: {
        if (selectedType.length > 0 && !widgets.some(w => w.type === selectedType))
            selectedType = widgets.length > 0 ? widgets[0].type : "";
        if (_dragType.length > 0 && !widgets.some(w => w.type === _dragType))
            _clearDrag();
    }

    Timer {
        id: statusTimer
        interval: 1600
        onTriggered: {
            root._statusType = "";
            root._statusNote = "";
        }
    }

    Timer {
        id: barNoteTimer
        interval: 1800
        onTriggered: root._barNote = ""
    }

    screen: output
    visible: root.editing || !Windows.fullscreenScreens.includes(output.name)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-widgets"
    WlrLayershell.layer: root.editing ? WlrLayer.Overlay : WlrLayer.Bottom
    WlrLayershell.keyboardFocus: root.hasEditFocus ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    Item {
        id: fullInputItem
        anchors.fill: parent
    }

    // A region does not notice when a parent of its item moves, so every layout change makes new ones.
    readonly property var _inputItems: {
        const out = [];
        for (let i = 0; i < repeater.count; ++i) {
            const tile = repeater.itemAt(i);
            if (tile)
                out.push(...tile.inputItems.map(item => ({ item: item, layout: root.widgets })));
        }
        return out;
    }
    Variants {
        id: inputRegions
        model: root.editing ? [] : root._inputItems
        Region {
            required property var modelData
            item: modelData.item
        }
    }
    Region {
        id: fullInputRegion
        item: fullInputItem
    }
    mask: root.editing ? fullInputRegion : normalInputRegion
    Region {
        id: normalInputRegion
        regions: inputRegions.instances
    }

    // Keyboard handler active on the focused edit screen.
    Item {
        id: keyTrap
        anchors.fill: parent
        focus: root.hasEditFocus

        Keys.onPressed: ev => {
            if (!root.editing)
                return;
            if (ev.key === Qt.Key_Escape) {
                if (root.addMenuOpen)
                    root.addMenuOpen = false;
                else
                    DesktopWidgets.stopEdit();
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Backtab) {
                root._selectNext(-1);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Tab) {
                root._selectNext(ev.modifiers & Qt.ShiftModifier ? -1 : 1);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Left) {
                root._moveSelected(-1, 0);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Right) {
                root._moveSelected(1, 0);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Up) {
                root._moveSelected(0, -1);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Down) {
                root._moveSelected(0, 1);
                ev.accepted = true;
            } else if (ev.key === Qt.Key_Delete || ev.key === Qt.Key_Backspace) {
                if (root.selectedType.length > 0) {
                    DesktopWidgets.remove(root.output, root.selectedType);
                    ev.accepted = true;
                }
            }
        }
    }

    // Dimmed modal scrim and empty-area click handler (edit mode only).
    Rectangle {
        id: editScrim
        anchors.fill: parent
        visible: root.editing
        color: Theme.c(Theme.elevation.modalScrim?.color ?? "rgba(0,0,0,0.36)")

        MouseArea {
            anchors.fill: parent
            onClicked: {
                root.addMenuOpen = false;
                DesktopWidgets.focusEditScreen(root.output.name);
            }
        }
    }

    // Faint cell grid (edit mode only).
    Repeater {
        model: root.editing ? (root.gridArea.cols * root.gridArea.rows) : 0

        delegate: Rectangle {
            required property int index
            readonly property int cellCol: index % Math.max(1, root.gridArea.cols)
            readonly property int cellRow: Math.floor(index / Math.max(1, root.gridArea.cols))

            x: DesktopWidgets.marginSide + cellCol * root.cellStep
            y: DesktopWidgets.marginTop + cellRow * root.cellStep
            width: DesktopWidgets.cell
            height: DesktopWidgets.cell
            radius: Theme.radius.outer ?? 20
            color: "transparent"
            border.width: Theme.hairlineWidth
            border.color: Theme.color.divider
        }
    }

    // Target cells outline while dragging a widget.
    Rectangle {
        id: dragTargetOutline
        z: 10
        visible: root.editing && root._dragType.length > 0
        x: root._dragRect.x
        y: root._dragRect.y
        width: root._dragRect.width
        height: root._dragRect.height
        radius: Theme.radius.outer ?? 20
        color: root._dragValid
            ? Theme.accentAlpha(Theme.component.snapPreview?.pickerFill ?? 0.25)
            : Qt.rgba(Theme.color.error.r, Theme.color.error.g, Theme.color.error.b, 0.14)
        border.width: Theme.component.snapPreview?.borderWidth ?? 2
        border.color: root._dragValid ? Theme.color.accent : Theme.color.error
    }

    Repeater {
        id: repeater
        // By type, so moving or resizing a widget keeps its face.
        model: ScriptModel { values: root.widgets.map(widget => widget.type) }

        Item {
            id: tile
            required property string modelData
            readonly property var widget: root.widgets.find(item => item.type === modelData) ?? null
            // Parts of a face that take clicks, when it is not all of it.
            readonly property var inputItems: face.item?.inputItems ?? [tile]

            x: widget?.x ?? 0
            y: widget?.y ?? 0
            width: widget?.width ?? 0
            height: widget?.height ?? 0

            Behavior on x {
                enabled: root.editing && !(Theme.reducedMotion)
                NumberAnimation { duration: Theme.motion.quick ?? 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curve("enter") }
            }
            Behavior on y {
                enabled: root.editing && !(Theme.reducedMotion)
                NumberAnimation { duration: Theme.motion.quick ?? 140; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curve("enter") }
            }

            Rectangle {
                anchors.fill: parent
                visible: face.status === Loader.Error
                radius: Theme.radius.outer ?? 20
                color: Theme.color.surface
                border.width: Theme.hairlineWidth
                border.color: Theme.color.hairline
            }

            Loader {
                id: face
                anchors.fill: parent
                opacity: root.editing ? (Theme.component.desktopWidgets?.editFaceOpacity ?? 0.4) : 1.0
                source: Qt.resolvedUrl(`../components/Widget${tile.modelData[0].toUpperCase()}${tile.modelData.slice(1)}.qml`)
            }
            Binding { target: face.item; when: face.item !== null; property: "size"; value: tile.widget?.size ?? "" }
            Binding {
                target: face.item
                when: face.item !== null
                property: "live"
                value: root.visible && tile.widget !== null && DesktopWidgets.isLive(root.output, tile.widget)
            }

            TapHandler {
                enabled: !root.editing
                acceptedButtons: Qt.RightButton
                gesturePolicy: TapHandler.WithinBounds
                onTapped: eventPoint => root._openWidgetMenu(tile.widget, eventPoint.position.x, eventPoint.position.y)
            }

            Loader {
                anchors.fill: parent
                z: 5
                active: root.editing && tile.widget !== null
                sourceComponent: WidgetEditFrame {
                    widgetType: tile.modelData
                    widgetLabel: DesktopWidgets.widgetLabel(tile.modelData)
                    widgetSize: tile.widget?.size ?? ""
                    col: tile.widget?.col ?? 0
                    row: tile.widget?.row ?? 0
                    cellStep: root.cellStep
                    allowedSizes: DesktopWidgets.sizes[tile.modelData] ?? []
                    selected: root.hasEditFocus && root.selectedType === tile.modelData
                    faceMissing: face.status === Loader.Error
                    statusNote: root._statusType === tile.modelData ? root._statusNote : ""

                    onActivated: {
                        DesktopWidgets.focusEditScreen(root.output.name);
                        root.selectedType = tile.modelData;
                        root.addMenuOpen = false;
                    }
                    onDragStarted: {
                        root._dragType = tile.modelData;
                        root._dragSize = tile.widget?.size ?? "";
                        root._dragCol = tile.widget?.col ?? 0;
                        root._dragRow = tile.widget?.row ?? 0;
                        root._dragValid = true;
                    }
                    onDragMoved: (targetCol, targetRow) => {
                        root._dragCol = targetCol;
                        root._dragRow = targetRow;
                        root._dragValid = DesktopWidgets.canPlace(
                            root.output, tile.modelData, root._dragSize, targetCol, targetRow);
                    }
                    onDragFinished: (targetCol, targetRow) => {
                        const size = root._dragSize;
                        root._clearDrag();
                        if (tile.widget && (targetCol !== tile.widget.col || targetRow !== tile.widget.row)) {
                            if (!DesktopWidgets.place(root.output, tile.modelData, size, targetCol, targetRow))
                                root._showStatus(tile.modelData, root._failNote(false));
                        }
                    }
                    onDragCancelled: root._clearDrag()
                    onResizeRequested: nextSize => {
                        if (!DesktopWidgets.resize(root.output, tile.modelData, nextSize))
                            root._showStatus(tile.modelData, root._failNote(false));
                    }
                    onRemoveRequested: DesktopWidgets.remove(root.output, tile.modelData)
                }
            }
        }
    }

    // Top-centre editing pill with Add and Done actions (edit mode only).
    Rectangle {
        id: editBar
        z: 20
        visible: root.editing
        anchors.horizontalCenter: parent.horizontalCenter
        y: DesktopWidgets.marginTop + (Theme.space.unit ?? 4) * 2
        height: (Theme.component.button?.height ?? 28) + (Theme.space.unit ?? 4) * 2
        width: editBarRow.implicitWidth + (Theme.space.unit ?? 4) * 4
        radius: Theme.radius.pill ?? 999
        color: Theme.color.surface
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairlineFocus

        RowLayout {
            id: editBarRow
            anchors.centerIn: parent
            spacing: (Theme.space.unit ?? 4) * 2

            LedDot {
                visible: root._barNote.length === 0
                active: root.hasEditFocus
            }

            Icon {
                visible: root._barNote.length > 0
                name: "error"
                size: Theme.iconSizes.menu ?? 16
                color: Theme.color.error
            }

            Text {
                text: root._barNote.length > 0 ? root._barNote : "Editing widgets"
                textFormat: Text.PlainText
                color: root._barNote.length > 0 ? Theme.color.error : Theme.color.text
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                font.weight: Font.Medium
            }

            PillButton {
                visible: root.missingTypes.length > 0
                pill: true
                text: "Add"
                onClicked: {
                    DesktopWidgets.focusEditScreen(root.output.name);
                    root.addMenuOpen = !root.addMenuOpen;
                }
            }

            PillButton {
                pill: true
                variant: "primary"
                text: "Done"
                onClicked: DesktopWidgets.stopEdit()
            }
        }
    }

    // Dropdown listing widget types not yet on this screen.
    Rectangle {
        id: addDropdown
        z: 21
        visible: root.editing && root.addMenuOpen && root.missingTypes.length > 0
        anchors.horizontalCenter: editBar.horizontalCenter
        anchors.top: editBar.bottom
        anchors.topMargin: (Theme.space.unit ?? 4) * 2
        width: Math.max(Theme.component.dockMenu?.width ?? 236, addCol.implicitWidth + (Theme.component.dockMenu?.pad ?? 6) * 2)
        height: addCol.implicitHeight + (Theme.component.dockMenu?.pad ?? 6) * 2
        radius: Theme.radius.control ?? 8
        color: Theme.color.surface
        border.width: Theme.hairlineWidth
        border.color: Theme.color.hairlineFocus

        ColumnLayout {
            id: addCol
            anchors.fill: parent
            anchors.margins: Theme.component.dockMenu?.pad ?? 6
            spacing: Theme.component.dockMenu?.itemGap ?? 2

            Repeater {
                model: root.missingTypes

                delegate: Rectangle {
                    id: addRow
                    required property string modelData
                    readonly property string defaultSize: (DesktopWidgets.sizes[modelData] ?? [""])[0]

                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.component.dockMenu?.itemHeight ?? 30
                    radius: Theme.component.controlCenter?.segRadius ?? 6
                    color: addArea.containsMouse ? Theme.color.hover : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.component.dockMenu?.itemPadX ?? 10
                        anchors.rightMargin: Theme.component.dockMenu?.itemPadX ?? 10
                        spacing: (Theme.space.unit ?? 4) * 2

                        Text {
                            Layout.fillWidth: true
                            text: DesktopWidgets.widgetLabel(addRow.modelData)
                            textFormat: Text.PlainText
                            color: Theme.color.text
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                        }

                        Text {
                            text: addRow.defaultSize.replace("x", "×")
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                        }
                    }

                    MouseArea {
                        id: addArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.addMenuOpen = false;
                            if (!DesktopWidgets.addWidget(root.output, addRow.modelData, addRow.defaultSize))
                                root._showBarNote(root._failNote(true));
                            else
                                root.selectedType = addRow.modelData;
                        }
                    }
                }
            }
        }
    }
}
