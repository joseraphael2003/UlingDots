import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.services
import qs.components

// Centered 720 px Runner-style clipboard picker backed by cliphist.
// Loads list & decodes thumbnails/text lazily only while shown.
PanelWindow {
    id: root

    property bool shown: false
    property string searchQuery: ""
    property int cursorIndex: 0
    property bool confirmClear: false

    readonly property real panelWidth: Theme.component.clipboard?.width ?? 720
    readonly property real listWidth: Theme.component.clipboard?.listWidth ?? 380
    readonly property real previewWidth: Theme.component.clipboard?.previewWidth ?? 340
    readonly property real capsuleHeight: Theme.component.clipboard?.capsuleHeight ?? 56
    readonly property real capsulePadX: Theme.component.clipboard?.capsulePadX ?? 18
    readonly property real bodyHeight: Theme.component.clipboard?.bodyHeight ?? 380
    readonly property real rowHeight: Theme.component.clipboard?.rowHeight ?? 42
    readonly property real imageRowHeight: Theme.component.clipboard?.imageRowHeight ?? 52
    readonly property real thumbSize: Theme.component.clipboard?.thumbSize ?? 36
    readonly property real footerHeight: Theme.component.clipboard?.footerHeight ?? 38
    readonly property real footerPadX: Theme.component.clipboard?.footerPadX ?? 14
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property real dpr: Math.max(1, root.screen?.devicePixelRatio ?? 1)

    readonly property var filteredEntries: {
        const all = ClipboardService.entries ?? [];
        const q = searchQuery.trim().toLowerCase();
        if (!q)
            return all;
        return all.filter(e => (e.preview || "").toLowerCase().includes(q)
            || (e.isImage && ("image " + e.format + " " + e.dims).toLowerCase().includes(q)));
    }

    readonly property int clampedIndex: filteredEntries.length === 0
        ? -1
        : Math.max(0, Math.min(cursorIndex, filteredEntries.length - 1))

    readonly property var selectedEntry: (clampedIndex >= 0 && clampedIndex < filteredEntries.length)
        ? filteredEntries[clampedIndex]
        : null

    function open() {
        searchQuery = "";
        cursorIndex = 0;
        confirmClear = false;
        clearConfirmTimer.stop();
        ClipboardService.refresh();
        shown = true;
    }

    function close() {
        confirmClear = false;
        clearConfirmTimer.stop();
        searchQuery = "";
        shown = false;
        if (typeof ClipboardService.cancelPending === "function")
            ClipboardService.cancelPending();
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    function copySelected() {
        if (!selectedEntry)
            return;
        const entry = selectedEntry;
        close();
        ClipboardService.copyEntry(entry);
    }

    function copyEntry(entry) {
        if (!entry)
            return;
        close();
        ClipboardService.copyEntry(entry);
    }

    function deleteEntry(entry) {
        if (!entry)
            return;
        confirmClear = false;
        clearConfirmTimer.stop();
        ClipboardService.deleteEntry(entry);
    }

    function triggerClearAll() {
        if (ClipboardService.entries.length === 0)
            return;
        if (confirmClear) {
            confirmClear = false;
            clearConfirmTimer.stop();
            ClipboardService.clearAll();
            cursorIndex = 0;
            return;
        }
        confirmClear = true;
        clearConfirmTimer.restart();
    }

    onFilteredEntriesChanged: {
        if (filteredEntries.length === 0)
            cursorIndex = 0;
        else if (cursorIndex >= filteredEntries.length)
            cursorIndex = filteredEntries.length - 1;
    }

    onSelectedEntryChanged: {
        if (shown && selectedEntry) {
            if (selectedEntry.isImage)
                ClipboardService.ensureThumbnail(selectedEntry);
            else if (!selectedEntry.isBinary)
                ClipboardService.ensureFullText(selectedEntry);
        }
    }

    Component.onCompleted: ShellRegistry.clipboard = root
    Component.onDestruction: {
        if (typeof ClipboardService.cancelPending === "function")
            ClipboardService.cancelPending();
        if (ShellRegistry.clipboard === root)
            ShellRegistry.clipboard = null;
    }

    Timer {
        id: clearConfirmTimer
        interval: Theme.component.clipboard?.clearConfirmTimeout ?? 4000
        repeat: false
        onTriggered: root.confirmClear = false
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-clipboard"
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
                root.close();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.c(Theme.elevation.modalScrim?.color ?? "rgba(0,0,0,0.36)")

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: root.close()
        }

        Loader {
            id: contentLoader
            anchors.fill: parent
            active: root.shown
            sourceComponent: clipContent
        }
    }

    Component {
        id: clipContent

        Item {
            anchors.fill: parent

            Component.onCompleted: {
                Qt.callLater(() => {
                    searchInput.forceActiveFocus();
                    if (root.selectedEntry) {
                        if (root.selectedEntry.isImage)
                            ClipboardService.ensureThumbnail(root.selectedEntry);
                        else if (!root.selectedEntry.isBinary)
                            ClipboardService.ensureFullText(root.selectedEntry);
                    }
                });
            }

            Connections {
                target: root
                function onClampedIndexChanged() {
                    if (root.clampedIndex >= 0)
                        listView.positionViewAtIndex(root.clampedIndex, ListView.Contain);
                }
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
                width: root.panelWidth
                height: mainCol.implicitHeight
                radius: Theme.radius.outer ?? 20
                color: Theme.color.surface
                border.width: Theme.hairlineWidth
                border.color: Theme.color.hairline
                clip: true

                // Block scrim clicks inside card
                MouseArea {
                    anchors.fill: parent
                    onPressed: {}
                }

                ColumnLayout {
                    id: mainCol
                    width: parent.width
                    spacing: 0

                    // Top Search Capsule
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: root.capsuleHeight

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: root.capsulePadX
                                rightMargin: root.capsulePadX
                            }
                            spacing: 12

                            Icon {
                                name: "content_paste"
                                size: Theme.iconSizes.control ?? 20
                                color: Theme.color.textSecondary
                            }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                text: root.searchQuery
                                color: Theme.color.text
                                font.family: Theme.font.ui
                                font.pixelSize: Math.round((Theme.component.runner?.queryFontSize ?? 16) * Theme.textScale)
                                selectionColor: Theme.color.accent
                                selectedTextColor: Theme.color.textOnAccent
                                clip: true
                                focus: true
                                onTextChanged: {
                                    root.searchQuery = text;
                                    root.cursorIndex = 0;
                                    root.confirmClear = false;
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: searchInput.text.length === 0
                                    text: "Filter clipboard…"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.ui
                                    font.pixelSize: Math.round((Theme.component.runner?.queryFontSize ?? 16) * Theme.textScale)
                                    renderType: Text.NativeRendering
                                }

                                Keys.onPressed: ev => {
                                    if (ev.key === Qt.Key_Escape) {
                                        ev.accepted = true;
                                        if (root.confirmClear) {
                                            root.confirmClear = false;
                                            clearConfirmTimer.stop();
                                        } else {
                                            root.close();
                                        }
                                    } else if (ev.key === Qt.Key_Down) {
                                        ev.accepted = true;
                                        if (root.filteredEntries.length > 0)
                                            root.cursorIndex = (root.clampedIndex + 1) % root.filteredEntries.length;
                                    } else if (ev.key === Qt.Key_Up) {
                                        ev.accepted = true;
                                        if (root.filteredEntries.length > 0)
                                            root.cursorIndex = (root.clampedIndex - 1 + root.filteredEntries.length) % root.filteredEntries.length;
                                    } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                        ev.accepted = true;
                                        root.copySelected();
                                    } else if (ev.key === Qt.Key_Delete) {
                                        const hasCtrlShift = (ev.modifiers & Qt.ControlModifier) && (ev.modifiers & Qt.ShiftModifier);
                                        if (hasCtrlShift) {
                                            ev.accepted = true;
                                            if (!ev.isAutoRepeat)
                                                root.triggerClearAll();
                                        } else if (selectedText.length === 0 && (cursorPosition === text.length || (ev.modifiers & Qt.ShiftModifier))) {
                                            ev.accepted = true;
                                            if (!ev.isAutoRepeat)
                                                root.deleteEntry(root.selectedEntry);
                                        }
                                    }
                                }
                            }

                            Icon {
                                visible: searchInput.text.length > 0
                                name: "close"
                                size: Theme.iconSizes.menu ?? 16
                                color: Theme.color.textMuted

                                MouseArea {
                                    anchors.fill: parent
                                    anchors.margins: -6
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        searchInput.text = "";
                                        searchInput.forceActiveFocus();
                                    }
                                }
                            }

                            Text {
                                text: `${root.filteredEntries.length} ${root.filteredEntries.length === 1 ? "ITEM" : "ITEMS"}`
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                font.features: ({ "tnum": 1 })
                                lineHeight: 1.0
                                renderType: Text.NativeRendering
                            }
                        }
                    }

                    HDivider {}

                    // Split Body: History List (left) + Preview Pane (right)
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.bodyHeight
                        spacing: 0

                        // Left List
                        Item {
                            Layout.preferredWidth: root.listWidth
                            Layout.fillHeight: true

                            Text {
                                anchors.centerIn: parent
                                visible: root.filteredEntries.length === 0
                                text: ClipboardService.loading
                                    ? "Loading history…"
                                    : (root.searchQuery.trim().length > 0 ? "No matching entries" : "Clipboard history is empty")
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                renderType: Text.NativeRendering
                            }

                            ListView {
                                id: listView
                                anchors {
                                    fill: parent
                                    margins: 8
                                }
                                spacing: 2
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                currentIndex: root.clampedIndex
                                model: ScriptModel {
                                    values: root.filteredEntries
                                }

                                delegate: Rectangle {
                                    id: clipRow
                                    required property var modelData
                                    required property int index
                                    readonly property bool isSelected: index === root.clampedIndex
                                    readonly property bool hovered: rowMouse.containsMouse || delMouse.containsMouse
                                    readonly property string thumbSrc: {
                                        const _rev = ClipboardService.thumbRevision;
                                        return modelData.isImage ? ClipboardService.thumbFor(modelData) : "";
                                    }

                                    width: listView.width
                                    height: modelData.isImage ? root.imageRowHeight : root.rowHeight
                                    radius: Theme.radius.control ?? 8
                                    color: (isSelected || hovered) ? Theme.color.hover : "transparent"

                                    Behavior on color {
                                        ColorAnimation {
                                            duration: Theme.motion.instant ?? 80
                                        }
                                    }

                                    Component.onCompleted: {
                                        if (modelData.isImage)
                                            ClipboardService.ensureThumbnail(modelData);
                                    }

                                    MouseArea {
                                        id: rowMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onEntered: root.cursorIndex = clipRow.index
                                        onClicked: root.copyEntry(clipRow.modelData)
                                    }

                                    RowLayout {
                                        anchors {
                                            fill: parent
                                            leftMargin: 10
                                            rightMargin: 8
                                        }
                                        spacing: 10

                                        // Leading image thumbnail or text/binary icon
                                        Rectangle {
                                            visible: clipRow.modelData.isImage
                                            Layout.preferredWidth: root.thumbSize
                                            Layout.preferredHeight: root.thumbSize
                                            radius: 6
                                            color: Theme.color.well
                                            border.width: Theme.hairlineWidth
                                            border.color: Theme.color.divider
                                            clip: true

                                            Image {
                                                anchors.fill: parent
                                                visible: clipRow.thumbSrc.length > 0 && status === Image.Ready
                                                source: clipRow.thumbSrc
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                cache: false
                                                sourceSize.width: root.thumbSize * 2
                                                sourceSize.height: root.thumbSize * 2
                                            }

                                            Icon {
                                                anchors.centerIn: parent
                                                visible: clipRow.thumbSrc.length === 0
                                                name: "image"
                                                size: Theme.iconSizes.bar ?? 18
                                                color: Theme.color.textMuted
                                            }
                                        }

                                        Icon {
                                            visible: !clipRow.modelData.isImage
                                            name: clipRow.modelData.isBinary ? "attachment" : "notes"
                                            size: Theme.iconSizes.bar ?? 18
                                            color: clipRow.isSelected ? Theme.color.text : Theme.color.textSecondary
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2

                                            Text {
                                                Layout.fillWidth: true
                                                text: clipRow.modelData.isImage
                                                    ? "Image"
                                                    : clipRow.modelData.preview
                                                textFormat: Text.PlainText
                                                color: clipRow.isSelected ? Theme.color.text : Theme.color.textSecondary
                                                font.family: Theme.font.ui
                                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                                elide: Text.ElideRight
                                                maximumLineCount: 1
                                                lineHeight: 1.2
                                                renderType: Text.NativeRendering
                                            }

                                            Text {
                                                visible: clipRow.modelData.isBinary
                                                Layout.fillWidth: true
                                                text: {
                                                    const parts = [clipRow.modelData.format];
                                                    if (clipRow.modelData.dims)
                                                        parts.push(clipRow.modelData.dims);
                                                    if (clipRow.modelData.sizeLabel)
                                                        parts.push(clipRow.modelData.sizeLabel.toUpperCase());
                                                    return parts.filter(Boolean).join(" · ");
                                                }
                                                textFormat: Text.PlainText
                                                color: Theme.color.textMuted
                                                font.family: Theme.font.mono
                                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                font.features: ({ "tnum": 1 })
                                                elide: Text.ElideRight
                                                lineHeight: 1.0
                                                renderType: Text.NativeRendering
                                            }
                                        }

                                        Icon {
                                            visible: clipRow.isSelected || clipRow.hovered
                                            name: "close"
                                            size: Theme.iconSizes.menu ?? 16
                                            color: delMouse.containsMouse ? Theme.color.error : Theme.color.textMuted

                                            MouseArea {
                                                id: delMouse
                                                anchors.fill: parent
                                                anchors.margins: -6
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.deleteEntry(clipRow.modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Vertical hairline divider
                        Rectangle {
                            Layout.fillHeight: true
                            Layout.preferredWidth: Theme.hairlineWidth
                            color: Theme.color.divider
                        }

                        // Right Preview Pane (direct on surface)
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredWidth: root.previewWidth - Theme.hairlineWidth
                            Layout.fillHeight: true
                            clip: true

                            readonly property var entry: root.selectedEntry
                            readonly property string imageSrc: {
                                const _rev = ClipboardService.thumbRevision;
                                return (entry && entry.isImage) ? ClipboardService.thumbFor(entry) : "";
                            }
                            readonly property var textInfo: {
                                const _rev = ClipboardService.textRevision;
                                return (entry && !entry.isBinary) ? ClipboardService.textInfoFor(entry) : null;
                            }

                            id: previewPane

                            Text {
                                anchors.centerIn: parent
                                visible: !previewPane.entry
                                text: "Nothing selected"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                renderType: Text.NativeRendering
                            }

                            ColumnLayout {
                                visible: !!previewPane.entry
                                anchors {
                                    fill: parent
                                    margins: 14
                                }
                                spacing: 10

                                // Meta header
                                Text {
                                    Layout.fillWidth: true
                                    text: {
                                        const e = previewPane.entry;
                                        if (!e)
                                            return "";
                                        if (e.isBinary) {
                                            const parts = [e.format || "BINARY"];
                                            if (e.dims)
                                                parts.push(e.dims);
                                            if (e.sizeLabel)
                                                parts.push(e.sizeLabel.toUpperCase());
                                            return parts.join(" · ");
                                        }
                                        const info = previewPane.textInfo;
                                        if (info)
                                            return `TEXT · ${info.chars} CHARS · ${info.lines} LINES`;
                                        return "TEXT";
                                    }
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                    font.features: ({ "tnum": 1 })
                                    elide: Text.ElideRight
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                // Image preview (direct on surface, rounded crop)
                                Item {
                                    visible: !!(previewPane.entry && previewPane.entry.isImage)
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    Image {
                                        anchors.fill: parent
                                        visible: previewPane.imageSrc.length > 0 && status === Image.Ready
                                        source: previewPane.imageSrc
                                        sourceSize.width: Math.max(1, Math.round((root.previewWidth - 28) * root.dpr))
                                        sourceSize.height: Math.max(1, Math.round((root.bodyHeight - 48) * root.dpr))
                                        fillMode: Image.PreserveAspectFit
                                        asynchronous: true
                                        cache: false
                                    }

                                    Icon {
                                        anchors.centerIn: parent
                                        visible: previewPane.imageSrc.length === 0
                                        name: "image"
                                        size: Theme.iconSizes.page ?? 24
                                        color: Theme.color.textMuted
                                    }
                                }

                                // Scrollable decoded plain-text preview (no container well around text)
                                Flickable {
                                    visible: !!(previewPane.entry && !previewPane.entry.isImage)
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    contentWidth: width
                                    contentHeight: previewText.implicitHeight
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    interactive: contentHeight > height

                                    Text {
                                        id: previewText
                                        width: parent.width
                                        text: {
                                            const e = previewPane.entry;
                                            if (!e)
                                                return "";
                                            if (e.isBinary)
                                                return e.preview;
                                            const info = previewPane.textInfo;
                                            if (!info)
                                                return e.preview;
                                            return info.truncated ? (info.text + "\n…") : info.text;
                                        }
                                        textFormat: Text.PlainText
                                        color: Theme.color.text
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                        wrapMode: Text.WrapAnywhere
                                        lineHeight: 1.35
                                        renderType: Text.NativeRendering
                                    }
                                }
                            }
                        }
                    }

                    HDivider {}

                    // Footer: Keycap hints + Clear all with inline confirm
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: root.footerHeight

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: root.footerPadX
                                rightMargin: root.footerPadX
                            }
                            spacing: 12

                            RowLayout {
                                spacing: 5
                                Keycap { text: "↵" }
                                Text {
                                    text: "Copy"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    renderType: Text.NativeRendering
                                }
                            }

                            RowLayout {
                                spacing: 5
                                Keycap { text: "Del" }
                                Text {
                                    text: "Delete"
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
                                    text: "Close"
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    renderType: Text.NativeRendering
                                }
                            }

                            Item { Layout.fillWidth: true }

                            PillButton {
                                pill: true
                                variant: "ghost"
                                enabled: ClipboardService.entries.length > 0
                                danger: root.confirmClear
                                iconName: root.confirmClear ? "warning" : "delete_sweep"
                                text: root.confirmClear ? "Click again to clear" : "Clear all"
                                onClicked: root.triggerClearAll()
                            }
                        }
                    }
                }
            }
        }
    }
}
