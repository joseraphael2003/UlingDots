import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.services

// Right-click context menu anchored above a DockTile.
PanelWindow {
    id: root

    property var dockWindow: null
    property Item targetItem: null
    property string appKey: ""
    property bool appPinned: false
    property bool canMoveLeft: false
    property bool canMoveRight: false
    property bool shown: false

    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8
    readonly property int gapAboveDock: Theme.component.dockMenu?.gapAboveDock ?? 10
    readonly property var windows: appKey.length > 0 ? Windows.windowsFor(appKey) : []
    readonly property var targetWindow: appKey.length > 0 ? Windows.mostRecentWindowFor(appKey) : null
    readonly property var entry: appKey.length > 0 ? Windows.desktopEntryFor(appKey) : null
    readonly property var appActions: entry?.actions ?? []
    readonly property bool hasNativeNewWindowAction: {
        for (let i = 0; i < appActions.length; i++) {
            const act = appActions[i];
            if (!act)
                continue;
            if (_normalizeActionKey(act.id) === "newwindow" || _normalizeActionKey(act.name) === "newwindow")
                return true;
        }
        return false;
    }
    readonly property bool canPinApp: appPinned || (typeof PinnedApps.canPin === "function" ? PinnedApps.canPin(appKey) : (entry !== null))
    readonly property string appName: entry?.name || fallbackName(appKey)
    readonly property int menuPad: Theme.component.dockMenu?.pad ?? 6
    readonly property int itemHeight: Theme.component.dockMenu?.itemHeight ?? 30
    readonly property int itemGap: Theme.component.dockMenu?.itemGap ?? 2
    readonly property int separatorMarginY: Theme.component.dockMenu?.sepMarginY ?? 4
    readonly property real maxActionsCap: Theme.component.dockMenu?.maxActionsHeight ?? 190
    readonly property int scrollBarWidth: Theme.component.dockMenu?.scrollBarWidth ?? 2
    readonly property int scrollBarMinHeight: Theme.component.dockMenu?.scrollBarMinHeight ?? 12
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real screenW: root.screen?.width ?? 1920
    readonly property real screenH: root.screen?.height ?? 1080
    readonly property real cardBottomOffset: (dockWindow?.dockBottomGap ?? Theme.layout.dock?.bottomGap ?? 12)
        + (dockWindow?.dockHeight ?? Theme.layout.dock?.height ?? 56)
        + gapAboveDock
    readonly property real topSafeGap: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property real maxMenuHeight: Math.max(160, screenH - cardBottomOffset - topSafeGap)

    property real tileScreenX: 0
    readonly property real cardX: Math.max(
        sideGap,
        Math.min(
            screenW - menuCard.width - sideGap,
            tileScreenX - (Theme.layout.island?.gap ?? 8)
        )
    )
    readonly property real leftShadowPad: Math.min(shadowBlur, Math.max(0, Math.round(cardX)))
    readonly property real rightShadowPad: Math.min(shadowBlur, Math.max(0, Math.round(screenW - (Math.round(cardX) + menuCard.width))))
    readonly property real topShadowPad: shadowBlur
    readonly property real bottomShadowPad: Math.min(shadowBlur + shadowOffsetY, Math.max(0, Math.round(cardBottomOffset)))

    readonly property real fixedSectionsHeight: headerBox.implicitHeight
        + fixedActionsCol.implicitHeight
        + (root.windows.length > 0 ? listSectionOverhead : 0)
        + (root.appActions.length > 0 ? listSectionOverhead : 0)
        + root.menuPad * 2
        + root.itemGap
    readonly property real remainingListsHeight: Math.max(root.itemHeight * 2, Math.floor(root.maxMenuHeight - fixedSectionsHeight))
    readonly property real maxActListHeight: root.windows.length > 0
        ? Math.min(root.maxActionsCap, Math.max(root.itemHeight, Math.floor(remainingListsHeight * 0.5)))
        : Math.min(root.maxActionsCap, Math.max(root.itemHeight, remainingListsHeight))
    readonly property real actualActListHeight: root.appActions.length > 0 ? Math.min(actListCol.implicitHeight, maxActListHeight) : 0
    readonly property real maxWinListHeight: Math.max(root.itemHeight, Math.floor(remainingListsHeight - actualActListHeight))

    readonly property real listSectionOverhead: Theme.hairlineWidth + (separatorMarginY + itemGap) * 2

    function _normalizeActionKey(raw) {
        return String(raw ?? "").toLowerCase().replace(/[^a-z0-9]/g, "");
    }

    signal dismissed()
    signal activateWindow(string winId)
    signal minimizeWindow(string winId)
    signal maximizeWindow(string winId)
    signal closeWindow(string winId)
    signal launchNewWindow()
    signal togglePin()
    signal moveRequested(int direction)
    signal quitApp()

    function fallbackName(raw) {
        if (!raw)
            return "App";
        const seg = raw.split(".").pop() || raw;
        return seg.charAt(0).toUpperCase() + seg.slice(1);
    }

    screen: dockWindow?.screen ?? null
    visible: shown && dockWindow !== null && targetItem !== null && appKey.length > 0
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore // placed by the shell; hypr reserves the island strip for windows
    WlrLayershell.namespace: "uling-dots-dock-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        bottom: true
        left: true
    }
    margins.left: Math.max(0, Math.round(cardX) - leftShadowPad)
    margins.bottom: Math.max(0, Math.round(cardBottomOffset) - bottomShadowPad)
    implicitWidth: Math.ceil(menuCard.width + leftShadowPad + rightShadowPad)
    implicitHeight: Math.ceil(menuCard.height + topShadowPad + bottomShadowPad)
    mask: Region {
        item: menuCard
    }

    function updatePosition() {
        if (!dockWindow || !targetItem)
            return;
        const dockLeft = (root.screenW - dockWindow.width) / 2;
        const p = dockWindow.mapFromItem(targetItem, 0, 0);
        tileScreenX = dockLeft + p.x;
    }

    onTargetItemChanged: updatePosition()
    onScreenWChanged: updatePosition()
    onShownChanged: {
        if (shown)
            updatePosition();
    }
    onAppKeyChanged: {
        winFlick.contentY = 0;
        actFlick.contentY = 0;
    }
    onVisibleChanged: {
        if (visible) {
            winFlick.contentY = 0;
            actFlick.contentY = 0;
            updatePosition();
            Qt.callLater(() => keyScope.forceActiveFocus());
        }
    }

    Connections {
        target: root.dockWindow
        ignoreUnknownSignals: true
        function onWidthChanged() {
            root.updatePosition();
        }
    }

    Connections {
        target: root.targetItem
        ignoreUnknownSignals: true
        function onXChanged() {
            root.updatePosition();
        }
    }

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: root.dismissed()
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: root.dismissed()

        RectangularShadow {
            anchors.fill: menuCard
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: menuCard.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: menuCard
            x: Math.round(root.leftShadowPad)
            y: Math.round(root.topShadowPad)
            width: Theme.component.dockMenu?.width ?? 236
            height: Math.min(root.maxMenuHeight, menuCol.implicitHeight + root.menuPad * 2)
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline

            ColumnLayout {
                id: menuCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: root.menuPad
                }
                spacing: root.itemGap

                // Header: APP NAME + N WINDOWS
                Item {
                    id: headerBox
                    Layout.fillWidth: true
                    implicitHeight: headerRow.implicitHeight
                        + (Theme.component.dockMenu?.headerPadTop ?? 6)
                        + (Theme.component.dockMenu?.headerPadBottom ?? 4)

                    RowLayout {
                        id: headerRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            topMargin: Theme.component.dockMenu?.headerPadTop ?? 6
                            leftMargin: Theme.component.dockMenu?.headerPadX ?? 10
                            rightMargin: Theme.component.dockMenu?.headerPadX ?? 10
                        }
                        spacing: Theme.layout.island?.gap ?? 8

                        Text {
                            Layout.fillWidth: true
                            text: root.appName.toUpperCase()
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
                            readonly property int n: root.windows.length
                            text: n === 0 ? "NOT RUNNING" : (n === 1 ? "1 WINDOW" : `${n} WINDOWS`)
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

                // Scrollable open window rows
                Flickable {
                    id: winFlick
                    visible: root.windows.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(winListCol.implicitHeight, root.maxWinListHeight)
                    contentWidth: width
                    contentHeight: winListCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height

                    ColumnLayout {
                        id: winListCol
                        width: winFlick.width
                        spacing: root.itemGap

                        Repeater {
                            model: root.windows

                            DockMenuRow {
                                id: winRow
                                required property var modelData
                                required property int index

                                active: !!modelData.active
                                trailingText: String(index + 1)
                                onTriggered: {
                                    root.activateWindow(modelData.id);
                                    root.dismissed();
                                }

                                LedDot {
                                    active: !!winRow.modelData.active
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: winRow.modelData.title || root.appName
                                    textFormat: Text.PlainText
                                    color: (winRow.active || winRow.hovered) ? Theme.color.text : Theme.color.textSecondary
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                                    font.features: ({ "tnum": 1 })
                                    elide: Text.ElideRight
                                    lineHeight: 1.15
                                    renderType: Text.NativeRendering
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: winFlick.contentHeight > winFlick.height
                        anchors.right: parent.right
                        anchors.rightMargin: 1
                        width: root.scrollBarWidth
                        radius: width / 2
                        color: Theme.color.hairlineFocus
                        y: Math.round(winFlick.visibleArea.yPosition * winFlick.height)
                        height: Math.max(root.scrollBarMinHeight, Math.round(winFlick.visibleArea.heightRatio * winFlick.height))
                    }
                }

                HDivider {
                    visible: root.windows.length > 0
                    Layout.leftMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                    Layout.rightMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                    Layout.topMargin: root.separatorMarginY
                    Layout.bottomMargin: root.separatorMarginY
                }

                // Bounded scrollable DesktopEntry jump-list actions
                Flickable {
                    id: actFlick
                    visible: root.appActions.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(actListCol.implicitHeight, root.maxActListHeight)
                    contentWidth: width
                    contentHeight: actListCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height

                    ColumnLayout {
                        id: actListCol
                        width: actFlick.width
                        spacing: root.itemGap

                        Repeater {
                            model: root.appActions

                            DockMenuRow {
                                id: actRow
                                required property var modelData
                                readonly property string resolvedIcon: {
                                    const ic = modelData?.icon ?? "";
                                    if (!ic)
                                        return "";
                                    if (ic.startsWith("/"))
                                        return "file://" + ic;
                                    return Quickshell.iconPath(ic, "");
                                }

                                onTriggered: {
                                    const act = actRow.modelData;
                                    const entry = root.entry; // cleared by dismissed()
                                    root.dismissed();
                                    Apps.launchAction(entry, act);
                                }

                                IconImage {
                                    visible: actRow.resolvedIcon.length > 0
                                    implicitSize: Theme.iconSizes.menu ?? 16
                                    source: actRow.resolvedIcon
                                }

                                Icon {
                                    visible: actRow.resolvedIcon.length === 0
                                    name: "bolt"
                                    size: Theme.iconSizes.menu ?? 16
                                    color: Theme.color.textSecondary
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: actRow.modelData?.name ?? ""
                                    textFormat: Text.PlainText
                                    color: actRow.hovered ? Theme.color.text : Theme.color.textSecondary
                                    font.family: Theme.font.ui
                                    font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                                    elide: Text.ElideRight
                                    lineHeight: 1.15
                                    renderType: Text.NativeRendering
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: actFlick.contentHeight > actFlick.height
                        anchors.right: parent.right
                        anchors.rightMargin: 1
                        width: root.scrollBarWidth
                        radius: width / 2
                        color: Theme.color.hairlineFocus
                        y: Math.round(actFlick.visibleArea.yPosition * actFlick.height)
                        height: Math.max(root.scrollBarMinHeight, Math.round(actFlick.visibleArea.heightRatio * actFlick.height))
                    }
                }

                HDivider {
                    visible: root.appActions.length > 0
                    Layout.leftMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                    Layout.rightMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                    Layout.topMargin: root.separatorMarginY
                    Layout.bottomMargin: root.separatorMarginY
                }

                ColumnLayout {
                    id: fixedActionsCol
                    Layout.fillWidth: true
                    spacing: root.itemGap

                    // Window actions (targets most recently focused window of this app)
                    DockMenuRow {
                        id: minRow
                        visible: root.targetWindow !== null
                        onTriggered: {
                            const w = root.targetWindow;
                            if (w) {
                                if (w.minimized)
                                    root.activateWindow(w.id);
                                else
                                    root.minimizeWindow(w.id);
                            }
                            root.dismissed();
                        }

                        Icon {
                            name: root.targetWindow?.minimized ? "open_in_full" : "minimize"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.targetWindow?.minimized ? "Restore" : "Minimize"
                            textFormat: Text.PlainText
                            color: minRow.hovered ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                            lineHeight: 1.15
                            renderType: Text.NativeRendering
                        }
                    }

                    DockMenuRow {
                        id: maxRow
                        visible: root.targetWindow !== null
                        onTriggered: {
                            if (root.targetWindow)
                                root.maximizeWindow(root.targetWindow.id);
                            root.dismissed();
                        }

                        Icon {
                            name: root.targetWindow?.maximized ? "close_fullscreen" : "fullscreen"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.targetWindow?.maximized ? "Restore" : "Maximize"
                            textFormat: Text.PlainText
                            color: maxRow.hovered ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                            lineHeight: 1.15
                            renderType: Text.NativeRendering
                        }
                    }

                    DockMenuRow {
                        id: closeOneRow
                        visible: root.windows.length > 1 && root.targetWindow !== null
                        onTriggered: {
                            if (root.targetWindow)
                                root.closeWindow(root.targetWindow.id);
                            root.dismissed();
                        }

                        Icon {
                            name: "close"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: "Close"
                            textFormat: Text.PlainText
                            color: closeOneRow.hovered ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                            lineHeight: 1.15
                            renderType: Text.NativeRendering
                        }
                    }

                    HDivider {
                        visible: root.windows.length > 0
                        Layout.leftMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                        Layout.rightMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                        Layout.topMargin: root.separatorMarginY
                        Layout.bottomMargin: root.separatorMarginY
                    }

                    // New Window (hidden when a native New Window action already exists)
                    DockMenuRow {
                        id: newWinRow
                        visible: root.entry !== null && !root.hasNativeNewWindowAction
                        onTriggered: {
                            root.launchNewWindow();
                            root.dismissed();
                        }

                        Icon {
                            name: "add"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: "New Window"
                            textFormat: Text.PlainText
                            color: newWinRow.hovered ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                            lineHeight: 1.15
                            renderType: Text.NativeRendering
                        }
                    }

                    // Pin / Unpin (persisted via PinnedApps; disabled/hidden if unpinnable)
                    DockMenuRow {
                        id: pinRow
                        visible: root.canPinApp
                        onTriggered: {
                            root.togglePin();
                            root.dismissed();
                        }

                        Icon {
                            name: "keep"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.textSecondary
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.appPinned ? "Unpin from Dock" : "Pin to Dock"
                            textFormat: Text.PlainText
                            color: pinRow.hovered ? Theme.color.text : Theme.color.textSecondary
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                            lineHeight: 1.15
                            renderType: Text.NativeRendering
                        }
                    }

                    Repeater {
                        model: 2

                        DockMenuRow {
                            id: moveRow
                            required property int index
                            readonly property bool movesLeft: index === 0
                            readonly property string label: movesLeft ? "Move left" : "Move right"
                            readonly property color ink: !enabled ? Theme.color.textMuted
                                : ((hovered || activeFocus) ? Theme.color.text : Theme.color.textSecondary)

                            enabled: movesLeft ? root.canMoveLeft : root.canMoveRight
                            activeFocusOnTab: true
                            Accessible.role: Accessible.MenuItem
                            Accessible.name: label
                            Accessible.onPressAction: {
                                if (enabled)
                                    triggered();
                            }
                            Keys.onReturnPressed: triggered()
                            Keys.onEnterPressed: triggered()
                            Keys.onSpacePressed: triggered()
                            onTriggered: {
                                root.moveRequested(movesLeft ? -1 : 1);
                                root.dismissed();
                            }

                            Icon {
                                name: moveRow.movesLeft ? "arrow_back" : "arrow_forward"
                                size: Theme.iconSizes.menu ?? 16
                                color: moveRow.ink
                            }

                            Text {
                                Layout.fillWidth: true
                                text: moveRow.label
                                textFormat: Text.PlainText
                                color: moveRow.ink
                                font.family: Theme.font.ui
                                font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                                lineHeight: 1.15
                                renderType: Text.NativeRendering
                            }
                        }
                    }

                    // Quit section
                    HDivider {
                        visible: root.windows.length > 0
                        Layout.leftMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                        Layout.rightMargin: Theme.component.dockMenu?.sepMarginX ?? 6
                        Layout.topMargin: root.separatorMarginY
                        Layout.bottomMargin: root.separatorMarginY
                    }

                    DockMenuRow {
                        visible: root.windows.length > 0
                        onTriggered: {
                            if (root.windows.length === 1 && root.targetWindow)
                                root.closeWindow(root.targetWindow.id);
                            else
                                root.quitApp();
                            root.dismissed();
                        }

                        Icon {
                            name: "close"
                            size: Theme.iconSizes.menu ?? 16
                            color: Theme.color.error
                        }

                        Text {
                            Layout.fillWidth: true
                            text: root.windows.length > 1 ? "Close all" : "Close"
                            textFormat: Text.PlainText
                            color: Theme.color.error
                            font.family: Theme.font.ui
                            font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                            elide: Text.ElideRight
                            lineHeight: 1.15
                            renderType: Text.NativeRendering
                        }
                    }
                }
            }
        }
    }
}
