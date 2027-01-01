import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.services
import qs.components

// Centered 720 px Spotlight-like runner: search capsule, grouped results list
// (selection = hover backing only, no accent bar), flat preview pane, and keycap footer.
PanelWindow {
    id: root

    property bool shown: false
    property int cursorIndex: 0
    property bool userMovedSelection: false

    readonly property real panelWidth: Theme.component.runner?.width ?? 720
    readonly property real resultsWidth: Theme.component.runner?.resultsWidth ?? 420
    readonly property real previewWidth: Theme.component.runner?.previewWidth ?? 300
    readonly property real capsuleHeight: Theme.component.runner?.capsuleHeight ?? 56
    readonly property real capsulePadX: Theme.component.runner?.capsulePadX ?? 18
    readonly property real bodyMinHeight: Theme.component.runner?.bodyMinHeight ?? 368
    readonly property real bodyMaxHeight: Theme.component.runner?.bodyMaxHeight ?? 440
    readonly property real rowHeight: Theme.component.runner?.rowHeight ?? 36
    readonly property real rowPadX: Theme.component.runner?.rowPadX ?? 10
    readonly property real rowIconSize: Theme.component.runner?.rowIconSize ?? 18
    readonly property real previewIconSize: Theme.component.runner?.previewIconSize ?? 48
    readonly property real footerHeight: Theme.component.runner?.footerHeight ?? 38
    readonly property real footerPadX: Theme.component.runner?.footerPadX ?? 14
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8

    readonly property var flattened: {
        const flat = [];
        const blocks = [];
        for (const grp of Runner.groups) {
            const rows = [];
            for (const it of grp.items) {
                rows.push({ flatIndex: flat.length, item: it });
                flat.push(it);
            }
            blocks.push({ name: grp.name, rows: rows });
        }
        return { flat: flat, blocks: blocks };
    }
    readonly property var flatItems: flattened.flat
    readonly property var groupBlocks: flattened.blocks
    readonly property int selectedIndex: flatItems.length === 0
        ? -1
        : (!userMovedSelection ? 0 : Math.max(0, Math.min(cursorIndex, flatItems.length - 1)))
    readonly property var selectedItem: (selectedIndex >= 0 && selectedIndex < flatItems.length)
        ? flatItems[selectedIndex]
        : null

    function open() {
        queryInput.text = "";
        Runner.query = "";
        userMovedSelection = false;
        cursorIndex = 0;
        listFlick.contentY = 0;
        shown = true;
    }

    function close() {
        shown = false;
        queryInput.text = "";
        Runner.query = "";
        userMovedSelection = false;
    }

    function toggle() {
        if (shown)
            close();
        else
            open();
    }

    function activateItem(item) {
        if (!item)
            return;
        close();
        Runner.activate(item);
    }

    function secondaryItem(item) {
        if (!item)
            return;
        close();
        Runner.secondary(item);
    }

    function resolveItemIcon(item) {
        if (!item)
            return Quickshell.iconPath("application-x-executable");
        if (Windows.isSettingsIcon(item.iconPath) || Windows.isSettingsIcon(item.icon)
                || Windows.isSettingsIcon(item.data?.id) || Windows.isSettingsIcon(item.data?.appKey))
            return Windows.settingsGearSource();
        if (item.iconPath)
            return item.iconPath.startsWith("/") ? ("file://" + item.iconPath) : item.iconPath;
        const icon = item.icon ?? "";
        if (icon.startsWith("/"))
            return "file://" + icon;
        if (icon.length > 0)
            return Quickshell.iconPath(icon, "application-x-executable");
        return Quickshell.iconPath(item.data?.id ?? item.data?.appKey ?? "", "application-x-executable");
    }

    function symbolForKind(item) {
        switch (item?.kind) {
        case "calc":
            return "calculate";
        case "convert":
            return "swap_horiz";
        case "file":
            return item.icon === "folder" ? "folder" : "description";
        case "web":
            return "public";
        default:
            return "apps";
        }
    }

    function ensureRowVisible(item) {
        if (!item || listFlick.contentHeight <= listFlick.height)
            return;
        const p = item.mapToItem(listCol, 0, 0);
        const top = p.y - 6;
        const bottom = p.y + item.height + 6;
        if (top < listFlick.contentY)
            listFlick.contentY = Math.max(0, top);
        else if (bottom > listFlick.contentY + listFlick.height)
            listFlick.contentY = Math.min(listFlick.contentHeight - listFlick.height, bottom - listFlick.height);
    }

    onVisibleChanged: {
        if (visible)
            Qt.callLater(() => queryInput.forceActiveFocus());
    }

    Component.onCompleted: ShellRegistry.runner = root
    Component.onDestruction: {
        if (ShellRegistry.runner === root)
            ShellRegistry.runner = null;
    }

    visible: shown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
    WlrLayershell.namespace: "uling-dots-runner"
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
        onCleared: root.close()
    }

    // Dimmed backdrop scrim; click outside card dismisses.
    Rectangle {
        anchors.fill: parent
        color: Theme.c(Theme.elevation.modalScrim?.color ?? "rgba(0,0,0,0.36)")

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: root.close()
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
            height: shellCol.implicitHeight
            radius: Theme.radius.outer ?? 20
            color: Theme.color.panel
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            ColumnLayout {
                id: shellCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                }
                spacing: 0

                // Search capsule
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
                            name: "search"
                            size: Theme.iconSizes.control ?? 20
                            color: Theme.color.text
                        }

                        TextInput {
                            id: queryInput
                            Layout.fillWidth: true
                            color: Theme.color.text
                            selectionColor: Theme.color.accent
                            selectedTextColor: Theme.color.textOnAccent
                            font.family: Theme.font.mono
                            font.pixelSize: Math.round((Theme.component.runner?.queryFontSize ?? 16) * Theme.textScale)
                            font.features: ({ "tnum": 1 })
                            clip: true

                            onTextChanged: {
                                root.userMovedSelection = false;
                                Runner.query = text;
                            }

                            Keys.onPressed: ev => {
                                const len = root.flatItems.length;
                                if (ev.key === Qt.Key_Escape) {
                                    root.close();
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Down && len > 0) {
                                    root.cursorIndex = root.selectedIndex < 0 ? 0 : Math.min(len - 1, root.selectedIndex + 1);
                                    root.userMovedSelection = true;
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Up && len > 0) {
                                    root.cursorIndex = root.selectedIndex <= 0 ? 0 : root.selectedIndex - 1;
                                    root.userMovedSelection = true;
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                                    root.activateItem(root.selectedItem);
                                    ev.accepted = true;
                                } else if (ev.key === Qt.Key_Tab) {
                                    root.secondaryItem(root.selectedItem);
                                    ev.accepted = true;
                                }
                            }

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: queryInput.text.length === 0
                                text: "Search apps, files, windows, or calculate…"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                elide: Text.ElideRight
                            }
                        }

                        Text {
                            text: `${root.flatItems.length} ${root.flatItems.length === 1 ? "RESULT" : "RESULTS"}`
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            font.features: ({ "tnum": 1 })
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Keycap {
                            text: "ALT+SPACE"
                        }
                    }
                }

                HDivider {}

                // Empty state when nothing matches / fresh empty query
                Item {
                    visible: root.flatItems.length === 0
                    Layout.fillWidth: true
                    implicitHeight: 88

                    Text {
                        anchors.centerIn: parent
                        text: queryInput.text.trim().length > 0
                            ? "No matching results"
                            : "Type to search apps, files, windows, or calculate…"
                        textFormat: Text.PlainText
                        color: Theme.color.textMuted
                        font.family: Theme.font.ui
                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                    }
                }

                // Split Results List + Flat Preview Pane
                RowLayout {
                    visible: root.flatItems.length > 0
                    Layout.fillWidth: true
                    readonly property real targetHeight: Math.min(
                        root.bodyMaxHeight,
                        Math.max(root.bodyMinHeight, listCol.implicitHeight + 20)
                    )
                    Layout.preferredHeight: targetHeight
                    Layout.minimumHeight: root.bodyMinHeight
                    spacing: 0

                    // Left grouped results list
                    Item {
                        Layout.preferredWidth: root.resultsWidth
                        Layout.fillHeight: true

                        Flickable {
                            id: listFlick
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: listCol.implicitHeight + 20
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            interactive: contentHeight > height

                            ColumnLayout {
                                id: listCol
                                anchors {
                                    left: parent.left
                                    right: parent.right
                                    top: parent.top
                                    topMargin: 10
                                    leftMargin: 8
                                    rightMargin: 8
                                }
                                spacing: 10

                                Repeater {
                                    model: root.groupBlocks

                                    ColumnLayout {
                                        id: grpBlock
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 3

                                        Text {
                                            Layout.fillWidth: true
                                            Layout.leftMargin: root.rowPadX
                                            Layout.rightMargin: root.rowPadX
                                            Layout.bottomMargin: 2
                                            text: grpBlock.modelData.name.toUpperCase()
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

                                        Repeater {
                                            model: grpBlock.modelData.rows

                                            Rectangle {
                                                id: rowRect
                                                required property var modelData
                                                readonly property int flatIdx: modelData.flatIndex
                                                readonly property var item: modelData.item
                                                readonly property bool isSelected: root.selectedIndex === flatIdx
                                                readonly property bool isAppOrWindow: item.kind === "app" || item.kind === "window"

                                                Layout.fillWidth: true
                                                implicitHeight: root.rowHeight
                                                radius: Theme.radius.control ?? 8
                                                // Selection = hover backing only (no accent bar).
                                                color: (isSelected || rowMouse.containsMouse) ? Theme.color.hover : "transparent"

                                                onIsSelectedChanged: {
                                                    if (isSelected)
                                                        { const runner = root, row = rowRect; Qt.callLater(() => runner.ensureRowVisible(row)); }
                                                }

                                                Behavior on color {
                                                    ColorAnimation {
                                                        duration: Theme.motion.instant ?? 80
                                                    }
                                                }

                                                RowLayout {
                                                    anchors {
                                                        fill: parent
                                                        leftMargin: root.rowPadX
                                                        rightMargin: root.rowPadX
                                                    }
                                                    spacing: 10

                                                    IconImage {
                                                        visible: rowRect.isAppOrWindow
                                                        implicitSize: root.rowIconSize
                                                        source: rowRect.isAppOrWindow ? root.resolveItemIcon(rowRect.item) : ""
                                                    }

                                                    Icon {
                                                        visible: !rowRect.isAppOrWindow
                                                        name: root.symbolForKind(rowRect.item)
                                                        size: root.rowIconSize
                                                        color: rowRect.isSelected ? Theme.color.text : Theme.color.textSecondary
                                                    }

                                                    Text {
                                                        Layout.fillWidth: true
                                                        text: rowRect.item.title ?? ""
                                                        textFormat: Text.PlainText
                                                        color: rowRect.isSelected ? Theme.color.text : Theme.color.textSecondary
                                                        font.family: (rowRect.item.kind === "calc" || rowRect.item.kind === "convert")
                                                            ? Theme.font.mono
                                                            : Theme.font.ui
                                                        font.pixelSize: Theme.fontSizes.ui.body ?? 13
                                                        font.features: ({ "tnum": 1 })
                                                        elide: Text.ElideRight
                                                        lineHeight: 1.15
                                                        renderType: Text.NativeRendering
                                                    }

                                                    Text {
                                                        visible: (rowRect.item.tag ?? "").length > 0
                                                        text: (rowRect.item.tag ?? "").toUpperCase()
                                                        textFormat: Text.PlainText
                                                        color: rowRect.isSelected ? Theme.color.textSecondary : Theme.color.textMuted
                                                        font.family: Theme.font.mono
                                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                                        font.features: ({ "tnum": 1 })
                                                        elide: Text.ElideRight
                                                        Layout.maximumWidth: 96
                                                        lineHeight: 1.0
                                                        renderType: Text.NativeRendering
                                                    }
                                                }

                                                MouseArea {
                                                    id: rowMouse
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onEntered: {
                                                        root.cursorIndex = rowRect.flatIdx;
                                                        root.userMovedSelection = true;
                                                    }
                                                    onClicked: root.activateItem(rowRect.item)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                visible: listFlick.contentHeight > listFlick.height
                                anchors.right: parent.right
                                anchors.rightMargin: 2
                                width: 2
                                radius: 1
                                color: Theme.color.hairlineFocus
                                y: Math.round(listFlick.visibleArea.yPosition * listFlick.height)
                                height: Math.max(16, Math.round(listFlick.visibleArea.heightRatio * listFlick.height))
                            }
                        }
                    }

                    // Vertical separator between results list and preview pane
                    Rectangle {
                        Layout.preferredWidth: Theme.hairlineWidth
                        Layout.fillHeight: true
                        color: Theme.color.divider
                    }

                    // Right flat preview pane (no nested hero card or kv boxes)
                    Item {
                        Layout.preferredWidth: root.previewWidth
                        Layout.fillHeight: true

                        ColumnLayout {
                            id: previewCol
                            anchors {
                                fill: parent
                                topMargin: 20
                                bottomMargin: 16
                                leftMargin: 18
                                rightMargin: 18
                            }
                            visible: root.selectedItem !== null
                            spacing: 14

                            readonly property var sel: root.selectedItem
                            readonly property string kind: sel?.kind ?? ""
                            readonly property bool isCalc: kind === "calc" || kind === "convert"
                            readonly property bool isIntCalc: isCalc && !!sel?.data?.hex

                            // Hero area (directly on surface)
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 8
                                spacing: 10

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: {
                                        switch (previewCol.kind) {
                                        case "calc": return "EXPRESSION RESULT";
                                        case "convert": return "CONVERSION RESULT";
                                        case "app": return (previewCol.sel?.tag ?? "APPLICATION").toUpperCase();
                                        case "window": return "OPEN WINDOW";
                                        case "file": return "FILE PATH";
                                        case "web": return "WEB SEARCH";
                                        default: return "";
                                        }
                                    }
                                    textFormat: Text.PlainText
                                    color: Theme.color.textMuted
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                    font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                    lineHeight: 1.0
                                    renderType: Text.NativeRendering
                                }

                                // Calc/convert hero
                                Text {
                                    visible: previewCol.isCalc
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    readonly property string val: previewCol.sel?.data?.value ?? ""
                                    readonly property real heroSize: val.length <= 6
                                        ? (Theme.fontSizes.display.hero ?? 56)
                                        : val.length <= 12
                                            ? (Theme.fontSizes.display.tile ?? 32)
                                            : 22
                                    text: val
                                    textFormat: Text.PlainText
                                    color: Theme.color.text
                                    font.family: Theme.numeralFamily
                                    font.pixelSize: heroSize
                                    font.weight: Theme.numeralWeight(heroSize)
                                    font.letterSpacing: (Theme.tracking.tight ?? -0.02) * heroSize
                                    font.features: ({ "tnum": 1 })
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    lineHeight: 0.9
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    visible: previewCol.isCalc
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: previewCol.sel?.data?.expression ?? ""
                                    textFormat: Text.PlainText
                                    color: Theme.color.textSecondary
                                    font.family: Theme.font.mono
                                    font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                    font.features: ({ "tnum": 1 })
                                    elide: Text.ElideRight
                                    renderType: Text.NativeRendering
                                }

                                // App / Window 48px icon hero
                                IconImage {
                                    visible: previewCol.kind === "app" || previewCol.kind === "window"
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitSize: root.previewIconSize
                                    source: (previewCol.kind === "app" || previewCol.kind === "window")
                                        ? root.resolveItemIcon(previewCol.sel)
                                        : ""
                                }

                                // File / Web 32px symbol hero
                                Icon {
                                    visible: previewCol.kind === "file" || previewCol.kind === "web"
                                    Layout.alignment: Qt.AlignHCenter
                                    name: root.symbolForKind(previewCol.sel)
                                    size: 32
                                    color: Theme.color.text
                                }

                                Text {
                                    visible: !previewCol.isCalc
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: previewCol.sel?.title ?? ""
                                    textFormat: Text.PlainText
                                    color: Theme.color.text
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.title ?? 15
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    lineHeight: 1.2
                                    renderType: Text.NativeRendering
                                }

                                Text {
                                    visible: !previewCol.isCalc && (previewCol.sel?.subtitle ?? "").length > 0
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    text: previewCol.sel?.subtitle ?? ""
                                    textFormat: Text.PlainText
                                    color: Theme.color.textSecondary
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    lineHeight: 1.25
                                    renderType: Text.NativeRendering
                                }
                            }

                            HDivider {
                                visible: previewCol.isIntCalc || previewCol.kind === "window" || previewCol.kind === "file" || (previewCol.kind === "app" && (previewCol.sel?.data?.comment ?? "").length > 0)
                            }

                            // Flat integer base KV rows (calc)
                            ColumnLayout {
                                visible: previewCol.isIntCalc
                                Layout.fillWidth: true
                                spacing: 0

                                Repeater {
                                    model: [
                                        { label: "HEX", val: previewCol.sel?.data?.hex ?? "" },
                                        { label: "BINARY", val: previewCol.sel?.data?.binary ?? "" },
                                        { label: "OCTAL", val: previewCol.sel?.data?.octal ?? "" }
                                    ]

                                    ColumnLayout {
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        spacing: 0

                                        RowLayout {
                                            Layout.fillWidth: true
                                            Layout.topMargin: 9
                                            Layout.bottomMargin: 9

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.label
                                                textFormat: Text.PlainText
                                                color: Theme.color.textMuted
                                                font.family: Theme.font.mono
                                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                                font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                                lineHeight: 1.0
                                                renderType: Text.NativeRendering
                                            }

                                            Text {
                                                text: modelData.val
                                                textFormat: Text.PlainText
                                                color: Theme.color.text
                                                font.family: Theme.font.mono
                                                font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                                font.features: ({ "tnum": 1 })
                                                lineHeight: 1.0
                                                renderType: Text.NativeRendering
                                            }
                                        }

                                        HDivider {
                                            visible: index < 2
                                        }
                                    }
                                }
                            }

                            // Window metadata rows
                            ColumnLayout {
                                visible: previewCol.kind === "window"
                                Layout.fillWidth: true
                                spacing: 0

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 9
                                    Layout.bottomMargin: 9

                                    Text {
                                        Layout.fillWidth: true
                                        text: "APP"
                                        textFormat: Text.PlainText
                                        color: Theme.color.textMuted
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }

                                    Text {
                                        text: previewCol.sel?.subtitle ?? ""
                                        textFormat: Text.PlainText
                                        color: Theme.color.text
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                        elide: Text.ElideRight
                                        Layout.maximumWidth: 180
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }
                                }

                                HDivider {}

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.topMargin: 9
                                    Layout.bottomMargin: 9

                                    Text {
                                        Layout.fillWidth: true
                                        text: "SCREEN"
                                        textFormat: Text.PlainText
                                        color: Theme.color.textMuted
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                        font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }

                                    Text {
                                        text: previewCol.sel?.data?.screen || "—"
                                        textFormat: Text.PlainText
                                        color: Theme.color.text
                                        font.family: Theme.font.mono
                                        font.pixelSize: Theme.fontSizes.mono.body ?? 12
                                        lineHeight: 1.0
                                        renderType: Text.NativeRendering
                                    }
                                }
                            }

                            // File full path preview
                            Text {
                                visible: previewCol.kind === "file"
                                Layout.fillWidth: true
                                text: previewCol.kind === "file" ? (previewCol.sel?.data ?? "") : ""
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                lineHeight: 1.35
                                renderType: Text.NativeRendering
                            }

                            // App long description
                            Text {
                                visible: previewCol.kind === "app" && (previewCol.sel?.data?.comment ?? "").length > 0 && previewCol.sel?.data?.comment !== previewCol.sel?.subtitle
                                Layout.fillWidth: true
                                text: previewCol.sel?.data?.comment ?? ""
                                textFormat: Text.PlainText
                                color: Theme.color.textSecondary
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.caption ?? 11
                                wrapMode: Text.Wrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                lineHeight: 1.3
                                renderType: Text.NativeRendering
                            }

                            Item { Layout.fillHeight: true }

                            // Preview action buttons
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.component.button?.gap ?? 6

                                PillButton {
                                    Layout.fillWidth: true
                                    variant: "primary"
                                    text: {
                                        switch (previewCol.kind) {
                                        case "calc":
                                        case "convert":
                                            return "Copy Result";
                                        case "app":
                                            return "Launch App";
                                        case "window":
                                            return "Focus Window";
                                        case "file":
                                            return "Open";
                                        case "web":
                                            return "Search";
                                        default:
                                            return "Open";
                                        }
                                    }
                                    onClicked: root.activateItem(previewCol.sel)
                                }

                                PillButton {
                                    visible: (previewCol.isCalc && Runner.calcAvailable)
                                        || (previewCol.kind === "file" && Runner.showInFolderAvailable)
                                        || previewCol.kind === "web"
                                    variant: "ghost"
                                    text: {
                                        switch (previewCol.kind) {
                                        case "calc":
                                        case "convert":
                                            return "Open KCalc";
                                        case "file":
                                            return "Reveal";
                                        case "web":
                                            return "Copy URL";
                                        default:
                                            return "";
                                        }
                                    }
                                    onClicked: root.secondaryItem(previewCol.sel)
                                }
                            }
                        }
                    }
                }

                HDivider {}

                // Keycap Footer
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
                            Keycap { text: "↑" }
                            Keycap { text: "↓" }
                            Text {
                                text: "NAVIGATE"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                renderType: Text.NativeRendering
                            }
                        }

                        RowLayout {
                            spacing: 5
                            Keycap { text: "↵" }
                            Text {
                                text: "COPY / OPEN"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                renderType: Text.NativeRendering
                            }
                        }

                        RowLayout {
                            spacing: 5
                            Keycap { text: "TAB" }
                            Text {
                                text: "PREVIEW ACTION"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                renderType: Text.NativeRendering
                            }
                        }

                        Item { Layout.fillWidth: true }

                        RowLayout {
                            spacing: 5
                            Keycap { text: "ESC" }
                            Text {
                                text: "CLOSE"
                                textFormat: Text.PlainText
                                color: Theme.color.textMuted
                                font.family: Theme.font.mono
                                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                                renderType: Text.NativeRendering
                            }
                        }
                    }
                }
            }
        }
    }
}
