import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.services
import qs.components
import qs.modules

// Shared flat single-layer right-click context menu matching DockContextMenu styling.
// Supports optional header, icons (Material Symbol or IconImage), separators, danger rows,
// one-level flyout submenus, screen-edge clamping, and full keyboard navigation.
PanelWindow {
    id: root

    property bool shown: false
    property bool keepOverlay: false
    property string owner: ""
    property var items: []
    property string headerTitle: ""
    property string headerSub: ""
    property real anchorX: 0
    property real anchorY: 0
    property int focusedIndex: -1
    property int activeSubParentIndex: -1
    property int subFocusedIndex: -1

    readonly property real screenW: root.screen?.width ?? 2560
    readonly property real screenH: root.screen?.height ?? 1440
    readonly property real sideGap: Theme.layout.island?.sideGap ?? 12
    readonly property real topSafeGap: (Theme.layout.island?.topGap ?? 6)
        + (Theme.layout.island?.height ?? 28)
        + (Theme.layout.popup?.gapBelowIsland ?? 8)
    readonly property int shadowBlur: Theme.elevation.popupShadow?.blur ?? 24
    readonly property int shadowOffsetY: Theme.elevation.popupShadow?.y ?? 8

    readonly property real minWidth: Theme.component.contextMenu?.minWidth ?? 212
    readonly property real maxWidth: Theme.component.contextMenu?.maxWidth ?? 268
    readonly property real maxHeight: Theme.component.contextMenu?.maxHeight ?? 420
    readonly property real scrollBarWidth: Theme.component.contextMenu?.scrollBarWidth ?? 2
    readonly property real scrollBarMinHeight: Theme.component.contextMenu?.scrollBarMinHeight ?? 12
    readonly property real subWidth: Theme.component.contextMenu?.subWidth ?? 136
    readonly property real subGap: Theme.component.contextMenu?.subGap ?? 6
    readonly property real menuPad: Theme.component.contextMenu?.pad ?? 6
    readonly property real itemHeight: Theme.component.contextMenu?.itemHeight ?? 30
    readonly property real itemPadX: Theme.component.contextMenu?.itemPadX ?? 10
    readonly property real itemGap: Theme.component.contextMenu?.itemGap ?? 2
    readonly property real sepMarginX: Theme.component.contextMenu?.sepMarginX ?? 6
    readonly property real sepMarginY: Theme.component.contextMenu?.sepMarginY ?? 4
    readonly property real headerPadTop: Theme.component.contextMenu?.headerPadTop ?? 6
    readonly property real headerPadBottom: Theme.component.contextMenu?.headerPadBottom ?? 4
    readonly property real headerPadX: Theme.component.contextMenu?.headerPadX ?? 10

    function _isList(v) {
        return !!v && typeof v.length === "number";
    }

    function _hasSub(it) {
        return !!it && _isList(it.submenu) && it.submenu.length > 0;
    }

    readonly property bool hasHeader: headerTitle.length > 0 || headerSub.length > 0
    readonly property var activeSubItems: {
        if (activeSubParentIndex < 0 || activeSubParentIndex >= items.length)
            return [];
        const it = items[activeSubParentIndex];
        return _hasSub(it) ? it.submenu : [];
    }
    readonly property bool subOpen: shown && activeSubItems.length > 0

    readonly property real maxCardHeight: Math.min(maxHeight, Math.max(120, screenH - topSafeGap - sideGap))
    readonly property real maxBodyHeight: Math.max(itemHeight, maxCardHeight - (hasHeader ? (headerBox.implicitHeight + itemGap) : 0) - menuPad * 2)
    readonly property real maxSubHeight: Math.max(itemHeight, maxCardHeight - menuPad * 2)
    readonly property real cardWidth: Math.max(
        minWidth,
        Math.min(
            maxWidth,
            Math.ceil(Math.max(hasHeader ? (headerRow.implicitWidth + headerPadX * 2) : 0, itemsCol.implicitWidth) + menuPad * 2)
        )
    )
    readonly property real cardHeight: Math.min(maxCardHeight, Math.ceil(menuCol.implicitHeight + menuPad * 2))

    readonly property real cardX: {
        const minX = sideGap;
        const maxX = Math.max(minX, screenW - cardWidth - sideGap);
        return Math.round(Math.max(minX, Math.min(maxX, anchorX)));
    }
    readonly property real cardY: {
        const minY = topSafeGap;
        const maxY = Math.max(minY, screenH - cardHeight - sideGap);
        const preferred = (anchorY + cardHeight > screenH - sideGap && anchorY - cardHeight >= minY)
            ? (anchorY - cardHeight)
            : anchorY;
        return Math.round(Math.max(minY, Math.min(maxY, preferred)));
    }

    readonly property bool subFitsRight: (cardX + cardWidth + subGap + subWidth) <= (screenW - sideGap)
    readonly property real subX: subFitsRight
        ? (cardX + cardWidth + subGap)
        : Math.max(sideGap, cardX - subGap - subWidth)
    readonly property real subHeight: Math.min(maxCardHeight, Math.ceil(Math.min(subCol.implicitHeight, maxSubHeight) + menuPad * 2))
    readonly property real subParentY: {
        if (activeSubParentIndex < 0)
            return cardY;
        const row = itemRep.itemAt(activeSubParentIndex);
        if (!row)
            return cardY;
        const rawY = cardY + menuPad + bodyFlick.y + row.y - bodyFlick.contentY;
        return Math.max(cardY, Math.min(cardY + cardHeight - itemHeight, rawY));
    }
    readonly property real subY: {
        const minY = topSafeGap;
        const maxY = Math.max(minY, screenH - subHeight - sideGap);
        return Math.round(Math.max(minY, Math.min(maxY, subParentY)));
    }

    readonly property real boundsLeft: subOpen ? Math.min(cardX, subX) : cardX
    readonly property real boundsTop: subOpen ? Math.min(cardY, subY) : cardY
    readonly property real boundsRight: subOpen ? Math.max(cardX + cardWidth, subX + subWidth) : (cardX + cardWidth)
    readonly property real boundsBottom: subOpen ? Math.max(cardY + cardHeight, subY + subHeight) : (cardY + cardHeight)

    readonly property real leftShadowPad: Math.min(shadowBlur, Math.max(0, Math.round(boundsLeft)))
    readonly property real topShadowPad: Math.min(shadowBlur, Math.max(0, Math.round(boundsTop)))
    readonly property real rightShadowPad: Math.min(shadowBlur, Math.max(0, Math.round(screenW - boundsRight)))
    readonly property real bottomShadowPad: Math.min(shadowBlur + shadowOffsetY, Math.max(0, Math.round(screenH - boundsBottom)))

    function openAt(targetScreen, x, y, menuItems, title, sub, opts) {
        screen = targetScreen ?? null;
        anchorX = Number(x) || 0;
        anchorY = Number(y) || 0;
        items = _isList(menuItems) ? menuItems : [];
        headerTitle = title ? String(title) : "";
        headerSub = sub ? String(sub) : "";
        keepOverlay = !!(opts && opts.keepOverlay);
        owner = (opts && opts.owner) ? String(opts.owner) : "";
        ShellRegistry.closeOthers(root);
        focusedIndex = -1;
        activeSubParentIndex = -1;
        subFocusedIndex = -1;
        bodyFlick.contentY = 0;
        subFlick.contentY = 0;
        shown = items.length > 0;
    }

    function updateItems(menuItems, title, sub) {
        if (!shown)
            return;
        const next = _isList(menuItems) ? menuItems : [];
        if (next.length === 0) {
            close();
            return;
        }
        items = next;
        if (typeof title === "string")
            headerTitle = title;
        if (typeof sub === "string")
            headerSub = sub;
        if (focusedIndex >= items.length || !_isSelectable(items, focusedIndex))
            focusedIndex = -1;
        if (activeSubParentIndex >= items.length || !_hasSub(items[activeSubParentIndex])) {
            activeSubParentIndex = -1;
            subFocusedIndex = -1;
        } else if (subFocusedIndex >= items[activeSubParentIndex].submenu.length
                   || !_isSelectable(items[activeSubParentIndex].submenu, subFocusedIndex)) {
            subFocusedIndex = -1;
        }
    }

    function close() {
        shown = false;
        keepOverlay = false;
        owner = "";
        focusedIndex = -1;
        activeSubParentIndex = -1;
        subFocusedIndex = -1;
        bodyFlick.contentY = 0;
        subFlick.contentY = 0;
        items = [];
    }

    function _ensureRowVisible(flick, rep, idx) {
        if (!flick || !rep || idx < 0 || idx >= rep.count)
            return;
        const row = rep.itemAt(idx);
        if (!row || flick.height <= 0 || flick.contentHeight <= flick.height)
            return;
        const top = row.y;
        const bottom = row.y + row.height;
        const maxScroll = Math.max(0, flick.contentHeight - flick.height);
        if (top < flick.contentY)
            flick.contentY = Math.max(0, top);
        else if (bottom > flick.contentY + flick.height)
            flick.contentY = Math.min(maxScroll, bottom - flick.height);
    }

    onFocusedIndexChanged: {
        if (activeSubParentIndex >= 0 && focusedIndex !== activeSubParentIndex) {
            activeSubParentIndex = -1;
            subFocusedIndex = -1;
        }
        Qt.callLater(() => _ensureRowVisible(bodyFlick, itemRep, focusedIndex));
    }

    onSubFocusedIndexChanged: {
        Qt.callLater(() => _ensureRowVisible(subFlick, subRep, subFocusedIndex));
    }

    onActiveSubParentIndexChanged: {
        subFlick.contentY = 0;
    }

    function _isSelectable(list, idx) {
        if (idx < 0 || idx >= list.length)
            return false;
        const it = list[idx];
        return !!it && it.type !== "separator" && it.enabled !== false;
    }

    function _stepFocus(list, cur, dir) {
        if (!list || list.length === 0)
            return -1;
        for (let step = 1; step <= list.length; step++) {
            const idx = cur < 0
                ? (dir > 0 ? step - 1 : list.length - step)
                : (cur + dir * step + list.length) % list.length;
            if (_isSelectable(list, idx))
                return idx;
        }
        return -1;
    }

    function _triggerItem(it, idx, fromKeyboard) {
        if (!it || it.type === "separator" || it.enabled === false)
            return;
        if (_hasSub(it)) {
            activeSubParentIndex = idx;
            subFocusedIndex = fromKeyboard ? _stepFocus(it.submenu, -1, 1) : -1;
            return;
        }
        const fn = it.action;
        close();
        if (typeof fn === "function")
            fn();
    }

    function _triggerSubItem(it) {
        if (!it || it.type === "separator" || it.enabled === false)
            return;
        const fn = it.action;
        close();
        if (typeof fn === "function")
            fn();
    }

    onShownChanged: {
        if (shown)
            Qt.callLater(() => keyScope.forceActiveFocus());
    }

    Component.onCompleted: ShellRegistry.contextMenu = root
    Component.onDestruction: {
        if (ShellRegistry.contextMenu === root)
            ShellRegistry.contextMenu = null;
    }

    visible: shown && items.length > 0
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "uling-dots-popup-menu"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors {
        top: true
        left: true
    }
    margins.left: Math.round(boundsLeft - leftShadowPad)
    margins.top: Math.round(boundsTop - topShadowPad)
    implicitWidth: Math.ceil((boundsRight - boundsLeft) + leftShadowPad + rightShadowPad)
    implicitHeight: Math.ceil((boundsBottom - boundsTop) + topShadowPad + bottomShadowPad)

    Region { id: emptyMask }
    Region { id: cardMask; item: menuCard }
    Region { id: subMask; item: subCard }
    Region {
        id: combinedMask
        regions: root.subOpen ? [cardMask, subMask] : [cardMask]
    }
    mask: root.visible ? combinedMask : emptyMask

    HyprlandFocusGrab {
        id: focusGrab
        active: root.visible && !Capture.active
        windows: [root]
        onCleared: {
            if (root.shown)
                root.close();
        }
    }

    component CtxRow: Rectangle {
        id: rowRoot
        property var itemData: ({})
        property bool focusedRow: false
        readonly property bool isEnabled: itemData?.enabled !== false
        readonly property bool isDanger: !!itemData?.danger
        readonly property bool isActive: !!itemData?.active
        readonly property bool hasSub: root._hasSub(itemData)
        readonly property bool hovered: rowMouse.containsMouse

        signal activated()
        signal hoverChanged(bool isHovered)

        Layout.fillWidth: true
        implicitHeight: root.itemHeight
        radius: Theme.radius.control ?? 8
        opacity: isEnabled ? 1.0 : 0.45
        color: isEnabled && (hovered || focusedRow || isActive) ? Theme.color.hover : "transparent"

        Behavior on color {
            ColorAnimation { duration: Theme.motion.instant ?? 80 }
        }

        RowLayout {
            id: rowLay
            anchors {
                fill: parent
                leftMargin: root.itemPadX
                rightMargin: root.itemPadX
            }
            spacing: Theme.layout.island?.gap ?? 8

            LedDot {
                visible: rowRoot.isActive && !rowRoot.itemData?.icon && !rowRoot.itemData?.iconSource
                active: true
            }

            IconImage {
                visible: !!(rowRoot.itemData?.iconSource && rowRoot.itemData.iconSource.length > 0)
                implicitSize: Theme.iconSizes.menu ?? 16
                source: rowRoot.itemData?.iconSource ?? ""
            }

            Icon {
                visible: !(rowRoot.itemData?.iconSource && rowRoot.itemData.iconSource.length > 0)
                    && !!(rowRoot.itemData?.icon && rowRoot.itemData.icon.length > 0)
                name: rowRoot.itemData?.icon ?? ""
                size: Theme.iconSizes.menu ?? 16
                color: rowRoot.isDanger ? Theme.color.error : Theme.color.textSecondary
            }

            Text {
                Layout.fillWidth: true
                text: rowRoot.itemData?.label ?? ""
                textFormat: Text.PlainText
                color: rowRoot.isDanger
                    ? Theme.color.error
                    : ((rowRoot.hovered || rowRoot.focusedRow || rowRoot.isActive) ? Theme.color.text : Theme.color.textSecondary)
                font.family: Theme.font.ui
                font.pixelSize: Theme.fontSizes.ui.menu ?? 12
                font.features: ({ "tnum": 1 })
                elide: Text.ElideRight
                lineHeight: 1.15
                renderType: Text.NativeRendering
            }

            Text {
                visible: !!(rowRoot.itemData?.trailing && rowRoot.itemData.trailing.length > 0)
                text: rowRoot.itemData?.trailing ?? ""
                textFormat: Text.PlainText
                color: Theme.color.textMuted
                font.family: Theme.font.mono
                font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                font.features: ({ "tnum": 1 })
                lineHeight: 1.0
                renderType: Text.NativeRendering
            }

            Icon {
                visible: rowRoot.hasSub
                name: "chevron_right"
                size: Theme.iconSizes.menu ?? 16
                color: Theme.color.textMuted
            }
        }

        MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: rowRoot.isEnabled
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onEntered: rowRoot.hoverChanged(true)
            onExited: rowRoot.hoverChanged(false)
            onClicked: rowRoot.activated()
        }
    }

    Item {
        id: keyScope
        anchors.fill: parent
        focus: root.visible

        Keys.onPressed: ev => {
            if (ev.key === Qt.Key_Escape) {
                ev.accepted = true;
                if (root.subOpen && root.subFocusedIndex >= 0) {
                    root.activeSubParentIndex = -1;
                    root.subFocusedIndex = -1;
                } else {
                    root.close();
                }
            } else if (ev.key === Qt.Key_Down) {
                ev.accepted = true;
                if (root.subOpen && root.subFocusedIndex >= 0)
                    root.subFocusedIndex = root._stepFocus(root.activeSubItems, root.subFocusedIndex, 1);
                else
                    root.focusedIndex = root._stepFocus(root.items, root.focusedIndex, 1);
            } else if (ev.key === Qt.Key_Up) {
                ev.accepted = true;
                if (root.subOpen && root.subFocusedIndex >= 0)
                    root.subFocusedIndex = root._stepFocus(root.activeSubItems, root.subFocusedIndex, -1);
                else
                    root.focusedIndex = root._stepFocus(root.items, root.focusedIndex, -1);
            } else if (ev.key === Qt.Key_Right) {
                if (root.focusedIndex >= 0 && root.focusedIndex < root.items.length) {
                    const it = root.items[root.focusedIndex];
                    if (root._hasSub(it)) {
                        ev.accepted = true;
                        root.activeSubParentIndex = root.focusedIndex;
                        root.subFocusedIndex = root._stepFocus(it.submenu, -1, 1);
                    }
                }
            } else if (ev.key === Qt.Key_Left) {
                if (root.subOpen) {
                    ev.accepted = true;
                    root.activeSubParentIndex = -1;
                    root.subFocusedIndex = -1;
                }
            } else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter || ev.key === Qt.Key_Space) {
                ev.accepted = true;
                if (root.subOpen && root.subFocusedIndex >= 0 && root.subFocusedIndex < root.activeSubItems.length)
                    root._triggerSubItem(root.activeSubItems[root.subFocusedIndex]);
                else if (root.focusedIndex >= 0 && root.focusedIndex < root.items.length)
                    root._triggerItem(root.items[root.focusedIndex], root.focusedIndex, true);
            }
        }

        RectangularShadow {
            anchors.fill: menuCard
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: menuCard.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: menuCard
            x: Math.round(root.cardX - root.boundsLeft + root.leftShadowPad)
            y: Math.round(root.cardY - root.boundsTop + root.topShadowPad)
            width: root.cardWidth
            height: root.cardHeight
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            ColumnLayout {
                id: menuCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: root.menuPad
                }
                spacing: root.itemGap

                Item {
                    id: headerBox
                    visible: root.hasHeader
                    Layout.fillWidth: true
                    implicitHeight: headerRow.implicitHeight + root.headerPadTop + root.headerPadBottom

                    RowLayout {
                        id: headerRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            topMargin: root.headerPadTop
                            leftMargin: root.headerPadX
                            rightMargin: root.headerPadX
                        }
                        spacing: Theme.layout.island?.gap ?? 8

                        Text {
                            Layout.fillWidth: true
                            text: root.headerTitle.toUpperCase()
                            textFormat: Text.PlainText
                            color: Theme.color.textSecondary
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            elide: Text.ElideRight
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }

                        Text {
                            visible: root.headerSub.length > 0
                            text: root.headerSub.toUpperCase()
                            textFormat: Text.PlainText
                            color: Theme.color.textMuted
                            font.family: Theme.font.mono
                            font.pixelSize: Theme.fontSizes.mono.caption ?? 10
                            font.letterSpacing: (Theme.fontSizes.mono.caption ?? 10) * (Theme.tracking.label ?? 0.08)
                            lineHeight: 1.0
                            renderType: Text.NativeRendering
                        }
                    }
                }

                Flickable {
                    id: bodyFlick
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(itemsCol.implicitHeight, root.maxBodyHeight)
                    contentWidth: width
                    contentHeight: itemsCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentHeight > height

                    ColumnLayout {
                        id: itemsCol
                        width: bodyFlick.width
                        spacing: root.itemGap

                        Repeater {
                            id: itemRep
                            model: root.items

                            Loader {
                                id: rowLoader
                                required property var modelData
                                required property int index
                                readonly property var rowItem: modelData
                                readonly property int rowIndex: index

                                Layout.fillWidth: true
                                sourceComponent: modelData?.type === "separator" ? sepComp : rowComp
                            }
                        }
                    }

                    Rectangle {
                        visible: bodyFlick.contentHeight > bodyFlick.height
                        anchors.right: parent.right
                        anchors.rightMargin: 1
                        width: root.scrollBarWidth
                        radius: width / 2
                        color: Theme.color.hairlineFocus
                        y: Math.round(bodyFlick.visibleArea.yPosition * bodyFlick.height)
                        height: Math.max(root.scrollBarMinHeight, Math.round(bodyFlick.visibleArea.heightRatio * bodyFlick.height))
                    }
                }
            }
        }

        Component {
            id: sepComp

            HDivider {
                Layout.fillWidth: true
                Layout.leftMargin: root.sepMarginX
                Layout.rightMargin: root.sepMarginX
                Layout.topMargin: root.sepMarginY
                Layout.bottomMargin: root.sepMarginY
            }
        }

        Component {
            id: rowComp

            CtxRow {
                readonly property var _data: parent?.rowItem ?? ({})
                readonly property int _idx: parent?.rowIndex ?? -1
                itemData: _data
                focusedRow: root.focusedIndex === _idx || (root.subOpen && root.activeSubParentIndex === _idx)
                onHoverChanged: isHovered => {
                    if (!isHovered)
                        return;
                    root.focusedIndex = _idx;
                    if (root._hasSub(_data)) {
                        root.activeSubParentIndex = _idx;
                        root.subFocusedIndex = -1;
                    } else {
                        root.activeSubParentIndex = -1;
                        root.subFocusedIndex = -1;
                    }
                }
                onActivated: root._triggerItem(_data, _idx, false)
            }
        }

        RectangularShadow {
            visible: root.subOpen
            anchors.fill: subCard
            offset: Qt.vector2d(0, root.shadowOffsetY)
            blur: root.shadowBlur
            radius: subCard.radius
            color: Theme.popupShadowColor
        }

        Rectangle {
            id: subCard
            visible: root.subOpen
            x: Math.round(root.subX - root.boundsLeft + root.leftShadowPad)
            y: Math.round(root.subY - root.boundsTop + root.topShadowPad)
            width: root.subWidth
            height: root.subHeight
            radius: Theme.radius.outer ?? 20
            color: Theme.color.surface
            border.width: Theme.hairlineWidth
            border.color: Theme.color.hairline
            clip: true

            Flickable {
                id: subFlick
                anchors {
                    fill: parent
                    margins: root.menuPad
                }
                contentWidth: width
                contentHeight: subCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                interactive: contentHeight > height

                ColumnLayout {
                    id: subCol
                    width: subFlick.width
                    spacing: root.itemGap

                    Repeater {
                        id: subRep
                        model: root.activeSubItems

                        CtxRow {
                            required property var modelData
                            required property int index
                            itemData: modelData
                            focusedRow: root.subFocusedIndex === index
                            onHoverChanged: isHovered => {
                                if (isHovered)
                                    root.subFocusedIndex = index;
                            }
                            onActivated: root._triggerSubItem(modelData)
                        }
                    }
                }

                Rectangle {
                    visible: subFlick.contentHeight > subFlick.height
                    anchors.right: parent.right
                    anchors.rightMargin: 1
                    width: root.scrollBarWidth
                    radius: width / 2
                    color: Theme.color.hairlineFocus
                    y: Math.round(subFlick.visibleArea.yPosition * subFlick.height)
                    height: Math.max(root.scrollBarMinHeight, Math.round(subFlick.visibleArea.heightRatio * subFlick.height))
                }
            }
        }
    }
}
